# 22 深度审计：杂音 / 不连续 / 后台断续 / 内存（只读静态审计）

> 审计对象：read-listen v2.3.10（工作区 11 个未提交改动，含 21 号崩溃取证）
> 审计方式：4 条线并行静态审计 + Lead 逐条回源核验行号；**无设备运行时日志**，故每条都标置信度
> 审计日期：2026-11-01
> 纪律：只读，未修改任何源码；本文件是新发现汇总，不是修复记录

## 0. 置信度定义

| 标记 | 含义 |
|---|---|
| 实锤 | 代码路径闭合，能从源码直接推导出该行为必然发生 |
| 高 | 路径闭合但依赖系统回调时序；时序成立则必现（已给出触发序列） |
| 推测 | 依赖系统 API 语义/设备实测才能确认 |

---

## 1. 总览（22 项，按主题分组）

| # | 类别 | 严重度 | 一句话 | 置信度 |
|---|---|---|---|---|
| A1 | 杂音 | 中 | 保活流"40Hz"实为 110.25Hz（44.1k 采样率）；幅度 -90dB 仍不可闻，但参数无单一来源 | 实锤 |
| A2 | 杂音 | 中高 | `holdFocus` 非幂等：每次 `setPlaying(true)` 叠加一个 writeData writer，旧的不摘 | 实锤 |
| A3 | 杂音 | 中 | `engine.stop()` 硬切 PCM 无淡出 → 段间/暂停"咔哒·爆音" | 推测 |
| A4 | 杂音 | 中 | 焦点监听挂在 silent-mix 保活流上，真 TTS 流被抢占不可观测；PAUSE 后不同步 setPlaying(false) | 高 |
| A5 | 杂音 | 中 | 音质路线：16k 窄带 + `online:1` 在线合成，"沙沙"可能不是缺陷而是路线 | 推测 |
| B1 | 不连续 | **高** | `clear()` 硬切 IDLE，绕过 300ms 停稳窗口 → 缓存命中的跨章/翻页会跳首段或首段读两遍 | 实锤（机制）+ 高（触发） |
| B2 | 不连续 | **高** | 1 个 chunk 的页永不预读 → 页末 `speakPreloaded()` 失败回落 `speakChapter()` **重读本页**；`speak()` 不清 `nextChunks` 还会读陈陈旧页 | 实锤 |
| B3 | 不连续 | 中高 | STOPPING 重入每次重复 `engine.stop()` → 第二个 onStop 被判 replay → 同段读两遍 | 高 |
| B4 | 不连续 | **高** | `onError` 把错误当完成：`targetChunk++` → **整段静默漏读**（在线合成断网即中招） | 实锤 |
| B5 | 不连续 | 中 | STOPPING 固定 300ms 且 onComplete 不触停稳；若引擎 stop 不回 onStop → 每次停白等 300ms | 推测 |
| B6 | 不连续 | 中 | `reqId` 校验"保留为日志辅助"实际**生产未接线**（`shouldAdvanceOnComplete` 只有测试调用）→ 假安全 | 实锤 |
| B7 | 不连续 | 中 | 暂停→手动翻页→通知栏播放：`resume()` 读旧页旧段（屏幕与声音不符） | 实锤 |
| B8 | 不连续 | 中低 | 改字号后预读队列按新版式、TTS chunks 按旧版式 → 页边界错位，重复/漏段 | 实锤（机制） |
| B9 | 不连续 | 低 | 启动恢复 `startChunk` 声明后从未读取 → 重开书从页首读，重复听半页 | 实锤 |
| C1 | 后台 | **高** | watchdog 以 onStart 为"引擎真活"信号并在 onStart 立即撤防，而 14 号事故形态是 **onStart 之后死寂** → 守卫抓不到它要防的那类失效 | 实锤（自家日志+代码） |
| C2 | 后台 | **高** | 缺"推进看门狗"：心跳每 15s 恒发 PLAY，从不校验 targetChunk 是否推进 → 系统认为在播、用户无声、通知栏卡住 | 实锤 |
| C3 | 后台 | **高** | 退后台销毁重建在后台执行；重建失败即 `isListening=false` 永久静默；回前台健康检查已删 → 无兜底 | 实锤 |
| C4 | 后台 | 中 | 静音/音量设置失败只记日志，无降级链 → "假保活"冒充成功 | 实锤 |
| C5 | 后台 | 中 | 长时任务只申请不取消（暂停后仍占 AUDIO_PLAYBACK 配额）——**文档已声明为权衡**，但结合 21 号 SIGKILL 应重估 | 实锤（文档）|
| C6 | 后台 | 中 | `setPlaying` 在 session 为 null 时直接 return → 不申请任务、不起心跳，整链静默无保护 | 实锤 |
| C7 | 后台 | 中 | `startBg` 失败回滚只改会话状态，TTS/伪流/心跳继续 → "有声音无保护" | 实锤 |
| C8 | 后台 | 低 | `startBackground` 在 context 为 null 时 `return true` → `isBgRunning` 假阳性 | 实锤 |
| C9 | 后台 | 中 | `onAppBackground` 无重入锁 + 调用方 fire-and-forget → 快速 bg/fg/bg 可并发两次 recreateEngine | 高 |
| D1 | 内存 | **高** | 本地 TXT 导入：`readSync` 整文件 + `decodeWithStream` 全量 + `split('\n')` → 峰值 3~4 倍，50MB 上限可达 100MB+ | 实锤 |
| D2 | 内存 | 中 | `LocalBookManager.chapterCache` 单本无上限（跨章连读持续涨，长书 8~10MB） | 实锤 |
| D3 | 内存 | 低 | `indexCache` 跨导入书累积无淘汰 | 实锤 |
| D4 | 内存 | 中 | `FileLogger` 无单文件大小上限/轮转，只按"文件个数≤3"清理；导出全量读入内存 | 实锤 |
| D5 | 内存 | 中 | AVSessionManager 单例持有 ReaderPage 闭包，`aboutToDisappear` 未清 → 页面对象不释放（有界 1 份） | 实锤 |
| D6 | 内存 | **高** | 内存水位只取证不处置：`onMemoryLevel` CRITICAL / rss>80% 配额都只写日志，无任何清缓存动作 | 实锤 |
| D7 | 内存 | 低 | `TTSManager.init()` 无 in-flight 守卫，MainPage 与 ReaderPageHelper 可并发 createEngine → 一个引擎泄漏 | 高 |

> 与 21 号未提交改动的结论：MemWatermark/MyAbilityStage/errorManager 四路取证**没有引入新的持有链**，新增风险仅是日志量（约 +0.18MB/h）。取证本身是对的，问题是取证之后没有处置（D6）。

---

## 2. A 类：杂音 / 音质

### A1 保活流波形频率算错（实锤，但影响被高估）

- `AVSessionManager.ets:163` — 保活 renderer 用 `SAMPLE_RATE_44100`
- `AVSessionManager.ets:181` — `view[i] = (i % 400) < 200 ? 1 : -1;`

400 样本周期：44100 / 400 = **110.25Hz**，不是注释与 README 声称的 40Hz（40Hz 只在 16kHz 下成立：16000/400=40）。
`TTSAudioHelper.ets:22` 还留着一份 16000Hz 的配置，但**只有测试在用**（生产零调用）；`TTSChunker.ets:3` 的 `PCM_BYTES_PER_MS=32` 同样假设 16k。三处采样率假设互相矛盾。

**为什么仍不是"沙沙"的元凶**：±1 / 32767 = **-90.3 dBFS**，即使 `setVolume(0.001)` 失效也听不见。所以这一条属于"参数与注释不一致、缺乏单一真值源"，不是可闻杂音来源。真正的可闻风险在 A2/A4。

### A2 holdFocus 非幂等 → writer 叠加（实锤）

`AVSessionManager.ets:178-186` 每次调用都在函数内新建闭包 `writer` 并 `on('writeData', writer)`；`this.silenceWriter` 被覆盖，旧 writer 从此 `off` 不掉（`:192` 只摘最后一个）。而 `holdFocus(true)` 在 renderer 已存在时**只跳过创建、照旧注册**。

触发：`speakChapterPage()`（`ReaderPageHelper.ets:73`）每次跨章朗读都会 `setPlaying(true)` → 一次连续听书跨 N 章 = N 个 writer 同时往同一 buffer 写。后果：CPU 升高、音频回调重复填充、buffer 撕裂风险（可能表现为轻微杂音/咔哒）。

修法：加 `rendererStarted` 标志；`writer` 提升为字段并在注册前 `off` 旧引用；重复调用直接 return。

### A3 硬切无淡出（推测）

`TTSManager.ets:192`（stop）在任意波形幅度处截断 PCM，无 10~30ms 淡出。网文段落短（30~60 字），翻页/暂停/变速触发密集 → 听感"咔哒"。
docs/design/28 已把它列为"起停伪影[推断]"，方案 A（短段合并）至今未实施。

### A4 焦点监听绑错流 + 状态漂移（高）

`AVSessionManager.ets:188` 把 `AudioInterruptHandler` 挂在**保活伪流**（silent-mix + 音量 0.001）上。按 docs 09 §三，"silent-mix 不参与焦点仲裁"→ 真正的 TTS 输出流被抢占时，这个 handler 理论上收不到事件。
另外 PAUSE 分支（`AudioInterruptHandler.ets:63`）只 `tts.pause()`，不 `setPlaying(false)` → AVSession/通知栏仍显示 PLAYING；RESUME 分支（`:77`）只 `tts.resume()`。

> 注意：日志里是有 DUCK/UNDUCK 事件的（6 秒 57 次），说明伪流确实收到了中断事件。所以"收不到"是**理论冲突**，需实测确认到底哪个流在吃什么事件。置信度：高（冲突真实），结论：待实测。

### A5 音质路线（推测，但可能是用户"很多杂音"的主因）

`TTSManager.ets:144-147`：
```
language: 'zh-CN', person: 0, online: 1,
extraParams: { style: 'interaction-broadcast', locate: 'CN' }
```
- **16kHz 窄带**（`onStart` 的 `sampleRate` 也是 16k 量级）→ 天然"电话音质"，容易被听成"沙沙/闷"
- **`online: 1` 在线合成** → 每段都要云端往返：首字延迟 ↑、弱网时出现吞字/断续、断网直接 onError → 触发 B4 静默漏段
- `style: interaction-broadcast` 是表现力优先的风格，未必适合长文朗读

这一条是"体系性音质"，不靠打补丁解决；要质变必须走 `playType:0` + 自持 AudioRenderer 播 TTS 合成 PCM（架构级，同时也是 C 类"有效音频"的唯一根治路径）。

---

## 3. B 类：不连续 / 重复 / 跳段

状态机基线：`TTSManager` 三态 IDLE/SPEAKING/STOPPING + 停稳协议（`STOP_SETTLE_MS=300`，`TTSManager.ets:17`）。

### B1 【高】clear() 绕过停稳窗口（实锤机制）

- `TTSManager.ets:617-631` `clear()`：`cancelStopSettleTimer()` + `machineState = IDLE`（直接压回）
- `ReaderPage.ets:176`：`loadContent()` 第一行 `this.tts.pause(); this.tts.clear();`
- `ReaderPage.ets:82`（定时结束）、`:212`（页末定时停）同样 pause+clear

时序（缓存命中的跨章/翻页）：
```
SPEAKING(ch=2)
 → pause()            : isListening=false，requestStopThen(null) → STOPPING，engine.stop()#1，起 300ms 窗口
 → clear()            : 取消窗口、状态直接 IDLE（余波再无人吸收）
 → loadContent()      : 缓存/预读命中，无 await，几 ms 内走到 speak()
 → speak()            : shouldEnterStopping(IDLE) = IDLE_direct → 立即 doSpeak → SPEAKING
 → 11~50ms 后旧请求 onComplete(type=1) 到达
 → dispatchCallback(SPEAKING,'onComplete',true) = advance
 → targetChunk++ ：新页第 1 段没读就被跳过（或旧 onStop 到达判 replay → 第 1 段读两遍）
```
关键点：`clear()` 是"保护性清理"，却把唯一能吸收余波的窗口拆了。
对照 docs/06 §3.2 的原始设计是"200ms 延迟推进 + onStop 取消"，v2.0.5 换成"首个 onStop 即停稳"，**方向变了但 clear() 没跟着改**。

修法（最小改动）：`clear()` 里若 `machineState !== IDLE`，**不要**动状态机与 settle timer，只清业务数据（chunks/targetChunk 标记为待清），让停稳流程正常走完；`speak()` 时若仍在 STOPPING，自然进入"重启窗口"分支吸收余波。

### B2 【高】单 chunk 页永不预读 → 整页重读（实锤）

- `ReaderPage.ets:109`：预读条件 `state.totalChunks > 1 && state.currentChunk >= state.totalChunks - 2`
  → **`totalChunks === 1` 的页永远不预读**
- `ReaderPage.ets:217`：`if (!this.tts.speakPreloaded()) { this.speakChapter(); }`
  → `speakChapter()`（`:246`）读的是 `pageContent[this.currentPage]`，即**刚读完的这一页**
- `TTSManager.ets:244-256` `speak()` **不清 `nextChunks`**（只有 `flipToPage`/`clear` 清）

两个后果：
1. 队列空 → 页末重读本页全文，然后 `setPage(+1)` 才翻页 → "声音比屏幕慢一页 + 同页读两遍"
2. 队列非空（上一章残留的陈旧页）→ `speakPreloaded()` 返回 true，直接播**上一章某页的文本** → 读错内容

修法：预读条件改为"与 chunk 数无关"（页末前 1 段即预读，或读前就预读下一页）；`speak()` 显式 `nextChunks=[]`；`nextChunks` 附带 token（章+页），`speakPreloaded` 前校验；失败回落要"先翻页再读"，绝不能重读当前页。

### B3 【中高】STOPPING 重入重复 stop → 同段读两遍（高）

`TTSManager.ets:191-196` 重入时**又调一次** `engine.stop()`，而 `:378-384` 是"首个 onStop 即 settle"：
```
flipToPage(A)  → STOPPING, stop#1, pending=A
flipToPage(B)  → 重启窗口, stop#2, pending=B
onStop(#1)     → settle → 执行 pending(B) → doSpeak → SPEAKING
onStop(#2)     → SPEAKING+onStop → replay → 再 stop → settle → 再读 B 第 1 段
```
修法：STOPPING 重入只替换 pendingAction + 重启计时，**不再调 engine.stop()**；settle 改为"onStop 后 80~120ms 静默窗口"触发。

### B4 【高】onError 当完成 → 静默漏段（实锤）

`TTSManager.ets:388-401`：
```
if (this.machineState !== SPEAKING) return;
if (!this.isListening) return;
this.targetChunk++;            // ← 错误被当成"读完"
if (targetChunk < chunks.length) this.speakTargetChunk();
```
`online: 1` 下弱网/断网合成失败 → 该段直接消失，用户只感觉"跳了一段"。且 `onError` 不校验 requestId，紧接着同请求的迟到 onComplete 还会再 advance 一次 → **双推进（一次丢两段）**。
修法：onError 语义改 replay 当前段（错误 ≠ 完成），带重试上限；耗尽后暂停并提示，不静默吞内容。

### B5 【中】300ms 常量停等的代价（推测，需日志确认）

`dispatchCallback` 里 `STOPPING + onComplete = ignore`（`TTSStateMachineFlow.ets:57-62`），只有 onStop 能提前停稳。若引擎 `stop()` 只回 onComplete 不回 onStop，每次停都吃满 300ms 静音。代码里存在 `[SETTLE] timeout 300ms (onStop never came)` 这个日志分支，说明**确实出现过**不回 onStop 的情况。验证方式：统计该行在日志中的比例。

### B6 【中】reqId 是假安全（实锤）

- `TTSManager.ets:46` 注释："reqId检查保留为日志辅助（不再做跳过决策——状态机说了算）"
- `ReadingFlow.ets:27-37` `shouldAdvanceOnComplete(reqId, currentReqId, lastCompletedReqId, synthesisDone)` —— **只有 `Ability.test.ets` 调用**，生产零引用

结论：UT 里那些"陈旧 reqId 不推进""重复 reqId 不推进"的用例全绿，但生产路径根本没有这道门。这是"文档/注释声称有防护、实际没有"的典型假安全，也是 B1/B3/B4 类错位无法被拦的原因。

修法：软校验（`if (reqId !== this.requestId) { log; return; }`）挂在三个回调首行，只丢弃不做业务决策——与"状态机说了算"不冲突。

### B7 【中】resume() 读旧页（实锤）

`TTSManager.ets:453-460` `resume()` 只重用旧 `chunks/targetChunk`，不校验 UI 页面是否已变；`AVSessionManager.ets:71-72` 通知栏 play → `tts.resume()`。而暂停态手动翻页（`ReaderPage.ets:332` 附近 `!isListening` 分支）只 `setPage`，不动 TTS。
时序：暂停（页 5，ch=2）→ 滑到页 7 → 通知栏播放 → 读**页 5 第 3 段**，屏幕显示页 7。
修法：`resume()` 前校验 chunks 的"页 token"是否等于当前页，不符则退化为 `speakChapter()`；两套恢复语义合并成一条。

### B8 【中低】改字号后页边界错位（实锤机制）

`ReaderPage.ets:280-296` `commitFontSize()`：重排 → `setPage(newPage)` → `preloadNextPageText()`；但 TTS 的 `chunks` 仍是旧版式当前页文本（注释自己也承认）。预读按新页号取文本 → 新旧坐标混用 → 页末重复/漏段。
修法：字号提交后给预读队列打"版式版本"戳，TTS 推进到页末时校验版本，不符则重新 `speakChapter()`（从当前页首段读）。

### B9 【低】启动恢复位置丢失

`ReaderPage.ets:35` 声明 `startChunk`，全文件只此一处——从未被读取；`aboutToDisappear`/`updatePositionAndPage` 写的是 `tts.getCurrentChunk()`。结果：重开书从页首读，用户要重听半页。
修法：恢复时 `speak(pageText, startChunk)`；`setPage` 不再顺手写 chunk，让"页/段"只有 TTS 一个真值源。

---

## 4. C 类：后台断续 / 被杀 / 哑死

### C1 【高】watchdog 抓不到它要防的那类失效（实锤）

- `TTSManager.ets:331` `armStartWatchdog()`：doSpeak 后武装
- `TTSManager.ets:355` `onStart` 首行 `disarmStartWatchdog()`
- `_briefs/14_tts_rebuild.md:5` 事故原文：`22:19:15.775 onStart(chunk=3/5) → 死寂14秒: 无onComplete无onError无声音`

也就是说：**引擎是先给了 onStart 才死的**。而守卫在 onStart 到达瞬间就撤防了 → 该形态下守卫根本不响。14 号的简报把"onStart 是引擎真活的唯一信号"当成结论，却没有回头检视自家事故日志里 onStart 是"活着时发的"而不是"活着的证明"。

补一条 14 号简报自己记的后续：`22:19:26 回前台 → fgHealthCheck(3秒无推进) → forceRefresh` —— 真正救了场的是回前台健康检查，而 20 号（`EntryAbility.ets:123`）把它删了，理由是"退后台重建已根治"。删掉之后，"onStart 后死寂"这类事故**既没有守卫也没有兜底**。

修法：加"推进看门狗"——在 TTSManager 里记 `lastAdvanceTs/lastAdvanceChunk`，心跳（或独立 15s 定时器）比对：`isListening && SPEAKING && 15s 内 targetChunk 与 reqId 均未变` → 走 `recreateEngine()`；重建后仍不推进 → 回调 `AVSessionManager.setPlaying(false)` 收尾（不能让通知栏永远显示播放中）。

### C2 【高】心跳恒发 PLAY，无进度校验（实锤）

`AVSessionManager.ets:410`：每 15s 无条件 `setAVPlaybackState({state: PLAY, speed, bufferedTime})`；`:400-440` `checkSessionAlive()` 只查 session 存活 + 长时任务，**不查 TTS 是否真的在推进**。
后果：TTS 哑死/放弃重建（`TTSManager.ets:572-576` 置 `isListening=false`）后，心跳仍报 PLAY → 系统认为应用在正常播放（不触发"无有效播放"清理），用户听不到，通知栏卡在播放态，唯一出路是手动暂停再播放。

### C3 【高】退后台重建 = 高风险的"自愈"（实锤 + 高）

- `EntryAbility.ets:132` onBackground → `TTSManager.onAppBackground()`（fire-and-forget）
- `TTSManager.ets:505-541`：`rebuilding=true` → `await recreateEngine()`（shutdown 旧 + createEngine 新）→ 重读当前段
- 失败分支 `:521-526`：`isListening=false; machineState=IDLE` → **永久静默**，没有任何重试或回前台补偿（`:123` 健康检查已删）

风险点：
1. 系统 TTS `createEngine` 是跨进程异步操作，在**正在进入后台**的进程里执行，成功率和耗时都不可控
2. 重建期间（1~2s）是静音；若这期间进程被冻结，`await` 悬停 → 引擎对象处于"旧已 shutdown、新未建成"的中间态 → 回前台后 watchdog 4s 才发现，再重建一次
3. 每次锁屏/切后台都触发一次 → "每次锁屏后要等几秒才有声"、"有时直接没声"

建议：这是 17 号用户拍板的方案，不宜直接推翻；但必须补"重建失败 → 回前台/下次进前台重试一次"的补偿路径（等价于恢复 20 号删掉的健康检查，只是改成只在 `isEngineReady()===false` 时触发，避免误打断长段）。

### C4 【中】"假保活"无降级（实锤）

`AVSessionManager.ets:168-175`：`setSilentModeAndMixWithOthers(true)` 与 `setVolume(0.001)` 各自 try-catch 后只写日志，不重试、不降级、不释放。若两条都失败，保活流以**正常音量**参与播放（虽然 ±1 仍 -90dB，但"有效播放"判定失真）。
建议降级链：silent-mix 失败 → `setVolume(0)`；再失败 → `stop()+release()` 并置 `focusRenderer=null`，别让一个"名义静音实际没静音"的流冒充保活成功。

### C5 【中】长时任务只申请不取消（文档已声明的权衡）

`AVSessionManager.ets:268-270` `stopBackground` 唯一调用点是 `deactivate()`，而 `deactivate()` 只在 `MainPage.ets:65` 的 `aboutToDisappear` 调用。
docs/design/15 §6.5（:389）明确写了这个权衡："暂停后应用仍占用后台 AUDIO_PLAYBACK 配额，直到 deactivate…可能被系统判定为后台资源占用过多"。
所以这**不是新缺陷**，但 21 号的 SIGKILL（13:37 听书被突然杀）说明这个被接受的风险已经开始兑现。建议：暂停超过 N 分钟（如 10 分钟）或本次播放累计 X 小时后主动 `stopBackground`，播放时再申请。

### C6/C7/C8/C9（中/低）

- C6 `AVSessionManager.ets:201-205`：session 为 null → 直接 return，连心跳都不起（心跳本身是重连看门狗）。建议先 `await init()` 再继续。
- C7 `:237-245`：`startBg` 失败只回滚会话 state，TTS 仍在读、伪流仍在写、心跳已启 → 退后台即被杀而不自知。
- C8 `AVSessionBg.ets:16`：`if (holder.isBgRunning || !holder.context) return true;` —— context 为空时返回"成功"，上层 `this.isBgRunning = await startBg(...)` 会假阳性。
- C9 `TTSManager.ets:505`：`onAppBackground` 无 `if (this.rebuilding) return;` 单飞锁，而调用方是 fire-and-forget；快速 bg→fg→bg 可并发两次 `recreateEngine`。

---

## 5. D 类：内存

### D1 【高】本地 TXT 导入的峰值内存（实锤）

`BookshelfActions.ets:26-45`：
```
stat.size > 50MB → 拒绝
buf = new ArrayBuffer(stat.size);      // 整文件进 ArrayBuffer
fileIo.readSync(file.fd, buf);         // 同步读（阻塞主线程）
const bytes = new Uint8Array(buf);
const content = decoder.decodeWithStream(bytes);  // 全量解码成 JS 字符串
```
再进 `LocalBookManager.importBook` → `TxtParser.parseChapters` → `content.split('\n')`（`TxtParser.ets:119`）。

量级估算（50MB 中文 TXT）：ArrayBuffer 50MB + 解码后字符串 ~33MB + 行数组 20~50MB + 逐章 `join` 副本 ~33MB → **峰值 90~120MB**。ArkTS 堆配额通常远低于此。
这既是 OOM 风险，也是"导入大书时卡死/被系统杀"的合理解释（同步读还会触发 `loopObserver` 3s 冻结告警）。
建议：改 `fileIo.createStream` 分块读 + 逐行状态机拼章；上限从 50MB 降到 10MB，或加"解码后字符预算"（如 800 万字符）保护。

### D2 【中】chapterCache 单本无上限（实锤）

`LocalBookManager.ets:41/97-127/139-153`：`clearOtherBooks(bookKey)` 只删"别的书"的键，**当前书的章节缓存只增不减**。一章 6~10KB，连读 1000 章 ≈ 8~10MB。听书正是"连续跨章"场景，是长时间听书里唯一稳定增长项。
建议：`set` 后 `if (chapterCache.size > 40)` 按 Map 插入序删最旧（Map 保序，零新结构）。

### D3 【低】indexCache 跨书累积（实锤）

`LocalBookManager.ets:44/68-76/305`：每本导入书的全章名数组常驻（3000 章 ≈ 0.2~0.3MB/本），无淘汰。
建议：超过 5 本删最旧。

### D4 【中】日志无大小上限 + 导出全量读（实锤）

`FileLogger.ets:205-211` 只按"文件个数 ≤ 3"清理，没有单文件大小上限、没有轮转；`LogExporter.ets:57` 导出时 `getLatestLogContent()` 把整个文件读成字符串再按行 `split`。
按当前日志密度（每 chunk 约 7 行、2.3s 一段）估算 **1.4MB/小时**，8 小时听书 12~14MB/天，3 个文件约 40MB；导出瞬时 40~60MB。
建议：`MAX_FILE_BYTES`（8MB）+ flush 前 `statSync` 超限滚动；导出改"尾部读"（取 size，`readSync` 偏移最后 256KB）。

### D5 【中】单例持有页面闭包（实锤，有界）

- `ReaderPage.ets:117`：`AVSessionManager.getInstance().onChapterNavigate(() => this.nextChapter(), () => this.prevChapter())`
- `AVSessionManager.ets:445-448`：单例字段 `chapterNextCallback/chapterPrevCallback`
- `ReaderPage.ets:168-175` `aboutToDisappear()` 只清了 TTS 三个回调，**没清这两个**

持有链：`AVSessionManager.instance`(static) → callback → `ReaderPage.this` → `@State content/paragraphs/pageContent` + `params.chapterList`（整本目录）+ `controls`。
好消息：下次进阅读页会被覆盖，所以是**有界 1 份**，不是无界泄漏；坏消息：退出阅读页后这坨内存不再释放（3000 章目录 ≈ 0.7~1MB + 页面文本）。
建议：加 `clearChapterNavigate()`，在 `aboutToDisappear` 与 TTS 回调一起清。

### D6 【高】水位只取证不处置（实锤）

- `MyAbilityStage.ets:20-41`：CRITICAL / BACKGROUND_CRITICAL → `logCritical` + `flushNow`，**零处置**
- `AVSessionManager.ets:332-346`：rss ≥ 80% 配额 → 只走 `logCritical` 通道
- `MemWatermark.ets:64-81` 判定本身正确（边界不误报）

系统杀进程前给的分级预警是最后窗口，只写日志等于"留下遗言但不动手"。
建议在 CRITICAL 分支补处置：`ContentCache.clearAll()` → `LocalBookManager` 清 chapterCache → `TTSManager` 清 `nextChunks` → `flushNow()`。这几步都不影响正在播放的 chunk。

### D7 【低】init 并发无守卫（高）

`TTSManager.ets:131-140`：`if (this.engine) return;` 之后 `await createSystemEngine()` —— 两个并发调用方都在 `engine===null` 时进入，各自创建一个引擎，后者覆盖前者 → 先前那个引擎永不 shutdown。
调用点：`MainPage.ets:58`、`ReaderPageHelper.ets:75`（`speakChapterPage` 的 else 分支）。
建议：加 `initPromise` 单飞。

---

## 6. 已核查无问题（防误报）

| 项 | 结论 | 证据 |
|---|---|---|
| UNDUCK → resume 的回归 | **已修，无回退** | `AudioInterruptHandler.ets:110-122` 纯日志无动作，与 docs/06 §7.3 一致 |
| `STREAM_USAGE_AUDIOBOOK` | **已用** | `AVSessionManager.ets:163`、`TTSAudioHelper.ets:28`；docs/09 §六-1 已落地 |
| AudioRenderer 重建后重设 silent-mix | **已做** | `:169`（holdFocus）+ `:377`（recoverFromSuspend） |
| 9800005（任务已申请）处理 | **正确** | `AVSessionBg.ets:32-37` |
| 挂起监听幂等注册 | **正确** | `AVSessionBg.ets:62-64` |
| `onStop` 复用为播放/暂停切换 | **是设计，不是缺陷** | docs/design/15 §4.3（:218-233）明确写"停止=丢失位置，体验差，故复用为 toggle" |
| 暂停不取消长时任务 | **是设计权衡** | docs/design/15 §6.5（:389）已声明代价 |
| ContentCache 容量上限 | **有 LRU** | `ContentCache.ets:6-7` 30 章 / 10 目录，超限淘汰到 15 |
| TTS chunks 在 pause/stopOnly 后保留 | **设计需要** | 切章有 pause+clear，shutdown 有清 |
| 字体/图片资源未释放 | **不适用** | 全仓无 `registerFont`/`Image()`/`PixelMap`，封面只存字符串 |
| 定时器泄漏 | **全部配对清理** | stopSettle/startWatchdog/periodicFlush/heartbeat/memMonitor/sleepTimer |
| module.json5 配置 | **正确** | `backgroundModes:["audioPlayback"]` + `KEEP_BACKGROUND_RUNNING`，未误用 audioRecording |

> 文档与代码漂移（顺手记下）：docs/analysis/02 写 `MAX_TOCS=50`，代码是 10；docs/06 §4 写"填充全 0 静音 PCM"，代码是 ±1 方波。

---

## 7. 与 GLM 时代判断的对比（用户特别问的）

### 7.1 GLM 做对的（不该推翻）

| 结论 | 评价 |
|---|---|
| DUCK/UNDUCK 只取证不动作（06 §7） | **对**，且是全项目最漂亮的一次"先取证后动作"。这次审计确认无回退 |
| 锁屏跳段的 pendingComplete/停稳协议（06 §3） | **方向对**，解决了"误报完成"这个真问题 |
| 退后台销毁重建（17 号） | **方向对**：一次性根治"提前完成/迟到余波/哑死"三种病，比 stepBack 补丁干净 |
| 引擎哑死自动重建（14 号） | **对**，但信号选错（见 7.3） |
| 内存取证三件套（21 号） | **对**，方法专业（errorManager 四路 + onMemoryLevel + 配额 80% 阈值），只是没接处置 |
| 反复强调"有回调时不估算"（错题#7） | **对**，方法论层面的正确结论 |

### 7.2 GLM 没发现的（本次新增，且都是它能发现的）

1. **`clear()` 与停稳协议的交互缺口**（B1）——这是 v2.0.5 重构后遗留的新洞；GLM 重构了状态机，却没检查所有"绕过状态机的旧入口"（clear/pause 组合）。
2. **单 chunk 页永不预读**（B2）——预读条件是 `totalChunks > 1`，一行代码就能看出来；文档里"预加载下一页"被当成已完成功能。
3. **`onError` 把错误当完成**（B4）——`online:1` 下断网必现漏段，属于"错误路径从未被走过"的盲区。
4. **reqId 假安全**（B6）——注释说"保留为日志辅助"，实际生产零调用；UT 却有一整套 reqId 用例，绿得毫无意义。
5. **watchdog 抓不到 14 号事故本身**（C1）——最讽刺的一条：**用事故日志写的简报，却没拿事故日志回头验证信号定义**。
6. **删掉回前台健康检查时没有补偿**（C3）——"双保险"变"单保险"，而单保险（watchdog）恰好对主要失效形态失灵。
7. **进度维度缺失**（C2）——整套保活机制只看"会话/任务/引擎对象"是否活着，从不看"朗读是否真的在往前走"。
8. **导入峰值内存**（D1）——15 号简报只论证了"常驻不再灌缓存"，没看"峰值"。
9. **日志无上限**（D4）——属于"监控组件自己不受监控"。
10. **holdFocus 非幂等**（A2）——重复播放/跨章的累积副作用。

### 7.3 GLM 判断有误 / 需要修正的

| GLM 的判断 | 实际情况 | 影响 |
|---|---|---|
| README/注释："40Hz 保活音，物理不可闻" | 44.1kHz 采样率下是 **110.25Hz** | 结论建立在错误采样率上；幅度仍 -90dB 所以"不可闻"结论侥幸成立，但推理链是错的 |
| 14 号："onStart 是引擎真活的唯一信号" | onStart 只是"活着时发出的信号"，14 号事故正是 **onStart 之后**死寂 | 守卫覆盖面与事故形态错位 |
| 20 号："退后台重建已根治后台哑死，回前台无需再检" | 重建失败即永久静默，无兜底 | 把"新增机制"当成"成熟机制" |
| 46 行注释："reqId 检查保留为日志辅助" | 生产路径未调用 | 假安全 |
| 02 架构约束：`MAX_TOCS=50` | 代码 10 | 文档漂移 |
| 06 §4："静音流填全 0" | 代码 ±1 方波 | 文档漂移 |

### 7.4 差异总结（不吹不黑）

- **GLM 强在**：现象归因、文档沉淀、纪律（错题本/防护规则/测试优先），以及"先取证再动作"的克制。它的修复方向 90% 是对的。
- **GLM 弱在**：**机制自洽性交叉验证**。它的判断几乎都是"单点论证"——看到 stop 有 onComplete 就加延迟，看到 onStart 正常就当作活信号，看到预读触发就认为预读完成，写完注释就认为防护存在。**缺少一次"假设我的防护失效"的反向推演**（red-team），而这恰好能发现 B1/B6/C1 这类"防护与被防护对象错位"的问题。
- **本次审计的差异**：把四条链放在一起看时序组合（clear+pause+speak、双 stop+双 onStop、预读失败+翻转、重建失败+回前台），并用"525 条 UT 全绿"这条事实反推"哪些是测试盲区"——**纯函数 UT 覆盖不到时序组合，这是测试体系的系统性盲区，不是某一条用例的遗漏**。

---

## 8. 加固路线图

> 原则：先堵"内容丢失/永久无声"，再修"重复/跳段"，最后做"音质路线"。每项都给出验收方式。

### P0（内容正确性 + 不再永久哑，建议本次迭代）

| 项 | 改法 | 验收 |
|---|---|---|
| P0-1 B1 | `clear()` 在 `machineState !== IDLE` 时不动状态机/settle timer，只清业务数据 | node UT：pause→clear→speak 的事件序列下，迟到 onComplete 不触发 advance |
| P0-2 B4 | `onError` 改 replay 当前段（带重试上限），耗尽则暂停并提示 | UT：onError 后 targetChunk 不变；重试 3 次后 isListening=false |
| P0-3 B2 | 预读条件与 chunk 数解耦；`speak()` 清 `nextChunks`；`nextChunks` 带章+页 token 校验；回落分支"先翻页再读" | UT：单 chunk 页页末 → 下一页文本被读、本页不重读；陈旧 token → 拒绝消费 |
| P0-4 C1+C2 | 加"推进看门狗"（15s 内 targetChunk+reqId 均未变且 SPEAKING → recreateEngine）；放弃重建时回调 `setPlaying(false)` 收尾 | 设备日志：人为冻结引擎 15s，应出现重建或正确收尾 |
| P0-5 D6 | `onMemoryLevel` CRITICAL / rss>80% → 清 ContentCache + chapterCache + nextChunks + flushNow | UT：mock CRITICAL 后断言三个 clear 被调 |
| P0-6 D1 | 导入改分块流式；上限 10MB 或字符预算 | 10MB 中文 TXT 导入后 rss 峰值 < 80MB（设备实测） |

### P1（体验：重复/停顿/状态漂移）

- P1-1 B3：STOPPING 重入不重复 `engine.stop()`；settle 改 80~120ms 静默窗口
- P1-2 B6：三回调首行加 reqId 软校验（仅丢弃）
- P1-3 B7：`resume()` 校验页 token，不符退化为 `speakChapter()`
- P1-4 C3：重建失败补"下次进前台/回前台重试一次"（只在 `isEngineReady()===false` 时触发）
- P1-5 C6/C7/C8：`setPlaying` 先 init 再继续；startBg 失败要覆盖 holdFocus/心跳/TTS；`startBackground` 的 context 空返回 false
- P1-6 A2：holdFocus 幂等（started 标志 + writer 提字段 + 先 off）
- P1-7 C4：静音设置失败降级链（silent-mix → volume 0 → release）
- P1-8 A4：PAUSE/STOP 时同步 `setPlaying(false)`，RESUME 时 `setPlaying(true)`
- P1-9 D2/D4/D5：chapterCache 上限 40、FileLogger 8MB 轮转、`clearChapterNavigate()`

### P2（音质路线 + 打磨）

- P2-1 A5：评估 `playType:0` + 自持 AudioRenderer 播 PCM——同时解决"有效音频"（C 类）与音质；这是唯一能根治"伪流保活 + 窄带音质"的架构改动
- P2-2 A1：保活波形半周期按采样率反推，统一采样率真值源（删掉只被测试用的 `TTSAudioHelper` 或让它成为唯一来源）
- P2-3 A3：评估淡出（引擎不支持则靠短段合并减少启停次数）
- P2-4 B8/B9：版式版本戳；启动恢复 `startChunk`
- P2-5 短段合并（≤120 字相邻段合并成一 chunk）——同时减启停次数、减爆音、减段间缝

### 建议补的测试类型（当前 525 用例的系统性盲区）

现在 `tests/node` 全是纯函数断言，覆盖不到时序。建议加"**假引擎驱动的时序组合测试**"：
```
fakeEngine = { speak(), stop() 可控触发 onStart/onComplete/onStop/onError }
场景表：stop→(迟到 50ms)onComplete / 双 stop→双 onStop / pause→clear→speak 全套 / onError→onComplete
断言：targetChunk 序列、isListening、machineState 终态
```
这类测试能一次性锁死 B1/B3/B4/B6，且不需要设备。

---

## 9. 待设备验证清单（用 App 自带 EV/ST 日志就能判）

| 待验证 | 怎么看 | 判据 |
|---|---|---|
| B5 STOPPING 是否吃满 300ms | grep 日志 `[SETTLE] timeout 300ms (onStop never came)` | 占比 >20% → 改成静默窗口方案收益大 |
| B3 双 onStop | 统计 `onStop reqId` 与 `doSpeak` 配对 | 同一段出现两次 doSpeak → 确认 |
| B2 单 chunk 页重读 | 统计 `[speakPreloaded]` vs `[speakChapter]` 在页末的分布 | 页末出现 `speakChapter` 且 `currentPage` 未+1 → 确认 |
| C1 推进看门狗必要性 | 统计 `onStart` 后 15s 无 `advance` 的次数 | 出现即证明现有守卫有洞 |
| C3 重建耗时/失败率 | `[onAppBackground] rebuild done` 的间隔、`rebuild FAILED` 出现率 | 失败 >0 即证明需要补偿路径 |
| A5 在线合成占比 | 断网试听 5 分钟 | 断网后整段消失（onError advance）即实锤 B4 |
| D1 导入峰值 | 导入 10MB/50MB TXT，看 `[memDetail]` rss | 50MB 文件 rss 峰值 >200MB → 必须改流式 |

---

## 10. 一句话结论

**GLM 已经在"方向"上做对了大部分，剩下的是"机制之间互相打架"的部分**：停稳协议被 `clear()` 拆窗、预读在单段页失效、错误被当成完成、reqId 校验是空壳、看门狗盯着错信号、内存只记账不动手。这 6 处不需要重写架构，都是几十行以内能堵住的口子，其中 B1/B2/B4 会直接表现为用户嘴里的"跳段/重复/漏读"，C1/C2/D6 直接对应"后台断了再也不恢复"和"被杀"。

---

# 11. 第二轮：GLM-5.3-Flash 红队审查与方案修订（2026-11-02）

> 用另一实例（provider=volcengine, model=glm-5.3-flash）对第 8 节 P0 方案做红队审查，要求它自己打开源码核验。

## 11.1 审查裁定

| 我的结论 | GLM 判定 | Lead 终裁 |
|---|---|---|
| B1 clear() 破坏停稳窗口 | 成立，但暴露面要修正 | **采纳修正**：只有"SPEAKING 中途走 loadContent"才暴露；自动续读（onChunkComplete 先置 IDLE 再回调）反而安全；本地书因 getChapterContentAsync 内部全同步（`LocalBookManager.ets:114-131`）同样在风险窗内，不限缓存命中 |
| B2 单 chunk 页不预读 → 重读 | 成立；1-chunk 页频次是"中高"（`Pagination.ets:36-46` 长段横切导致碎片页只有 1 段） | **采纳**，严重度维持 高 |
| B2 附带："speak() 不清 nextChunks → 读错页/章" | **证据不足**：跨章必经 clear() 已清空；消费点唯一且顺序上拿不到陈旧值 | **我判错，撤回该半条**；真实残留风险只在字号重排路径（并入 B8） |
| B4 onError 当完成 | 代码行为成立；"断网必走 onError"证据不足（14 号事故是"无任何回调"） | **采纳**：行为确凿、触发条件降为"待实测"，仍要修 |
| C1 watchdog 抓不到 post-onStart 死寂 | 成立 | 维持 高 |
| C2 心跳无进度校验 | 成立 | 维持 高 |
| D6 预警只取证不处置 | 成立，且注明是 21 号"刻意只取证"的设计取舍缺口 | 维持 高 |
| B6 reqId 假安全 | 成立，但**措辞要改**：注释是诚实的，状态机取代 reqId 是有意重构 | **采纳修正**：改称"状态机缺请求身份这道输入"，不叫假安全 |
| A2 holdFocus 非幂等 | 成立，触发频率比我写的更高（不止跨章，AVSession play/stop 也调） | 维持 中高 |
| A1 40Hz/110Hz | 算术成立，确实不是可闻源 | 维持 中（注释失真级别） |
| C3 退后台重建无兜底 | 成立，且指出失败分支连 watchdog 都不复原 | 维持 高 |
| D1 导入峰值内存 | 成立 | 维持 高 |
| D5 单例持有页面闭包 | 成立，有界 1 份 | 维持 中 |

## 11.2 GLM 抓到的方案坑（我的原方案确实会出错）

| 我的原方案 | 坑 | 修订后 |
|---|---|---|
| P0-1 "clear() 不动状态机，只清数据" | STOPPING 时若 pendingAction 非空，停稳后会执行"读已清空的 chunks" → 静默吞掉播放请求（`TTSManager.ets:303-307`） | 三分支：IDLE→直接清；SPEAKING→`requestStopThen(null,'clear')` 先进窗口再清；STOPPING→清数据 + **pendingAction 置 null**，保留 timer 不动状态 |
| P0-4 "15s 内 targetChunk 未变 → recreateEngine" | **必然误杀**：chunk 上限 8000 字（`TTSManager.ets:15`），正常长段要读几十秒到几十分钟，15s 阈值会每段都重建 | 改"时长预算制"：`expectedMs = 字数 × 每字毫秒 / speed × 2`，下限 60s；三级响应 forceRefresh → recreateEngine → pause 收尾 |
| P0-5 "清 chapterCache" | `chapterCache` 是 private 且没有整清方法（`LocalBookManager.ets:41`），且清掉当前书会让"回看/重听"变网络重载 | 新增 public 接口 + **豁免当前 bookKey** |
| P0-6 "上限 50MB→10MB" | 是产品能力回退，50MB 书直接拒收会伤真实用户 | 保留 50MB，改**全流式**；尾部目录检测需先 seek 末 64KB 单扫一遍 |
| P0-3 "禁止重读当前页" | 直接调换 `handlePageComplete` 语句顺序会打乱 `ttsPageStartPara`（`ReaderPage.ets:218` 只在预读成功分支赋值）与 AVSession 进度 | 先 `setPage(+1)` 再 `speakPreloaded()`，失败回落 `speakChapter()`；同步处理 ttsPageStartPara |

## 11.3 GLM 新增发现（Lead 已回源码复核，全部成立）

| 新增 | 位置 | 严重度 | 说明 |
|---|---|---|---|
| D8 日志同步 IO 卡主线程 | `FileLogger.ets:81-90`（logCritical 直接 flush）+ `:119-141`（accessSync/openSync/writeSync/closeSync 四连同步） | 中 | log() 有 1s 防抖，但 logCritical 遍布每个 TTS 回调/ST/EV 事件/心跳/15s 内存巡检 → 朗读中每段多次同步落盘，是主线程毛刺源。**P0 各项会进一步增加 logCritical 频率，必须先降压** |
| D9 导入冻结 UI | `BookshelfActions.ets:34-52` + `TxtParser.ets:118-145` | 中 | 不止峰值内存：open/stat/read/decode/split 全在 UI 线程同步执行，50MB 文件冻结数秒无进度无取消。与 D1 合并修 |
| C10 心跳重连谎报状态 | `AVSessionManager.ets:402-405` → `:110-123` | 低 | 会话抖动触发 init() 重连，会先把 metadata 写成"准备中"、播放态置 PAUSE；正在收听时通知栏最长 15s 显示暂停 |
| C11 resume() 死端 | `TTSManager.ets:453-460` | 低 | 先把 isListening 置 true 再做 `if (!engine || targetChunk>=chunks.length) return;` → 页读完待接续窗口收到播控 play，得到"isListening=true 但无声无调度无看门狗"的假播态，只能手动暂停再播 |

## 11.4 GLM 的最终裁定

> 需修正后可用——12 条结论 11 条成立；P0-1/P0-2/P0-3/P0-5/P0-6 方向对但各有必须补的缝；P0-4 按 15s 阈值实现会必然误杀长段落，必须改成时长预算制。

Lead 采纳全部修正，形成第 12 节最终方案。

---

# 12. 最终方案（修订版）

## 12.1 优先级重排

P0 从 6 项变 7 项：新增"日志降压"必须排在第一（否则后续所有加固都会加剧主线程卡顿）。

| 序 | 项 | 文件 | 改动量 | 验收 |
|---|---|---|---|---|
| P0-0 | 日志降压：logCritical 改走防抖队列，只有 crash/memLevel 立即 flush | FileLogger | ~30 行 | 朗读中主线程无同步 IO；onLoopTimeOut 不再出现 |
| P0-1 | clear() 三分支（IDLE/SPEAKING/STOPPING），STOPPING 保留 timer 且 pendingAction 置 null | TTSManager.clear + 一个 UT | ~25 行 | UT：pause→clear→speak 下迟到 onComplete 不 advance；STOPPING 中 clear 后 settle 不朗读不崩 |
| P0-2 | onError：reqId 软校验 + replay 当前段 + 每段重试上限 2 → 耗尽走 pause 全链 + 连续失败升级 recreateEngine | TTSManager.onError | ~35 行 | UT：onError 后 targetChunk 不变；重试耗尽后 isListening=false 且 setPlaying(false) 被调 |
| P0-3 | 预读解耦 + 消费点重排（先 setPage 再读）+ 章页 token；speak() 清 nextChunks | ReaderPage + TTSManager + ReaderPageHelper | ~40 行 | UT：单 chunk 页页末 → 下一页被读、本页不重读；字号变更后 token 失配则拒绝消费 |
| P0-4 | 推进看门狗（**时长预算制**，非固定 15s）+ 三级响应 | TTSManager + AVSessionManager 接线 | ~50 行 | 设备：人为冻结引擎，60s+ 后应触发 forceRefresh→重建→收尾；正常长段不误杀 |
| P0-5 | 内存 CRITICAL 真清缓存（豁免当前书）+ LocalBookManager 新增 public 清接口 | MyAbilityStage + LocalBookManager | ~30 行 | UT：mock CRITICAL 断言三个 clear 被调且当前 bookKey 被保留 |
| P0-6 | TXT 导入全流式（分块读 + 流式解码 + 逐行拼章 + 尾部 64KB 预扫目录）+ 分片 yield | BookshelfActions + TxtParser | ~120 行 | 设备：50MB 中文 TXT 导入，rss 峰值 < 120MB、UI 不冻结 |

## 12.2 明确不做（本次）

- 不改 `playType:0` + 自持 AudioRenderer（架构级，需单独评估，收益大但风险高）
- 不动停稳协议的核心状态机（只修 clear() 与它交互的那一个缺口）
- 不推翻 17 号"退后台销毁重建"（用户拍板的方案），只补失败兜底
- 不改长时任务"暂停不取消"的权衡（文档已声明），只在 P1 评估"暂停 N 分钟释放"
- 不改 A1 波形参数之外的东西（110Hz 不可闻，仅修注释与采样率真值源）

## 12.3 新增测试类型（当前 525 用例的系统性盲区）

假引擎驱动的时序组合测试（纯 node，无需设备）：
```
fakeEngine 可编程触发 onStart/onComplete/onStop/onError
场景：stop→迟到 onComplete(50ms/500ms) / 双 stop→双 onStop / pause→clear→speak 全链 /
      onError→迟到 onComplete / 重建窗口内旧回调 / 页末单 chunk 页
断言：targetChunk 序列、isListening、machineState 终态、setPlaying 调用序列
```
这套能一次性锁死 B1/B3/B4/B6，且防复发。

## 12.4 执行顺序

1. P0-0（日志降压）—— 先做，否则后续验证会被主线程毛刺污染
2. P0-1 → P0-2 → P0-3（三条都在 TTS 内容链路，一起做一起测）
3. P0-4（看门狗，需要 P0-0 之后的干净日志才能定阈值）
4. P0-5（内存处置，最小风险）
5. P0-6（导入流式，最大改动量，独立提交）
6. 全量 525 回归 + 新增时序用例 + 设备验证（用第 9 节的 grep 判据）

---

# 13. 第三轮：两个独立 CLI 进程交叉审查（opencode v2.0.28）

> 与前两轮不同：这次不在本会话内起子 agent，而是用 `opencode run` 起**两个独立进程**（不同模型）审同一份方案，各自读源码核验。
> 命令：`opencode run --model gateway/glm-5.3-flash --auto`（GLM-5.3-Flash）与 `--model gateway/deepseek-v4-pro`（DeepSeek-V4-Pro），cwd=仓库根。
> 输出：/tmp/audit/glm.out、/tmp/audit/ds.out（含 ANSI，已 strip）

## 13.1 两家结论

| 审查方 | 总结论 | 必须改 |
|---|---|---|
| GLM-5.3-Flash（独立进程） | 需修正后可用 | P0-1 砍 SPEAKING 分支 + 补 pendingText 清理；P0-3 补 ttsPageStartPara/书签基准；P0-4 补每字毫秒来源 + onStart 锚点；P0-5 标注治标或并入 D2 治理；补 Q5 两条 |
| DeepSeek-V4-Pro（独立进程） | 需修正后可用 | P0-0/P0-1/P0-2/P0-3/P0-4（阈值做实 + 收尾接 setPlaying(false)）；补"定时停路径接 setPlaying(false)" |

两家独立得出的**同一组结论**（可信度高）：
1. P0-1 三分支照字面写有洞，且可简化
2. P0-4 的"每字毫秒"在 TTSManager 里不存在，必须新增常量
3. P0-3 的"先 setPage 再 speak"会破坏 `ttsPageStartPara` 与书签基准
4. P0-4 属治标（根因 online:1 + 伪流未除）

## 13.2 两家各自挖出的新问题（Lead 已回源核验，全部成立）

| # | 新问题 | 位置 | 核验结果 |
|---|---|---|---|
| N1 | `clear()` 不清 `pendingText/pendingStartChunk` | `TTSManager.ets:64-65`、`:246` 写入、`:138` init 消费、`:617-631` clear 不清 | **实锤**：冷启动 speak 暂存旧章文本 → 切章 clear 后 init 完成仍会复活朗读旧章 |
| N2 | 定时停路径不接 AVSession 收尾 | `ReaderPage.ets:82`、`:212` 只有 `tts.pause(); tts.clear()`，无 `setPlaying(false)` | **实锤**：定时结束后心跳 `AVSessionManager.ets:410` 仍每 15s 刷 PLAY → 通知栏卡播放、长时任务不释放 |
| N3 | 冷启动首听无保活 | `ReaderPageHelper.ets:75-77` 的 `init().then(() => tts.speak())` 分支**从不调 setPlaying(true)**（对照 `:73`） | **实锤**：TTS 在读但无心跳/长时任务/focusRenderer，退后台必失保，比 C6 更隐蔽 |
| N4 | 加载失败静默 | `ReaderPage.ets:205` catch 里 `errorMsg=''` + `autoContinue=false` | **实锤**：跨章加载失败无声死、无提示无重试；本地书 `statusMsg` 永久卡"正在加载" |
| N5 | C11（resume 假播态）在最终方案无落点 | 第 11.3 节发现，第 12 节未安排 | 属实，本轮补进 P0 |
| N6 | `ttsPageStartPara` 重排后错位 | `ReaderPage.ets:218` 用 `pageParaStart[currentPage+1]`，仅在预读成功分支赋值 | **实锤**：先 setPage(+1) 后该表达式指向下下页 |
| N7 | 书签 chunk 错页 | `ReaderPage.ets:312` `updatePositionAndPage(..., tts.getCurrentChunk(), ...)` | **实锤**：先 setPage 时 targetChunk 还是旧页末段，需要后补写或传 0 |

## 13.3 最终采纳：P0-1 简化为"只清数据，不动状态机"

两家都建议更简的写法，Lead 采纳（比三分支更小、更安全）：

```
clear() {
  // 数据立即清，不依赖任何 pendingAction
  disarmStartWatchdog(); rebuildCount=0; isWatchdogReread=false;
  cancelStopSettleTimer() 只在 IDLE 时调用；  // STOPPING 时保留 timer 让它自然收口
  chunks=[]; chunkParaMap=[]; nextChunks=[]; nextChunkParaMap=[];
  targetChunk=0; isListening=false; requestId='';
  pendingText=''; pendingStartChunk=0;          // ← N1 修复
  pendingAction=null; pendingActionName='';     // ← 中和，settle 后不会执行过期动作
  if (machineState===SPEAKING) machineState=IDLE;  // 裸调兜底（生产三处都先 pause，理论不可达）
}
```
关键点：`isListening=false` 已足以让 SPEAKING 态迟到回调走 `IGNORED_notListening`（`TTSStateMachineFlow.ets:66-68,72-74`），不需要靠状态机吸收；STOPPING 由既有 timer 必然收口（`:197-201,218-237`）。

## 13.4 最终采纳：P0-3 的正确执行顺序

```
// 原序（错误）：speakPreloaded/speakChapter → 设 ttsPageStartPara(currentPage+1) → setPage(+1)
// 新序：
1. const newPage = currentPage + 1;
2. setPage(newPage);                                  // 页面/高亮基准先就位
3. ttsPageStartPara = pageState.pageParaStart[newPage] || 0;   // 用新页，不再 +1（N6）
4. if (!tts.speakPreloaded()) speakChapter();
5. 书签修正：speakPreloaded 内部 targetChunk 归 0 后再落盘
   （或在 step 2 传 0，由 onStateChange 首次回调补写）（N7）
```

## 13.5 最终方案 v3（10 项，分三批）

### 批次 A：内容正确性（先做，改动集中在 TTS 链路）

| 项 | 内容 | 采纳的修订 | 验收 |
|---|---|---|---|
| A1 = P0-0 | 日志降压：logCritical 走防抖队列，仅 crash/memLevel 立即 flush | 保留 | 朗读中主线程无同步 IO |
| A2 = P0-1 | clear() 只清数据，不动状态机（见 13.3） | 采纳两家简化版 + N1 | UT：迟到 onComplete 不 advance；clear 后 init 不复活旧文本 |
| A3 = P0-2 | onError：reqId 软校验 + replay 当前段 + 每段重试 2 次 → 走 pause 全链 → 连续失败升级重建 | 保留（注明治标，根因 online:1 见 P2-1） | UT：onError 后 chunk 不推进 |
| A4 = P0-3 | 预读解耦 + 按 13.4 新序重排 + 章页 token | 采纳 N6/N7 | UT：单 chunk 页不重读本页；高亮/书签不错页 |
| A5 = N2 | 定时停（`ReaderPage.ets:82,:212`）补 `AVSessionManager.setPlaying(false, ...)` | 新增 | UT/设备：定时结束通知栏转暂停、长时任务释放 |
| A6 = N3 | `ReaderPageHelper.ets:75-77` 冷启动分支补 `setPlaying(true)` | 新增 | 设备：冷启动首听后退后台不掉保活 |
| A7 = N4 | `loadContent` 失败：不清空 errorMsg，改为提示 + 自动重试 1 次 + 失败可手动重试 | 新增 | 断网跨章：有提示、可恢复 |
| A8 = N5/C11 | `resume()` 早退分支回滚 `isListening=false` 并 notifyState | 新增 | UT：chunk 越界时 resume 不产生假播态 |

### 批次 B：自愈

| 项 | 内容 | 采纳的修订 | 验收 |
|---|---|---|---|
| B1 = P0-4 | 推进看门狗：**新增 `MS_PER_CHAR` 常量**（初始复用 AVSession 的 300ms/字）+ `lastChunkStartTs/lastChunkCharCount` 字段（doSpeak 记录、onStart 刷新）；预算 = `字数×MS_PER_CHAR/speed×2`，下限 60s；**锚点从 onStart 起算**（doSpeak→onStart 已由 4s watchdog 覆盖）；三级响应：forceRefresh → recreateEngine → `tts.pause()` 全链收尾 | 采纳（阈值量做实 + 锚点） | 设备：长段落不误杀；冻结引擎能自愈 |

### 批次 C：内存

| 项 | 内容 | 采纳的修订 | 验收 |
|---|---|---|---|
| C1 = P0-5 | 内存 CRITICAL 真清缓存（豁免当前 bookKey）；**同批补 D2/D3 容量上限**（chapterCache 40 条、indexCache 5 本），否则仍是治标 | 采纳 GLM 的"标注治标"意见，升级为"治标+治本同批" | UT：清缓存被调且当前书保留；长书连读 chapterCache 不超限 |
| C2 = P0-6 | TXT 导入全流式 + 分片 yield | 保留（末尾 64KB 预扫目录） | 50MB 文件 rss<120MB、UI 不冻结 |

## 13.6 三轮审查的共同结论（沉淀）

1. **方向无误**：B1/B2/B4/C1/C2/D6 六条根因，三轮独立审查无一人反对。
2. **风险全在实现细节**：clear() 的字段遗漏、看门狗的阈值来源、翻页重排的基准顺序——这些是"写代码时才会踩到"的坑，纯文档级审查抓不到，必须真的看代码。
3. **值得复用的审查方法**：不同模型 + 不同进程 + 要求给行号，比同会话自我复述有效得多。
