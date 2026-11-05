# 黑盒能力图谱（Blackbox Capabilities）

> **依据**：`.expert-plans/26-doc-cleanup-plan.md` §1.2（BB-01~07 口径）+ §2 T3 + M0-D8（口径成立，读者 = 人 + AI）
> **核验基线**：v2.3.15 / HEAD `5fcca35`｜**全部结论于 2026-11-03 只读复核**（命令见每条 ⑤；一键复跑 `.expert-plans/T3-证据核验.sh`）
> **性质**：只读图谱。不改代码、不改既有文档；引用一律 `文件:行`，**以代码为真相、以文档为证据**。
> **证据强度标记**：`【代码实测】` = 当次 grep/读码确认；`【文档二手】` = 数字取自转述设备日志的文档（原始日志未入库）；`半核实` = 仓库内无该数字的直接证据。
> **行数合规**：本文件 391 行（`wc -l`），未超 M0-D5「文档 ≤400 行/篇」；若后续扩条目逼近 400 行，按 T1 §7 口径登记或拆分，不得悄悄超标。

## 0. 口径与字段

**黑盒** = 本项目不实现、但其行为显著决定 App 可观测表现的外部/系统组件（§1.2 原定义）。分两类：**运行时黑盒 BB-01~05、BB-07**（影响用户侧，必须按它的规矩写代码）；**开发环境黑盒 BB-06**（只影响本机 hdc/构建链路，不影响装机用户，单列 §3）。

每条固定 8 字段 + 代码触点：① 黑盒名 ② 为什么是黑盒 ③ 可观测边界行为（带数字） ④ 对 App 的硬约束 ⑤ 取证方法（可复跑命令 + 日志通道） ⑥ 证据文档位置 ⑦ 最近核验日期与方式 ⑧ 失效信号（≥3 条可被 T5 机器检查）。

**日志通道先对齐**：日志有两条路——`hilog`（DOMAIN 数值）+ `FileLogger`（`filesDir/app_YYYYMMDD.log`，含 `[ST]/[EV]` 结构化行）。**`A0990X` 是文档助记标签，不是 hilog 输出的字面串**；实际过滤用 DOMAIN 数值（`hilog -x | grep 9902`）。对照表 + 3 处不一致见附录 A。

## 1. 速查索引

| ID | 黑盒 | 类别 | 主代码触点 | 头号证据 | 失效信号 |
|----|------|------|-----------|---------|---------|
| BB-01 | 系统 TTS 引擎（Core Speech Kit，`playType:1`） | 运行时 | `TTSManager.ets`、`TTSChunker.ets` | `analysis/06`、`design/11/26`、`_briefs/14` | 6 条 |
| BB-02 | WebView / Chromium 书源执行内核 | 运行时 | `BookSourceEngine.ets`、`WebviewLifecycleFlow.ets`、`MainPage.ets` | `design/12`、`_briefs/25` | 5 条 |
| BB-03 | AVSession / 音频焦点 / 长时任务 | 运行时 | `AVSessionManager.ets`、`AudioInterruptHandler.ets`、`AVSessionBg.ets` | `analysis/09`、`design/15`、`_briefs/17,24` | 6 条 |
| BB-04 | Legado 书源脚本运行时（JSON / .js 兼容层） | 运行时 | `bridge.html`、`BookSourceEngine.ets`、`SourceParser.ets` | `analysis/27`、`design/12` | 5 条 |
| BB-05 | 系统文件编码（GBK / BOM / 多字节跨块） | 运行时 | `TxtStreamFlow.ets`、`TxtParser.ets`、`BookshelfActions.ets` | `design/16`、`_briefs/22`、`tests/node/txtstream.test.mjs` | 5 条 |
| BB-07 | HarmonyOS 后台管理 / 内存回收 | 运行时 | `MyAbilityStage.ets`、`MemWatermark.ets`、`EntryAbility.ets` | `_briefs/21,22`、`reports/v2.3.12` | 5 条 |
| BB-06 | 本机 loopback 被 VPN 驱动阻断 | **开发环境** | 无项目源码触点；`install.ps1`、`scripts/emulator-verify.py` | `analysis/08` | 4 条 |

---

## 2. 运行时黑盒

### BB-01 · 系统 TTS 引擎（Core Speech Kit，`playType:1`）

**① 黑盒名**：HarmonyOS 系统 TTS 引擎（`@kit.CoreSpeechKit` 的 `textToSpeech`），以 `playType:1`（系统播放）模式使用。

**② 为什么是黑盒**：我们调用 `createEngine({language:'zh-CN', person:0, online:1, extraParams:{style,locate}})`（`TTSManager.ets:159-166`）→ `setListener(...)` 四回调（`:403/409/423/438`）→ `speak(text, buildSpeakParams(...))`（`TTSChunker.ets:48`，`'playType':1` 写死在 `:58`）。边界：合成与播放都在**系统 TTS 服务进程**内完成，`playType:1` 下 App 侧**没有真实音频流**（不回调 `onData`）——**不能 seek、不能读 PCM、看不到引擎内部状态**；`online:1` 还意味着合成走云端，网络侧不可观测。

**③ 可观测边界行为**

| 观测项 | 数值 | 证据强度 |
|---|---|---|
| `onStart` 到达耗时（正常） | < 200ms（4s 哑死守护 = 30 倍余量） | 【文档二手】`_briefs/14`「日志全量佐证」 |
| `onComplete` 语义 | `type=0` 合成完成（忽略）／`type=1` 朗读完成（推进） | 【代码实测】`TTSManager.ets:409-410` + SDK d.ts |
| 段间间隙 | ~80ms（`onComplete(type=1)` → 下一 `onStart`） | 【文档二手】`design/11` §3.1 |
| `onComplete(type=1)` 偶发早触发 | 13ms（应为数秒） | 【文档二手】`design/11` §4-3 |
| 锁屏冻结时 `onStop` 到达 | `onComplete` 之后 < 5ms | 【文档二手】`design/11` §4.1 |
| 停稳余波窗口（假回调落点） | 11~50ms | 【代码实测】`TTSManager.ets:28`（RCA 结论） |
| 引擎哑死（回调链冻结） | 死寂 **14 秒**，重发 `speak` 连 `onStart` 都没有 | 【文档二手】`_briefs/14`（22:19:15.775→22:19:26） |
| 单 chunk 上限 | 8000 字 | 【代码实测】`TTSManager.ets:15` |
| 合成采样率 | 代码按 16kHz 推导（`PCM_BYTES_PER_MS=32`），真实值只看 `onStart sr=` | 半核实 |

**④ 对 App 的硬约束**：1) 禁止估算时长推进（v1 已证伪），只认 `type=1`；2) `stop()` 后不可立即 `speak()`，必须走 STOPPING 停稳窗口（`STOP_SETTLE_MS=300`，`TTSManager.ets:17`），否则余波打到新请求 → 读两遍/跳段；3) `playType:1` 不支持断点续读，锁屏/后台恢复只能从 chunk 开头重播；4) 引擎会哑死 → `doSpeak` 后 4s 无 `onStart` 必须销毁重建（`:18/:633`），且每段最多重建 1 次（`:376/639`）；5) 更狠的形态是"onStart 之后也不推进"→ 必须有推进看门狗（`:683`，巡检 5s、预算=字数×300ms÷语速×2、下限 60s）。不满足 → 静默漏段、跳章、锁屏重读、或"系统在播/用户无声"的假活态。

**⑤ 取证方法**
```bash
grep -n "'playType'\|PCM_BYTES_PER_MS" entry/src/main/ets/common/TTSChunker.ets
grep -n "MAX_CHUNK_LENGTH\|START_WATCHDOG_MS\|STOP_SETTLE_MS\|PROGRESS_CHECK_MS\|online: 1" entry/src/main/ets/common/TTSManager.ets
grep -n "armStartWatchdog()\|armProgressWatchdog()\|this.checkProgress()" entry/src/main/ets/common/TTSManager.ets
hdc shell "hilog -x 2>/dev/null | grep -E '9902' | grep -E 'onComplete|onStart|onStop|recreateEngine|watchdog' | tail -50"
```
日志通道：DOMAIN `0x9902`（`TTSManager.ets:14`）；结构化行 `[ST] HH:MM:SS.mmm | FROM→TO | src=SYSTEM cause=... | ctx`、`[EV] ... | 事件名 | ctx`（`FileLogger.ets:12-22`；DUCK/UNDUCK 在 `AudioInterruptHandler.ets:101/115`）。设备原始日志**不入库**，事故后须现场 hdc 抓。

**⑥ 证据文档位置**：`docs/analysis/06-TTS锁屏问题架构分析.md`｜`docs/design/11-语音听书引擎.md`｜`docs/design/22-TTS播放状态机设计.md`｜`docs/design/23-TTS调用路径清单.md`｜`docs/design/26-TTS引擎哑死自动重建设计.md`｜`_briefs/14_tts_rebuild.md`｜`_briefs/17_bgrebuild.md`｜`docs/reports/13-v2.3.12-四类问题审计与加固报告.md`｜`_briefs/22_deep_audit_audio_continuity_bg_mem.md`｜`tests/node/ttsmanager.test.mjs` → `tests/node/blocks/ttsmanager.ets`

**⑦ 最近核验日期**：2026-11-03｜方式：只读代码复核（常量/回调/两级看门狗接线全部命中）+ 文档交叉；**未真机复测引擎时序**（设备依赖，属测试执行范围）。

**⑧ 失效信号**（任一成立 → 本条过期，T5 机器检查）
- `S1` `grep -q "'playType': 1" entry/src/main/ets/common/TTSChunker.ets` → 改 0（自持 AudioRenderer）则「App 内无音频流」整体推翻
- `S2` `grep -q "START_WATCHDOG_MS = 4000" …/TTSManager.ets` → 哑死守护阈值/机制变动，须重新取证
- `S3` `grep -q "STOP_SETTLE_MS = 300" …/TTSManager.ets` → 停稳协议改动，约束 2 失效
- `S4` `grep -q "response.type === 0" …/TTSManager.ets` → `type` 语义实现变动，观测表第 2/4 行失效
- `S5` `test -f docs/analysis/06-TTS锁屏问题架构分析.md` → 改名/删除则锁屏时序与 DUCK 历史失去唯一出处
- `S6` `grep -q "this.checkProgress()" …/TTSManager.ets` → 推进看门狗被移除，退回 22 号审计 C2 的假活风险

**代码触点**：`TTSManager.ets:153`（`setListener`，唯一回调入口）、`:159-166`（`createSystemEngine`：`online:1`）、`:177`（`recreateEngine`）、`:403/409/423/438`（四回调）、`:562`（`forceRefresh`）、`:622/633`（哑死守护）、`:683/724`（推进看门狗 / `recreateForStall`）、`TTSChunker.ets:48/58`（`buildSpeakParams` / `playType:1`）、`TTSChunker.ets:3`（16kHz 假设）

### BB-02 · WebView / Chromium 书源执行内核

> **2026-11-05 更新**：规则引擎已迁到 ArkTS（`ArkBookSourceEngine` + `RuleEngineCore`），
> `MainPage` 不再挂载 WebView，render 进程随之消失。本节保留为**历史黑盒记录**与回退参考，
> 现行架构见 `docs/design/34-规则引擎ArkTS化-L4.md`。

**① 黑盒名**：ArkWeb（`Web` 组件 / `WebviewController`，底层 Chromium）——1px×1px 隐藏组件 + `bridge://` URL 拦截桥，运行用户书源脚本。

**② 为什么是黑盒**：我们调用 `Web({src:$rawfile('bridge.html'), controller})`（`MainPage.ets:96-97`）、`controller.runJavaScript(js)`（`BookSourceEngine.ets:242`）、`onUrlLoadIntercept`（`MainPage.ets:104`）。边界：Chromium 跑在**独立 render 进程**，内存/启动耗时/崩溃都不由 App 决定；ArkTS 无 `eval`、无 DOMParser、`javaScriptProxy` 在目标 API 不可用 → 只能走 URL 拦截桥（`design/12` §1.2）。用户书源脚本长什么样，引擎就得执行什么样。

**③ 可观测边界行为**

| 观测项 | 数值 | 证据强度 |
|---|---|---|
| WebView 相关内存 | 约 60MB（v2.3.14/nova 15：主进程 Pss 115MB + render 48MB） | 【文档二手】`_briefs/25` §1 |
| 同上（另一口径） | render 56MB + arkweb 13MB ≈ 70~100MB | 【文档二手】`_briefs/24` §2（两口径差 ~40%，见 S5） |
| 空闲释放阈值 | **60s**（`WEBVIEW_IDLE_RELEASE_MS = 60 * 1000`） | 【代码实测】`WebviewLifecycleFlow.ets:20` |
| 在飞请求保护 | `inflight > 0` 一律不释放 | 【代码实测】`WebviewLifecycleFlow.ets:24-31` |
| 懒挂载首次可用延迟 | 0.4~1.2s | 【文档二手】`_briefs/25` §5 |
| 单次脚本执行上限 | 30s（`EXEC_TIMEOUT_MS`） | 【代码实测】`bridge.html:83` |
| 熔断 | 懒挂载后首个请求失败 → 本会话永不释放（回常驻） | 【代码实测】`BookSourceEngine.ets:115` |
| 首启形态 | `@State webviewMounted = true`，冷启动即挂 | 【代码实测】`MainPage.ets:30` |

**④ 对 App 的硬约束**：1) 空闲阈值必须大于单章朗读时长、且大于预取批次间隔（5 章/批），否则听书每章重建一次浏览器；2) 在飞请求 >0 严禁释放，否则请求永久挂起、搜索/换章直接挂；3) bridge 重载后 `@put/@get` 变量表重置，跨请求存变量的源会失效；4) 懒挂载后桥可能起不来 → 必须熔断回常驻（宁可多占 ~60MB，不能让搜索挂掉）。不满足 → 跳章卡顿、搜索全挂、反复重建反而更耗内存。

**⑤ 取证方法**
```bash
grep -n "ENABLE_WEBVIEW_IDLE_RELEASE\|WEBVIEW_IDLE_RELEASE_MS\|inflight > 0" entry/src/main/ets/common/WebviewLifecycleFlow.ets
grep -n "ensureMounted\|beginRequest\|endRequest\|disableReleaseForever\|scheduleIdleRelease" entry/src/main/ets/common/BookSourceEngine.ets
grep -n "webviewMounted\|setMountHooks\|onUrlLoadIntercept" entry/src/main/ets/pages/MainPage.ets
hdc shell "hidumper --mem \$(pidof com.opensource.audiobook) | head -20; ps -ef | grep -c ':render'"
```
日志通道：DOMAIN `0x9901`（`BookSourceEngine.ets:15`）；关键行 `webview mount requested (lazy)`、`webview idle ... → release`、`idle-release CIRCUIT BREAKER`（`_briefs/25` §4 验收清单）。

**⑥ 证据文档位置**：`docs/design/12-书源引擎.md`（称 `bridge.html` 455 行 / 引擎 345 行，**实测 563 / 346**，见 §4-E6）｜`_briefs/25_webview_lazy.md`｜`_briefs/24_storage_hygiene.md`｜`docs/reports/13-v2.3.12-四类问题审计与加固报告.md`｜`tests/node/webviewflow.test.mjs` → `tests/node/blocks/webviewflow.ets`

**⑦ 最近核验日期**：2026-11-03｜方式：只读代码复核（决策函数/阈值/熔断/条件渲染全部命中）+ 文档交叉；**未做真机 hidumper 复测**（`_briefs/25` §4 六项真机验收仍标"待装验证"）。

**⑧ 失效信号**（T5 机器检查）
- `S1` `grep -q "WEBVIEW_IDLE_RELEASE_MS: number = 60 \* 1000" …/WebviewLifecycleFlow.ets` → 阈值变，数字与"大于单章时长"论证需重算
- `S2` `grep -q "inflight > 0" …/WebviewLifecycleFlow.ets` → 在飞保护被删，约束 2 失效（高危）
- `S3` `grep -q "this.webviewMounted" entry/src/main/ets/pages/MainPage.ets` → 回到常驻渲染，"按需挂载"整条过期
- `S4` `grep -q "idle-release CIRCUIT BREAKER" …/BookSourceEngine.ets` → 熔断被删，约束 4 失效
- `S5` `test -f _briefs/24_storage_hygiene.md && test -f _briefs/25_webview_lazy.md` → 两份内存口径来源缺失，数字无出处，须重新 hidumper

**代码触点**：`WebviewLifecycleFlow.ets:12/20`（总开关 / 60s 阈值）、`:24/32/43`（`shouldReleaseWebview` / `shouldRequestWebview` / `decideWebviewAction`）、`BookSourceEngine.ets:26-28`（`inflight`/`idleTimerId`/`lastActivityTs`）、`:98/115/130/136/143`（`ensureMounted`/熔断/请求计数/空闲调度）、`:279-288`（`execute` 分流）、`MainPage.ets:30/47/96/104`（挂载态/钩子/条件渲染/URL 拦截）、`bridge.html:83`（`EXEC_TIMEOUT_MS`）

### BB-03 · AVSession / 音频焦点 / 长时任务

**① 黑盒名**：HarmonyOS 音频焦点仲裁 + AVSession 媒体会话 + `backgroundTaskManager` 长时任务（AUDIO_PLAYBACK）。

**② 为什么是黑盒**：我们调用 `createAVSession/setAVMetadata/setAVPlaybackState/activate`（`AVSessionManager.ets`）、`startBackgroundRunning(AUDIO_PLAYBACK, wantAgent)`（`AVSessionBg.ets:15-25`）、`createAudioRenderer` + `audioInterrupt`（`AVSessionManager.ets:167`、`AudioInterruptHandler.ets:36`）、`continuousTaskSuspend` 监听（`AVSessionBg.ets:62`）。边界：焦点由系统仲裁——**谁被 duck、duck 多少次、何时给 RESUME 都不由 App 决定**；长时任务是系统"配额"资源，系统判"无有效播放"就挂起 → 取消 → 杀进程（`AVSessionBg.ets:58` 注释记录该链路）。

**③ 可观测边界行为**

| 观测项 | 数值 | 证据强度 |
|---|---|---|
| DUCK/UNDUCK 频率 | **6 秒内 DUCK×57 / UNDUCK×28**，最短间隔 10ms，均值 81ms | 【文档二手】`analysis/06` §7.2、`analysis/09` §二（原始 `app_20261018.log` 未入库） |
| DUCK 风暴（另一实测） | 单次 32 次 | 【代码实测】注释 `AVSessionManager.ets:171` |
| 心跳周期 | 15s（`HEARTBEAT_INTERVAL_MS`） | 【代码实测】`AVSessionManager.ets:33` |
| 内存水位采样周期 | 15s（`MEM_MONITOR_INTERVAL_MS`） | 【代码实测】`:35` |
| 保活音频率 | **40Hz**（`KEEPALIVE_TONE_HZ=40`，半周期 = round(44100/40/2) = 551 样本） | 【代码实测】`MaintenanceFlow.ets:63/70` + `AVSessionManager.ets:183` |
| 保活音幅度/音量 | ±1/32767 ≈ **-90.3 dBFS**（不可闻）+ `setVolume(0.001)` + `silent-mix` | 【代码实测】`:172-174/186` |
| 暂停后释放配额 | **10 分钟**（`BG_RELEASE_IDLE_MS = 10*60*1000`） | 【代码实测】`AVSessionManager.ets:38`、`MaintenanceFlow.ets:77` |
| 历史缺陷（已修） | 旧实现 `i % 400` 在 44.1kHz 下实为 **110.25Hz**（注释却写 40Hz） | 【文档二手】`reports/v2.3.12` §5-3；现已被 `keepaliveHalfPeriod` 替换 |

**④ 对 App 的硬约束**：1) **DUCK/UNDUCK 处理器必须幂等且无副作用**，UNDUCK 只准记日志、严禁 `tts.resume()`（v2.2.7 挂 resume 导致 6 秒 57 次打断，commit `3190dd0` 回滚）；2) 保活必须是系统能看到的"有效播放"：AVSession 活跃 + 长时任务 + 15s 心跳 + 0.001 音量真实播放**四件套**，缺一即挂起→取消；3) 保活流必须写非零样本且频率与采样率自洽（写死周期会与实际采样率脱钩）；4) `startBackground` 失败必须回滚显示态；5) 暂停可不停任务（防抖动），但超 10 分钟必须释放配额。不满足 → 锁屏后被挂起/杀掉、音量锯齿、段间杂音、通知卡卡死。

**⑤ 取证方法**
```bash
grep -n "HEARTBEAT_INTERVAL_MS\|BG_RELEASE_IDLE_MS\|KEEPALIVE\|setVolume(0.001)\|on('writeData'" entry/src/main/ets/common/AVSessionManager.ets
grep -n "KEEPALIVE_TONE_HZ\|keepaliveHalfPeriod\|BG_RELEASE_IDLE_MS" entry/src/main/ets/common/MaintenanceFlow.ets
grep -n "INTERRUPT_HINT_DUCK\|INTERRUPT_HINT_UNDUCK\|count-only\|interrupt_UnDuck" entry/src/main/ets/common/AudioInterruptHandler.ets
grep -n "startBackgroundRunning\|continuousTaskSuspend\|registerSuspendListener" entry/src/main/ets/common/AVSessionBg.ets
hdc shell "hilog -x 2>/dev/null | grep -E 'interruptHint_DUCK|interruptHint_UNDUCK' | tail -100"
```
日志通道：DOMAIN `0x9902`（`AVSessionManager.ets:17`、`AudioInterruptHandler.ets:15`、`AVSessionBg.ets:8`）；事件行 `[ST] ... | PLAYING→DUCKED | src=SYSTEM cause=interrupt_Duck`（`AudioInterruptHandler.ets:104/118`）、`[ST] ANY→SUSPENDED`（`AVSessionBg.ets:69`）。

**⑥ 证据文档位置**：`docs/analysis/09-harmonyos音频知识归档.md`｜`docs/design/15-媒体会话与后台播放.md`｜`docs/analysis/06-TTS锁屏问题架构分析.md` §7｜`_briefs/17_bgrebuild.md`｜`_briefs/24_storage_hygiene.md`｜`_briefs/22_deep_audit_audio_continuity_bg_mem.md` §2｜`docs/reports/13-v2.3.12-四类问题审计与加固报告.md`

**⑦ 最近核验日期**：2026-11-03｜方式：只读代码复核（阈值、40Hz 反推实现、DUCK 分支行为、10 分钟释放全部命中）；DUCK 频率为**二手**数字，本次未真机采集。

**⑧ 失效信号**（T5 机器检查）
- `S1` `grep -q "HEARTBEAT_INTERVAL_MS: number = 15000" …/AVSessionManager.ets` → 心跳周期变，四件套描述过期
- `S2` `grep -q "KEEPALIVE_TONE_HZ: number = 40" …/MaintenanceFlow.ets` → 保活音频率变，40Hz/-90dBFS 结论过期
- `S3` `grep -q "keepaliveHalfPeriod(44100" …/AVSessionManager.ets` → 回到写死周期，110.25Hz 缺陷可能复发（约束 3）
- `S4` `grep -q "count-only" …/AudioInterruptHandler.ets` → UNDUCK 又挂动作，v2.2.7 缺陷复发（约束 1）
- `S5` `grep -q "BG_RELEASE_IDLE_MS: number = 10 \* 60 \* 1000" …/AVSessionManager.ets` → 配额释放窗口变，约束 5 过期
- `S6` `test -f docs/analysis/09-harmonyos音频知识归档.md` → 焦点策略（PAUSE/RESUME/DUCK/STOP 语义）唯一出处缺失

**代码触点**：`AVSessionManager.ets:33/35/38`（心跳/采样/配额）、`:167-191`（保活 renderer：44.1kHz、silent-mix、0.001、±1 波形、`writeData`）、`:301/324/437`（配额释放调度/心跳定时器/`checkSessionAlive`）、`:394-420`（`recoverFromSuspend`）、`MaintenanceFlow.ets:63/70/77`（频率/半周期/阈值）、`AudioInterruptHandler.ets:60/72/86/95/110`（PAUSE/RESUME/STOP/DUCK/UNDUCK 五分支）、`AVSessionBg.ets:15/45/62`（任务起/停/挂起监听）

### BB-04 · Legado 书源脚本运行时（JSON / .js 兼容层）

**① 黑盒名**：用户自带 Legado 书源规则引擎（`bridge.html` 内 `_legadoEngine`）+ Tauri 风格 JS 源执行器，及其依赖的外部站点。

**② 为什么是黑盒**：我们调用 `execute(sourceCode, fnName, args)`，按 `code.trimStart().startsWith('{')` 分流（`BookSourceEngine.ets:284-287`）→ `window._executeLegadoSource(...)`（`bridge.html:550`）或 `window._executeSource(...)`（`:99`）。边界：**规则语义、异常形态、HTML 结构、分页规则全在用户/站点侧**；我们能控的只有"跑在 Chromium 沙箱 + 超时 + 分页上限 + 结果容错"，控不了源写得对不对。

**③ 可观测边界行为**

| 观测项 | 数值 | 证据强度 |
|---|---|---|
| 单次执行超时 | 30s（`EXEC_TIMEOUT_MS`） | 【代码实测】`bridge.html:83` |
| 目录分页上限 | 50 页（`MAX_TOC_PAGES`） | 【代码实测】`bridge.html:455` |
| 正文分页上限 | 50 页（`MAX_CONTENT_PAGES`） | 【代码实测】`bridge.html:509` |
| 搜索并发 / 节流 / 结果上限 | 20 源 / 500ms / 100 条 | 【代码实测】`BookshelfActions.ets:15-17` |
| 书源规模基线 | legado 合集 9.96MB / **1339 源** | 【文档二手】`analysis/27` 抬头 |
| 源格式判别 | 首字符 `{` = Legado JSON，否则 = Tauri JS | 【代码实测】`BookSourceEngine.ets:284` |

**④ 对 App 的硬约束**：1) 源返回可能是非数组/嵌套对象/字符串 JSON → 必须走 `extractArray` 容错（`SourceFormatCompat.ets:9`），不得假设形状；2) 目录名与 URL 可能被一个字段塞多行（合并章）→ 必须走 `splitMergedChapters`（`:34`）；3) 必须设双层上限（30s 执行 + 50 页分页），否则写错的源就死循环拖死 WebView；4) 导入时必须拒绝"有 URL 无书名"的坏源（`SourceParser.ets:11`）；5) 单源失败不能拖垮整次搜索（并发池 + 独立失败 + 去重截断 100 条）。不满足 → 搜索空结果/整页卡死、目录缺章、正文串章。

**⑤ 取证方法**
```bash
grep -n "isLegado\|_executeLegadoSource\|_executeSource" entry/src/main/ets/common/BookSourceEngine.ets
grep -n "export function extractArray\|export function splitMergedChapters" entry/src/main/ets/common/SourceFormatCompat.ets
grep -n "EXEC_TIMEOUT_MS\|MAX_TOC_PAGES\|MAX_CONTENT_PAGES" entry/src/main/resources/rawfile/bridge.html
grep -n "SEARCH_CONCURRENCY\|SEARCH_REFRESH_MS\|SEARCH_RESULT_MAX" entry/src/main/ets/pages/BookshelfActions.ets
hdc shell "hilog -x 2>/dev/null | grep -E '9901' | grep -E 'execute:|timeout|bridge://error' | tail -50"
```

**⑥ 证据文档位置**：`docs/analysis/27-书源系统摸底报告.md`（其文件清单里 `common/SourceQuality.ets`、`common/SourceRateLimiter.ets`、`scripts/BuildBookSource.ts` **实测不存在**，见 §4-E5）｜`docs/design/12-书源引擎.md`｜`docs/design/09-书源管理.md`｜`_briefs/7_switchsource.md`｜`_briefs/6_searchflow.md`｜`tests/node/protocol.test.mjs`、`tests/node/validation.test.mjs`

**⑦ 最近核验日期**：2026-11-03｜方式：只读代码复核（分流、容错函数、五处上限全部命中）+ 文档交叉；未做真机书源回归（依赖外部站点）。

**⑧ 失效信号**（T5 机器检查）
- `S1` `grep -q "startsWith('{')" …/BookSourceEngine.ets` → 分流规则变，兼容层描述过期
- `S2` `grep -q "MAX_TOC_PAGES = 50" entry/src/main/resources/rawfile/bridge.html` → 分页上限变，防死循环论证需重算
- `S3` `grep -q "EXEC_TIMEOUT_MS = 30000" …/bridge.html` → 执行超时变，约束 3 过期
- `S4` `grep -q "SEARCH_CONCURRENCY = 20" …/BookshelfActions.ets` → 并发变，超时预算与压测结论失效
- `S5` `test -f entry/src/main/resources/rawfile/bridge.html` → 执行内核位置变，本条全部数字无出处

**代码触点**：`BookSourceEngine.ets:279-288`（`execute` 与双格式分流）、`SourceParser.ets:11`（`parseSourceCode` 双格式导入）、`SourceFormatCompat.ets:9/34`（`extractArray` / `splitMergedChapters`）、`BookshelfActions.ets:15-17`（并发 20 / 节流 500ms / 上限 100）、`bridge.html:83/99/455/509/550`（超时/JS 执行器/目录上限/正文上限/Legado 执行器）

### BB-05 · 系统文件编码（GBK / BOM / 多字节跨块）

**① 黑盒名**：HarmonyOS `util.TextDecoder` + `fileIo` 流的字节解码行为，以及用户 TXT 的实际编码分布（UTF-8 / UTF-8+BOM / GBK）。

**② 为什么是黑盒**：我们调用 `fileIo.createStreamSync(uri,'r')` + `util.TextDecoder.create(enc).decodeWithStream(bytes,{stream:true})`（`BookshelfActions.ets:35-72`）。边界：**用户给什么编码事先不知道**；`TextDecoder` 对不完整多字节序列的处理、GBK 与 UTF-8 的判定边界（大量字节在两者下都"能解"但结果不同）都是系统/数据侧语义，App 只能靠探测阈值猜。

**③ 可观测边界行为**

| 观测项 | 数值 | 证据强度 |
|---|---|---|
| 导入大小上限 / 单块读取 | **50MB** / **64KB** | 【代码实测】`BookshelfActions.ets:19-20` |
| 编码探测窗口 | 首 **4KB** | 【代码实测】`:21` |
| GBK 判定阈值 | 探测前 1000 字符中 U+FFFD **> 10** 即判 GBK | 【代码实测】`TxtStreamFlow.ets:61-71` |
| 让出事件循环 | 每 **16 块（1MB）** `setTimeout(0)` | 【代码实测】`BookshelfActions.ets:22/68-70` |
| BOM 处理 | `EF BB BF` → 直接按 utf-8 | 【代码实测】`:44-45` |
| 跨块多字节 | UTF-8 中文 3B / GBK 2B / emoji 4B 都可能跨块 → 必须 `stream:true`，末尾 `stream:false` 冲刷 | 【代码实测】`TxtStreamFlow.ets:24-31/45-52` |
| 旧实现峰值 | 整文件读入 → 峰值 90~120MB（50MB 书） | 【文档二手】`_briefs/22` D1 |

**④ 对 App 的硬约束**：1) 必须分块流式解码，不得整文件 `ArrayBuffer` + 一次性解码 + `split('\n')`（旧实现 3~4 倍峰值）；2) 每块 `stream:true`、末尾 `stream:false` 冲刷，否则尾部半个汉字丢失/变替换字符；3) 探测只看首 4KB——"前 4KB 全 ASCII、后文 GBK"的样本会误判，**已知局限**，改探测策略必须同步锁 UT；4) 行游标用字符偏移（`lineEndAt/previousLineStart/lineStartBack`），不得整份 `split('\n')`；5) 每 1MB 必须让出 UI 线程。不满足 → GBK 书乱码、章节目录错乱、超大 TXT 导入 OOM/被杀。

**⑤ 取证方法**
```bash
grep -n "LOCAL_TXT_MAX_BYTES\|LOCAL_TXT_READ_CHUNK\|LOCAL_TXT_PROBE_BYTES\|LOCAL_TXT_YIELD_CHUNKS" entry/src/main/ets/pages/BookshelfActions.ets
grep -n "looksLikeGbk\|0xFFFD\|new ChunkedTextDecoder" entry/src/main/ets/pages/BookshelfActions.ets entry/src/main/ets/common/TxtStreamFlow.ets
npm run test:node 2>&1 | tail -2      # 本次实测 Total: 601 PASS: 601 FAIL: 0
node tests/node/run.mjs 2>&1 | grep -iE "txt|gbk|编码" | head -20
```
**实测**：`npm run test:node` 全量 **601 PASS / 0 FAIL**（2026-11-03 本次实跑），`tests/node/txtstream.test.mjs`（21KB）覆盖跨块/GBK/尾部目录的主要断言。

**⑥ 证据文档位置**：`docs/design/16-本地书籍与TXT解析.md`（其 §1"仅支持 UTF-8、不处理编码转换"是 **v2.3.11 前**状态，见 §4-E8）｜`_briefs/22_deep_audit_audio_continuity_bg_mem.md` §D1｜`docs/reports/13-v2.3.12-四类问题审计与加固报告.md` §3-C2｜`tests/node/txtstream.test.mjs`｜`tests/node/blocks/cachetrim.ets`

**⑦ 最近核验日期**：2026-11-03｜方式：只读代码复核（五个常量与探测阈值全部命中）+ **实跑 601 项 node UT 全绿**；未做真机 GBK 大文件导入（设备依赖）。

**⑧ 失效信号**（T5 机器检查）
- `S1` `grep -q "looksLikeGbk" …/TxtStreamFlow.ets` → 探测函数被删/改名，阈值与局限描述过期
- `S2` `grep -q "LOCAL_TXT_READ_CHUNK = 64 \* 1024" …/BookshelfActions.ets` → 分块变，峰值内存与跨块论证需重算
- `S3` `grep -q "LOCAL_TXT_MAX_BYTES = 50 \* 1024 \* 1024" …/BookshelfActions.ets` → 上限变，约束与测试边界过期
- `S4` `test -f tests/node/txtstream.test.mjs` → 行为锁定测试消失，本条无机器防线
- `S5` `grep -q "new ChunkedTextDecoder" …/BookshelfActions.ets` → 回到整文件解码，约束 1 被破坏（内存回归）

**代码触点**：`BookshelfActions.ets:19-22`（四常量）、`:35-72`（BOM→探测→流式解码→让出）、`TxtStreamFlow.ets:27-52`（`ChunkedTextDecoder` push/finish）、`:61-71`（`looksLikeGbk`）、`:78-112`（行游标四函数）、`TxtParser.ets:8/42/74/183`（章节正则/`isHeading`/尾部目录/`parseChapters`）

### BB-07 · HarmonyOS 后台管理 / 内存回收

**① 黑盒名**：HarmonyOS 进程生命周期管理——后台冻结/挂起、内存分级回调 `onMemoryLevel`、低内存回收与 SIGKILL 判定。

**② 为什么是黑盒**：我们只能**被动接收**系统回调：`AbilityStage.onMemoryLevel(level)`（`MyAbilityStage.ets:26`，`module.json5` 的 `srcEntry` 指向它）、`errorManager.on('error'|'unhandledRejection'|'loopObserver'|'freeze')`（`EntryAbility.ets:35/46/55/65`）、`backgroundTaskManager.on('continuousTaskSuspend')`（`AVSessionBg.ets:62`）、`hidebug.getAppNativeMemInfo/getAppMemoryLimit/getCpuUsage`（`AVSessionManager.ets:355-390`）。边界：**杀不杀、何时杀、阈值多少完全由系统决定**；SIGKILL 不走 `onDestroy`，App 侧拿不到任何临终回调——只能靠"分级预警 + 心跳留证"倒推死因。

**③ 可观测边界行为**

| 观测项 | 数值 | 证据强度 |
|---|---|---|
| SIGKILL 空窗（实证事故） | 13:37:23 正常读 chunk6/7 → 13:37:31 `onCreate` 冷启动，**8 秒空窗、无 onDestroy** | 【文档二手】`_briefs/21` 抬头（2026-11-01 事故） |
| 内存水位心跳 | 15s 一跳，输出 `[memDetail]`(7 字段)/`[memVM]`/`[memLimit]`/`[cpu]` | 【代码实测】`AVSessionManager.ets:35`、`MemWatermark.ets:46-56` |
| 低内存被杀预警阈值 | `rss ≥ 配额 80%` → CRITICAL（恰好 80% 也算超） | 【代码实测】`MemWatermark.ets:64-72` |
| 分级回调处置 | CRITICAL / BACKGROUND_CRITICAL → `logCritical` + `flushNow()` + 清可重建缓存 | 【代码实测】`MyAbilityStage.ets:26-50` |
| 缓存自约束 | 章节缓存上限 **40**、目录索引缓存上限 **5** | 【代码实测】`CacheTrimFlow.ets:13/16` |
| 主线程卡死探测 | `loopObserver` 阈值 **3000ms** | 【代码实测】`EntryAbility.ets:55` |
| 常驻内存基线 | 冷启动空闲 Pss **242 → 110 → 61MB**（三档优化后） | 【文档二手】`_briefs/24` §2 |
| 系统链路 | "无有效播放 → 挂起 → 取消 → 杀进程"，靠 `continuousTaskSuspend` 抢回 | 【代码实测】`AVSessionBg.ets:58-62` |

**④ 对 App 的硬约束**：1) 必须假设**随时被 SIGKILL**：任何"必须落盘"的证词都要 `flushNow()` 同步写，不能等 50ms 合并落盘；2) 内存告警不能只写日志——CRITICAL 时必须清"可重建"缓存（章节/目录/正文），但**绝不动播放链路**；3) 心跳必须反映真实状态（没在听就发 PAUSE），假 PLAY 会让系统误判并让日志失去证词价值；4) 所有 `hidebug` 调用必须 try/catch，失败只记一行、不中断心跳；5) 长时任务被挂起必须立即恢复播放态触发系统复检。不满足 → 无声被杀且零证词、内存持续贴配额、假活态导致"系统在播/用户无声"。

**⑤ 取证方法**
```bash
grep -n "onMemoryLevel\|trimLowRiskCaches\|MEMORY_LEVEL_CRITICAL\|flushNow" entry/src/main/ets/abilitystage/MyAbilityStage.ets
grep -n "isRssOverThreshold\|buildMemLimitReport\|formatMemDetailLine" entry/src/main/ets/common/MemWatermark.ets
grep -n "errorManager.on\|onBackground\|onForeground\|onDestroy" entry/src/main/ets/entryability/EntryAbility.ets
grep -n "CHAPTER_CACHE_MAX\|INDEX_CACHE_MAX" entry/src/main/ets/common/CacheTrimFlow.ets
hdc shell "hilog -x 2>/dev/null | grep -E 'memLevel|memLimit|memDetail|crash|freeze' | tail -40"
```
日志通道：DOMAIN `0x9900`（EntryAbility/MyAbilityStage）+ `0x9902`（心跳/水位）；事后验尸用 `hdc shell ls /data/log/faultlog`（应用侧读不到，属系统侧，`_briefs/21` §D 有 SOP）。

**⑥ 证据文档位置**：`_briefs/21_crashforensics.md`（事故 + 三件套方案）｜`_briefs/22_deep_audit_audio_continuity_bg_mem.md` §4-D 类与 §D6｜`docs/reports/13-v2.3.12-四类问题审计与加固报告.md` §3-C1｜`docs/analysis/06-TTS锁屏问题架构分析.md`｜`_briefs/24_storage_hygiene.md`（常驻内存三档数据）｜`tests/node/crashforensics.test.mjs` → `tests/node/blocks/crashforensics.ets`

**⑦ 最近核验日期**：2026-11-03｜方式：只读代码复核（回调注册、阈值、降级动作、缓存上限全部命中）+ 文档交叉；SIGKILL 空窗与内存基线为**二手**（原始日志与 hidumper 输出未入库）。

**⑧ 失效信号**（T5 机器检查）
- `S1` `test -f entry/src/main/ets/abilitystage/MyAbilityStage.ets` → AbilityStage 被删，内存分级链路失效
- `S2` `grep -q "MEMORY_LEVEL_CRITICAL" …/MyAbilityStage.ets` → 分级处置被删，约束 2 失效
- `S3` `grep -q "isRssOverThreshold" …/MemWatermark.ets` → 80% 预警被删，观测表第 3 行过期
- `S4` `grep -q "errorManager.on('freeze'" …/EntryAbility.ets` → 冻结留证缺失，约束 1 失效
- `S5` `grep -q "CHAPTER_CACHE_MAX: number = 40" …/CacheTrimFlow.ets` → 缓存自约束变，观测表第 5 行过期

**代码触点**：`MyAbilityStage.ets:26/39/42/47/67`（`onMemoryLevel`/CRITICAL 日志/落盘/降级/`trimLowRiskCaches`）、`MemWatermark.ets:46/51/56/64/76`（四条格式化函数与 80% 判定）、`EntryAbility.ets:35/46/55/65/74`（四路 errorManager + `onDestroy`）、`AVSessionManager.ets:333-390`（水位心跳与 hidebug 调用）、`CacheTrimFlow.ets:13/16/25`（上限与裁剪计划）、`AVSessionBg.ets:62`（挂起监听）

---

## 3. 开发环境黑盒（不影响装机用户）

### BB-06 · 本机 loopback 被 VPN 驱动阻断

**① 黑盒名**：Windows 本机 `127.0.0.1` loopback 在 Array Networks SSL VPN（`VPNService` 网络过滤驱动）运行时的连通性。

**② 为什么是黑盒**：我们**间接**依赖它——`hdc`（设备连接器）、`install.ps1:28` / `run-all-tests.ps1:7` 的 `127.0.0.1:5555` 模拟器端点、`scripts/emulator-verify.py:52/56/65` 的端口探测，以及任何走 `socket.socketpair()` 的工具（Python/asyncio 的 Windows fallback 硬编码 127.0.0.1）。边界：驱动层过滤在**操作系统网络栈之下**，脚本无法自愈；且故障表现为"卡死"而非"报错"，最难定位。

**③ 可观测边界行为**

| 观测项 | 数值 | 证据强度 |
|---|---|---|
| 阻断时 ICMP | `ping 127.0.0.1` **100% 丢包** | 【文档二手】`analysis/08` 快速判断段 |
| 阻断时表现 | hdc 返回空列表；`asyncio` 创建事件循环挂死（Ctrl+C 无效） | 【文档二手】`analysis/08` 案例 1/2（2026-08-13 / 08-27） |
| **2026-11-03 本次复测** | `VPNService` **STOPPED**；TCP `connect(('127.0.0.1', port))` **成功**；`socket.socketpair()` **成功**；但 `ping 127.0.0.1` 与 `ping ::1` **仍 100% 丢包** | 【本次实测】见 ⑤ |
| 结论 | **历史故障当前未复现（TCP 可用）**；`ping` 已不能作为判据（ICMP 与本机 TCP 不同源） | 【本次实测】 |

**④ 对 App 的硬约束（对开发流程）**：1) **禁止用 `ping 127.0.0.1` 判定 loopback 死活**——本次实测"ping 100% 丢包 + TCP 可用"同时成立，按旧判据会误杀正常环境、白停 VPNService；2) 正确探针：TCP `connect` 到 127.0.0.1（或 `socket.socketpair()`），失败才判阻断；3) 真阻断时顺序：停 `VPNService`（提权）→ TCP 探针复验 → 重启 hdc → 无线调试 `hdc tconn <ip>:<port>` 绕过 USB watcher；4) **禁止 `hdc kill`**（用 `Stop-Service VPNService` 替代）；5) 不满足 → 误停服务、把好环境当故障排查、hdc 空返回被误判"设备没连"。

**⑤ 取证方法（本次全部实跑）**
```bash
sc query VPNService | grep STATE                          # 本次：STOPPED
ping -n 2 127.0.0.1 | grep -c "100%"                      # 本次：1（丢包，但不代表 TCP 不通）
python -c "import socket;s=socket.socket();s.bind(('127.0.0.1',0));s.listen(1);p=s.getsockname()[1];c=socket.socket();c.connect(('127.0.0.1',p));print('TCP OK',p)"
python -c "import socket;socket.socketpair();print('socketpair OK')"   # 本次：OK
```
判据：**TCP 探针成功 = loopback 可用（当前结论）；TCP 探针失败 + VPNService 运行 = 历史缺陷复现**。

**⑥ 证据文档位置**：`docs/analysis/08-loopback被VPN驱动阻断.md`（**注意**：该文末尾"附录：API Key 归档"含明文密钥，属安全债，已单独报 Lead，不属本图谱范围）｜外部知识：Hermes 工作站 `AGENTS.md`「IPv4 loopback 被阻断 → asyncio 挂死」段（仓库外）

**⑦ 最近核验日期**：2026-11-03｜方式：**本机实跑三探针**（`sc query` / `ping` / TCP connect / `socketpair`）+ 文档交叉；历史故障时段（2026-08-13、08-27）无法回溯复现。

**⑧ 失效信号**（T5 机器检查）
- `S1` `test -f docs/analysis/08-loopback被VPN驱动阻断.md` → 证据文档改名/删除，历史根因失去唯一出处
- `S2` `grep -q "127.0.0.1:5555" install.ps1` → 模拟器端点变，"影响面"清单需更新
- `S3` `grep -q "127.0.0.1" scripts/emulator-verify.py` → 探测脚本改走别处，影响面过期
- `S4` `ping -n 2 127.0.0.1 | grep -q "100%"` **且** TCP 探针失败 → 故障复现（两者同时成立才触发；单独 ping 丢包不算）

**代码触点**：`install.ps1:28`（`$EMULATOR = "127.0.0.1:5555"`）、`run-all-tests.ps1:7`（`-DeviceId` 默认值）、`scripts/emulator-verify.py:52/56/65`（端口探测 + `hdc tconn`）；**项目 ArkTS 源码无触点**（本条纯开发环境，不进包体）。

---

## 4. 实现落点勘误（图谱内引用自查）

凡"某功能在 X 文件"的陈述一律按代码实测校验。以下 8 处已核实为**文档与代码不一致**（本图谱一律取右列的代码实测值）：

| # | 文档原陈述 | 代码实测（2026-11-03） | 复跑命令 |
|---|---|---|---|
| E1 | `FontSizePanel.ets` 为字号面板实现落点（`design/27`） | **该文件不存在**（零命中）；字号 UI 内联于 `pages/components/ReaderControls.ets:32-56`（A−/Slider/A+，步进函数 `ReaderPageHelper.ets:114` `stepFontSize`） | `grep -rn FontSizePanel --include=*.ets . \| wc -l` → 0 |
| E2 | `run-tests.ps1` 为测试入口（**文档原陈述：62 处 md 命中**，2026-11-03 基线，历史事实） | 根目录只有 `build.ps1 / install.ps1 / release.ps1 / run-all-tests.ps1`；**复跑现值 28**（T2 已把 14 份文档替换为 `run-all-tests.ps1`，剩余命中＝历史报告 12 + 编排区 10 + 本地 test-reports 4 + 反例登记 2） | `ls *.ps1`；`grep -rn "run-tests.ps1" --include=*.md . \| wc -l` → 28 |
| E3 | `TTSPlaybackFlow.ets` 存在（`docs/reports/08-架构师审核报告-上架合规.md`） | 不存在（74 个 .ets 中无此文件） | `ls entry/src/main/ets/**/TTSPlaybackFlow.ets` → No such file |
| E4 | `common/Logger.ets` 存在（`usecases/M09`） | 不存在；统一日志入口是 `common/FileLogger.ets` | `ls entry/src/main/ets/common/Logger.ets` → No such file |
| E5 | `common/SourceQuality.ets`、`common/SourceRateLimiter.ets`、`scripts/BuildBookSource.ts` 存在（`analysis/27`） | 均不存在（`SourceRateLimiter` 已于 2026-10-27 删除，`analysis/27` 自标） | `ls entry/src/main/ets/common/SourceQuality.ets` → No such file |
| E6 | `bridge.html` 455 行、`BookSourceEngine.ets` 345 行（`design/12` §1.1） | **563 行 / 346 行** | `wc -l …/rawfile/bridge.html …/BookSourceEngine.ets` |
| E7 | 日志标签 `A09903` = BookSourceEngine / HttpHelper（`AGENTS.md`） | `BookSourceEngine` 实际 `DOMAIN=0x9901`（A09901 口径），只有 `HttpHelper=0x9903`；`0x9900`（EntryAbility/MyAbilityStage）未登记 | `grep -rn "const DOMAIN" entry/src/main/ets/ \| sort`（附录 A） |
| E8 | `design/16`"仅支持 UTF-8" / `design/11`"741 项测试" / `analysis/06`"pendingComplete 200ms→50ms" | 三者**均已被后续版本推翻**：编码探测+分块在 v2.3.12（BB-05）；测试权威口径 node UT **601**（本次实跑）+ 设备 925；锁屏保护已改为三态机 `STOPPING` + `STOP_SETTLE_MS=300`，代码**已无** 200/50ms 常量 | `grep -n "STOP_SETTLE_MS" …/TTSManager.ets`；`npm run test:node \| tail -1` |

> 处置：本图谱内以实测值为准并登记；**原文档由 T2/T4 的 owner 修**（本任务白名单不含这些文件）。

## 5. 交叉索引与巡检接入

- **索引需求**：`docs/README.md`、`docs/analysis/README.md`、`docs/design/README.md` 需增补的索引行，以及 `_briefs/` 反向登记（哪份简报是哪个黑盒的原始证据）**不在本任务改动范围**，已写成需求清单交 Lead：`.expert-plans/T3-索引需求.md`。
- **T5 巡检接入**：把 §2/§3 每条 ⑧ 的断言原样搬进 `scripts/lint-check.py`（或独立 `scripts/doc-blackbox-check.py`），任一条失败即报警——**报警语义是"结论可能过期、需人工复核"，不是"文档写错了"**。可复跑基线：`.expert-plans/T3-证据核验.sh`（本次全绿）。
- **与 `knowledge-map.json` 对接（T4）**：每条的「代码触点」可直接作为「文档↔代码」边的输入；建议 BB-01…07 作为 `blackboxIds` 字段值挂到用例/设计节点上。

## 附录 A · 日志通道实测对照（A0990X ↔ DOMAIN）

代码真相（`grep -rn "const DOMAIN" entry/src/main/ets/`）：

| DOMAIN | 文档标签 | 实测归属模块 |
|---|---|---|
| `0x9900` | （`AGENTS.md` 未登记；`design/18` 示例写 A09900） | `entryability/EntryAbility.ets`、`abilitystage/MyAbilityStage.ets` |
| `0x9901` | A09901 | 书源链主体（`BookSourceEngine`/`BookSourceManager`/`ChapterListLoader`/`ContentCache`/`Storage`/`SourceParser`/`SourceFormatCompat`/`LogExporter`/`SelfTestHelper`）+ `pages/*.ets` 内联 `0x9901` |
| `0x9902` | A09902 | `TTSManager`、`AVSessionManager`、`AudioInterruptHandler`、`AVSessionBg` |
| `0x9903` | A09903 | `HttpHelper` |
| `0x9904` | A09904 | `BookshelfManager` |
| `0x9905` | A09905 | `FileLogger`、`LocalBookManager` |

**关键提醒**：`A09901` 这类串**不在 hilog 输出里**，它是文档助记标签；实际过滤必须用 DOMAIN 数值（`hilog -x | grep 9902`）。`FileLogger` 的 `[ST]/[EV]` 行以 `EVT` 为 tag、DOMAIN `0x9905` 双写 hilog。

## 附录 B · 核验命令速查

```bash
cd /e/workspace/read-listen

# 条目级：全部 ⑧ 断言 + 证据路径存在性（一条命令覆盖 7 条黑盒）
bash .expert-plans/T3-证据核验.sh

# 真相锚点
find entry/src/main/ets -name "*.ets" | wc -l                    # 74
npm run test:node | tail -1                                       # Total: 601 PASS: 601
grep -E "versionName|versionCode" AppScope/app.json5              # 2.3.15 / 1002125
git rev-parse --short HEAD                                        # 5fcca35

# 设备侧统一入口（先确认 hdc 可用；loopback 判定见 BB-06）
hdc shell "hilog -x 2>/dev/null | grep -E '9902|EVT' | tail -100"
```
