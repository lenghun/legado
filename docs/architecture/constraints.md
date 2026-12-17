# 架构约束与实现细则（constraints）

> **读者**：改代码前必读。**不写**：行数上限（`line-counts.md`）、模块职责（代码图谱（GitNexus））、
> 启动顺序（`overview.md`）、依赖不变量（`dependencies.md` §3）。
> **最后核验**：2026-11-06

---

## 一、分层与依赖方向

```
UI(pages/) → 业务(common/*Manager) → 纯函数(*Flow/*Parser/*Sort) → 基础设施(Storage/HttpHelper/FileLogger)
```

- 禁止反向依赖：Manager 不 import page；Storage 不 import Manager；纯函数不 import Manager
- UI 不得直连引擎实现（`BookSourceEngine`/`HttpHelper`/`ContentCache`/`SourceParser`）→ INV-01，depcruise 机器拦
- 规则引擎调用只经 `BookSourceEngine`（门面）→ `ArkBookSourceEngine`

---

## 二、ArkTS 严格模式约束

| 约束 | 说明 | 正确写法 |
|------|------|----------|
| 禁止 `any` | 用具体 interface 或 `Record<string, Object>` | `Record<string, Object>` |
| 禁止 `unknown` | 同上 | 同上 |
| 禁止 `delete` | 用 filter/reassign | `arr = arr.filter(x => x !== val)` |
| 禁止 `Set` | 用数组 + includes/push（项目约定，优先可序列化数组） | `arr.includes(x)` |
| `Map` 允许 | ArkTS 支持 Map，已用于 BookSourceEngine/LocalBookManager/BookshelfView | `Map<K, V>` |
| 对象字面量必须有 interface | `{ name: 'x' }` 需 `interface { name: string }` | 先定义 interface |
| 禁止解构声明 | `const { a, b } = obj` | `const r = obj; const a = r.a` |
| 禁止 `as any`/`@ts-ignore` | 永远不允许 | 用正确类型 |
| 空 catch 禁止 | `catch {}` | `catch (e) { hilog.error(...) }` |
| 数组字面量需类型推断 | `[{}]` 需 `[{} as Record<string, Object>]` | 用 `as Type[]` 或显式 interface |
| 禁止 interface 类型对象字面量 | `const cb: IFoo = { fn: () => {} }` 报 `arkts-no-untyped-obj-literals` | 回调直接作为函数参数传递，或返回值用 interface 标注 |

---

## 三、单例与初始化顺序

- 10 个 `getInstance()` 单例清单与单例原因 → 代码图谱（GitNexus） §2
- 「5 步同步 + 3 步异步」启动时序与每步理由 → `docs/architecture/overview.md` §4

**唯一必须记住的一条**：`Storage.init()` 必须最先完成，其他 Manager 全部依赖它。

---

## 四、颜色约束

```
背景        #000000  (纯黑 OLED)
卡片/列表项  #121212
按钮        #1E1E1E
底栏        #0A0A0A
边框/分隔线  #1A1A1A
文字主色    #e0e0e0
文字次色    #888888
文字弱色    #666666
强调蓝      #64b5f6
删除红      #ef5350
```

**禁止引入新颜色。** 如需新色值，先在此登记。

---

## 五、组件数据加载约束

| 约束 | 说明 |
|------|------|
| 子组件在自身 `aboutToAppear` 中加载数据 | 不能依赖父组件 `@Prop @Watch` 作为首次加载时机 |
| `@Prop @Watch refreshTrigger` 仅用于后续刷新 | 如书源检测完成、Tab 切换后 |
| 父组件 `aboutToAppear` 中的 `await` 不阻塞子组件首屏 | 子组件在 await 期间就创建了 |

**违反症状**：App 启动后书架/书源/设置页空白，等数秒后数据才出现。

---

## 七、TTS 回调约束（2026-11-27：当前仅 `playType:0` + PCM 自渲染，无系统播放回退）

> 当前架构：`buildSpeakParams` 固定 `playType:0`（只合成返回 PCM），`onData` 交给 `PcmAudioRenderer` 播放。
> `onComplete(type=0)` 只表示「文本已全部合成给完」；`onComplete(type=1)` 只表示系统侧播报结束，**永不据此推进**。
> 一段是否播完由 `PcmPlaybackBuffer.checkFinished()` 判定：合成完成 + PCM 队列耗尽。
> 历史系统播放路径（`playType:1`）已删除，不再保留为回退。

### 回调模型

| 回调 | 触发时机 | 次数 | 处理 |
|------|----------|------|------|
| `onStart` | 该段开始朗读 | 1 次/chunk | 更新高亮（`lastStartTime` + `notifyState`），**唯一允许更新高亮的时机** |
| `onComplete`（type=1） | 该段朗读完成 | 1 次 | 状态机 `dispatchCallback` → 推进下一段（`TTSStateMachineFlow`） |
| `onStop` | `engine.stop()` 之后 | 1 次 | 停稳信号：清余波 + 执行 `pendingAction` |
| `onError` | 合成/播放出错 | ≤1 次 | 跳过当前段落；重试上限 `MAX_ERROR_RETRY = 2`（`TTSManager.onError()`） |

### 关键规则（改 TTS 必读）

1. **三态状态机**：`IDLE` / `SPEAKING` / `STOPPING`；所有「停 +（可选）读」统一入口 `TTSManager.requestStopThen(action, name)`。
2. **停稳协议**：`engine.stop()` 后进入 `STOPPING`，余波回调一律忽略；`onStop` 到达或 `STOP_SETTLE_MS = 300` 超时 → 停稳 → 执行 `pendingAction`（`TTSManager.requestStopThen()` → `settleFromStopping()`）。
3. **`pause()` 用 `engine.stop()` 而非 `engine.pause()`**——清缓冲、立即静音，且统走停稳协议（`TTSManager.pause()` → `requestStopThen(null, 'pause')`）。
4. **`queueMode: 0`（FLUSH）**——每次 speak 替换当前；`queueMode:1` 预热排队已验证不可用（`onComplete` 41ms 即回调、实际未播放）。
5. **哑死看门狗**：`doSpeak` 后 `START_WATCHDOG_MS = 4000` 无 `onStart` → `recreateEngine()` 重建并重读当前段；每段只重建 1 次，仍哑则放弃自动恢复（`TTSWatchdog.startWatchdog()`、`TTSManager.recreateEngine()`）。
6. **推进看门狗**：每 `PROGRESS_CHECK_MS = 5000` 巡检，预算下限 `PROGRESS_MIN_BUDGET_MS = 60000`，防长段被误判（`TTSWatchdog.checkProgress()`、`TTSProgressFlow.PROGRESS_MIN_BUDGET_MS`）。
7. **分块**：`MAX_CHUNK_LENGTH = 8000` 字符（`TTSManager.MAX_CHUNK_LENGTH`）；`splitText`（手动页）仍逐段切；整章朗读（`speak`，≥300 字）把连续短段合并到 `MIN_CHUNK_CHARS = 60`，高亮按 chunk 起始段落跳（`chunkParaMap` 记录段落区间）。
8. **退后台默认不重建**：系统 TTS 继续播，只置 `bgSuspended`（ADR-004）；仅 `BG_PROACTIVE_REBUILD=true` 时才走「销毁重建 + 重读当前段」。回前台只在「该播没播」时补一次续读（`TTSManager.onAppBackground()`、`TTSManager.onAppForeground()`）。

### 高亮同步

- 高亮**只在 `onStart` 回调中更新**（音频实际开始时）。
- **不能在 `doSpeak()` 中调 `notifyState()`**。
- 决策已抽纯函数：`ReadingFlow.shouldAdvanceOnComplete()`、`ReadingFlow.getNextReadingTarget()`。

---

## 八、AVSession 约束

### 通知栏控制映射

| 通知栏按钮 | AVSession 事件 | App 行为 |
|-----------|----------------|----------|
| ▶️ 播放 | `play` | `tts.resume()` + `setPlaying(true)` |
| ⏸️ 暂停 | `pause` | `tts.pause()` + `setPlaying(false)` |
| ⏭️ 下一首 | `playNext` | 下一**章节**（不是下一段落） |
| ⏮️ 上一首 | `playPrevious` | 上一**章节** |
| ⏹️ 停止 | `stop` | 切换暂停/继续 + `setPlaying(同步)` |

### 关键规则

1. `setAVPlaybackState` 必须含 `position{elapsedTime,updateTime}` + `speed` + `bufferedTime` + `loopMode`。
2. `setAVMetadata` 必须含 `duration`（TTS 用 -1 = 未知时长）。
3. metadata + playbackState 必须在 `activate()` **之前**设置。
4. 暂停时**不调** `stopBackground()`——通知栏要常驻。
5. 章节切换后必须 `updateAVSession()` 更新通知栏章节名。
6. `stop` 回调必须同步 `setPlaying()` 状态。
7. **保活组合**：AVSession + 长时任务 + 15s 心跳 + `focusRenderer` 以 `setVolume(0.001)` 静音混流（`AVSessionManager.holdFocus()`）。2026-11-30 起写零样本、移除 40Hz 方波；「写零会被判无有效播放」属旧推测，锁屏长播复测未做。
8. 决策已抽纯函数：`AVSessionFlow.shouldStopBackground()/shouldRollbackToPause()/stopButtonAction()/shouldUpdateMetadata()`。

---

## 九、数据持久化约束

| 数据 | 存储方式 | Key/路径 |
|------|----------|----------|
| 书源 | 文件（`Storage.putFile`） | `sources.json` |
| 书架 | 文件 | `bookshelf.json` |
| 缓存章节 | 文件 | `cache_chapters.json` |
| 缓存目录 | 文件 | `cache_tocs.json` |
| TTS 速度 | preferences | `tts_speed` |
| 本地书 | 文件（fileIo） | `${filesDir}/local_${bookKey}/index.json + chapter_{idx}.txt` |

**preferences 限制**：单条 value 不宜超 100KB，大对象用 `putFile/getFile`。
**`openSync` 后必须 `try/finally closeSync`**（防 fd 泄漏）。

---

## 十、搜索约束

- 搜索用 40 并发 worker 池（不是全量 `Promise.all`），源码见 `common/search/SearchService.ets` 的 `SEARCH_CONCURRENCY`。
- 每 5 秒批量刷新一次结果（`SEARCH_REFRESH_MS`），避免逐条 setState 卡 UI。
- 每批完成后 `this.searchResults = [...]` **重新赋值**触发 ArkUI 重渲染。
- 单源 HTTP connect/read 超时各 15s（`HttpHelper.ets`）。
- 点击搜索后应收键盘（`@State` 在 async 闭包中不触发重渲染，故用批量重新赋值而非流式追加）。

---

## 十一、书源导入约束

- 合集 URL 返回 `{"sources":[{name,url,downloadUrl}]}` 格式；每个 item 的 `downloadUrl` 指向真正的 JS 书源代码。
- `importFromUrl` 检测 `downloadUrl` → `fetchUrl` 下载 → `parseSourceCode` 解析。
- `parseSourceCode` 支持 3 种格式：`bookSourceName`/`bookSourceUrl`（Legado）、`name`/`url`（合集元数据）、`@name`/`@url`（Tauri JS）。
- `checkSource` guard：JSON 元数据（无 `@name`/`function`）不得当代码执行。
- 导入进度通过 `onImportProgress` 回调通知 UI。

---

## 十二、纯函数提取规则（细则表已迁出）

**规则**：private 逻辑要测 → 提取为纯函数 → 测试调纯函数 → Manager 调纯函数（ADR-2）。
已提取的 23 个纯函数（`paginate`/`shouldAdvanceOnComplete`/`splitTextIntoChunks`/`classifyBridgeUrl`…）及其来源与落点：
→ 代码图谱（GitNexus） §3（按职责分组的完整清单）。

---

## 十三、StyleSpec 常量

- 唯一色彩/尺寸常量入口：`common/ui/StyleSpec.ets`（63 个在用常量）
- 禁止在组件里写字面颜色/尺寸；需要新值时先加进 StyleSpec 再引用
- 死常量判定：除 StyleSpec 自身外全工程零引用 → 删除

### 六点五、TTS 恢复路径与常量

| 触发 | 处理 | 代码 |
|---|---|---|
| 退后台（默认） | **不重建**，系统 TTS 继续播；只置 `bgSuspended`（ADR-004） | `onAppBackground` |
| 回前台 | 仅当“该播没播”时补一次续读；SPEAKING 不打扰 | `onAppForeground` |
| 引擎哑死（doSpeak 后 4s 无 onStart） | 重建引擎 → 重读当前段，每段最多 1 次 | `startWatchdog` |
| 进度停滞（5s 巡检无推进） | 分级：先重读，再重建，最后放弃并上报 | `TTSWatchdog.checkProgress` |
| 网络类错误（切网/断网/超时，含 -2） | 保持朗读中，退避 2→3→5→8→13→21→30s 重发**同一段**，每次重发主备交替；3 分钟才放弃并告知用户。等网期间起播看门狗只顺延、不判哑死（此时没有在途请求，但那不是「没出声」） | `TtsNetworkWait` / `startExtensionMs` |

| 常量 | 值 | 含义 |
|---|---|---|
| `MAX_CHUNK_LENGTH` | 8000 | 单 chunk 字符上限 |
| `STOP_SETTLE_MS` | 300 | 停稳窗口 |
| `REBUILD_SETTLE_MS` | 200 | 重建后等待余波 |
| `START_WATCHDOG_MS` | 4000 | 哑死判定 |
| `PROGRESS_CHECK_MS` | 5000 | 推进巡检周期 |
| `PROGRESS_MIN_BUDGET_MS` | 60000 | 推进预算下限 |
| `MAX_ERROR_RETRY` | 2 | 单段合成失败重试上限（网络类错误不消耗该预算，走 `TtsNetworkWait`） |
| `NET_WAIT_MAX_MS` | 180000 | 等网恢复总预算（3 分钟），超时才暂停并告知用户 |
| `NET_WAIT_RECHECK_MS` | 15000 | 等网期间起播看门狗的复查间隔（只顺延，不消耗重建预算） |
| `ENDPOINT_FAILOVER_THRESHOLD` | 3 | 主/备地址切换阈值：同一端点连续失败 3 次换另一个，成功一次清零 |

监听器实现已外提到 `TTSListenerFactory.ets`（reqId 闸门 + 回调分派），`TTSManager` 只保留状态机/重建编排，看门狗外提到 `TTSWatchdog`。

在线语音通道另有六条硬约束（都是真机日志定位出来的，改调度前先看）：

1. **掐断即作废**：`cancelInflight` 除了 `destroy` 连接，还要把对应 `FetchTask` 标 `dead` 并从 `inflight` 摘掉。
   等网编排是「先掐断、同一次调用里紧接着重发同一段」，不作废就会被 inflight 去重借到刚掐死的请求，
   必然以 2300007 再失败一轮（用户点「继续」始终没声音）。
2. **当前段优先占槽**：总并发 2、预取只占 1 时当前段才拿得到槽；两个槽都被预取/上一代请求占住时，
   `pumpQueue` 必须踢掉一条（先预取、再上一代），不能让它排队等 30 秒读超时。
3. **非朗读态的错误一律丢弃**：用户已暂停/清场后迟到的错误不能记进 `MAX_ERROR_RETRY`，
   否则下一段的预算被无谓消耗，真出错时反而先放弃。
4. **暂停只丢「还没发出的预取」**：在途的当前段请求与已合成字节必须留下（续读要复用），
   排队中的预取属于上一段，续读后会抢唯一的预取槽。
5. **端点失败才换地址**：`EndpointFailover` 只数「通路类错误 + 5xx」，客户端主动掐断（`cancelled`）
   与 4xx（路径/参数/鉴权错）不计——掐断是我们自己丢的连接，4xx 换个地址也是同样的错。
   切换是双向的（备用连续失败 3 次回头探主地址），并在用户改地址时 `reset()`，
   否则旧地址的失败会被算到新地址头上。
6. **噪声段落不进朗读队列**：纯符号与单个拉丁字母/数字在 `SpeechUnits.isSpeakableUnit` 剔除，
   朗读/预取/预热同源生效——这类行发出去只会换回一段没内容的声音，还白占一次合成请求。
   注意别在这里顺手删单字：单个汉字是正文（诗歌、强调），只跳「0 个字形」与「1 个拉丁字形」两种。
   整页都不可读时 `speakChapterPage` 返回 false，上层必须跳页；不跳就是静默停住（在线通道连请求都不发）。
