# 架构总览（overview）

> 一页看懂：这是什么 App、跑在哪几个进程里、代码分几层、启动什么顺序、关键数据流在哪、规模与测试事实是多少。
> **本文件是版本/规模/测试数三个事实的唯一写入口**（`docs/README.md` §3）。细则不在这里：数据流→`docs/design/02`，状态机→`docs/design/03`，算法→`docs/design/04`，约束→。
>
> 图示：[系统架构图](architecture.html)（archify 生成，可交互）；矢量版：[深色](architecture-dark.svg) / [浅色](architecture-light.svg)。

---

## 1. 系统身份

| 项 | 值 | 依据 |
|----|----|------|
| App 名 / Bundle | 澄阅 / `net.coldsoul.legado` | `AppScope/app.json5`（bundleName） |
| 平台 | HarmonyOS NEXT，API 24 | `entry/src/main/module.json5`（deviceTypes + compileSdkVersion） |
| 语言 | ArkTS 严格模式（禁 any/unknown/delete/Set） | `docs/architecture/constraints.md` §二 |
| 版本号 | **2.3.25 / versionCode 1002134** | `grep -E "versionName\|versionCode" AppScope/app.json5` |
| 当前 HEAD | 现取 | `git rev-parse --short HEAD` |
| 工程根 | 仓库根 = DevEco 工程根（`build-profile.json5`、`hvigorfile.ts`、`AppScope/`、`entry/`） | `ls` 根目录 |

> 版本历史见 `git log --oneline`；根 `README.md` 只留当前版本，本文件不复制历史，只写当前值（由 app.json5 派生，改版本时两处同时改或只信 app.json5）。

---

## 1.1 构建模块（当前：entry + 5 个 HAR）

| 模块 | 职责 | 依赖 |
|---|---|---|
| `entry` | 页面、UI 中间层、应用编排与组装 | 其余 HAR |
| `modules/shared-infra` | 日志、存储、计时器、内存指标与瘦身端口 | 无 |
| `modules/playback-core` | 分块、状态机、PCM 队列、睡眠定时与后台释放决策 | 无 |
| `modules/source-core` | 书源规则/校验/选择器/换源与书架源裁剪纯逻辑/TXT | 无 |
| `modules/playback-adapter` | TTS、PCM 自渲染、AVSession、音频中断 | shared-infra + playback-core |
| `modules/reader-core` | 分页、阅读流程、排版与字号纯逻辑 | 无 |

依赖方向：`entry` 组装所有 HAR；仅 `playback-adapter` 依赖 `shared-infra + playback-core`，三个 core 包均无 HAR 依赖。各 HAR 只通过根 `Index.ets` 暴露接口（依赖图实测：(133 modules, 199 dependencies cruised)）；
构建前必须 `ohpm install --all` 安装本地 `file:../modules/*` 链接（`build.ps1` 与 `ci.sh` 已内置）。

---

## 2. 进程与信任边界（架构第一课：先判断故障落在哪个进程）

App 的 7 类关键行为里有 4 类发生在**本进程之外**；跨进程行为不可 mock，只能靠日志与实测取证（黑盒图谱见 `blackbox-capabilities.md`，T3 交付）。

| # | 边界 | 本进程能做什么 / 不能做什么 | 依据 |
|---|------|----------------------------|------|
| B1 | **App 主进程**（ArkTS/ArkUI） | 全部业务逻辑、UI、文件与 preferences IO；UIAbility `EntryAbility` + UI 页面 `pages/MainPage` | `entry/src/main/ets/entryability/EntryAbility.ets:11`、`:90` |
| B2 | **系统 TTS 服务进程**（Core Speech Kit，`playType:0` 只合成） | 发 speak 请求 + 收回调；`onData` 返回 PCM 给 `PcmAudioRenderer` 自渲染，播放进度由 App 侧队列掌握；不再有系统播放回退路径 | `entry/src/main/ets/common/TTSChunker.ets`（`playType:0`）、`TTSListenerFactory.ets`（`onComplete` 分派）、`PcmAudioRenderer.ets` |
| B3 | **ArkWeb 渲染进程**（书源 JS 执行内核） | 通过 1×1 隐藏 `Web` + `bridge://` URL 拦截通信；渲染进程被回收/冻结时搜索与抓正文全挂 | `entry/src/main/ets/pages/MainPage.ets:97`、`:104`（`onUrlLoadIntercept`） |
| B4 | **系统媒体会话服务**（AVSession） | 声明会话、发布 metadata/playbackState、收 5 类控制回调；锁屏/通知栏展示不由 App 控制 | `entry/src/main/ets/common/AVSessionManager.ets:53` |
| B5 | **后台任务管理**（continuous task） | 申请 `audioPlayback` 长时任务；是否被系统挂起由系统判定 | `entry/src/main/module.json5:35`、`common/AVSessionBg.ets:25` |
| B6 | **音频焦点仲裁** | 只能被动接收 `audioInterrupt`；DUCK/UNDUCK 频率不受我们控制（实测 6 秒 57 次 → handler 必须幂等） | `common/AudioInterruptHandler.ets`、`docs/architecture/blackbox-capabilities.md` |
| B7 | **用户书源脚本运行时**（Legado JSON/.js 兼容层） | 用户自带规则，语义与异常形态不受控，解析必须容错 | `common/source/BookSourceEngine.ets`、`docs/adr/ADR-001-rule-engine-arkts.md` |

**保活事实（易被误读，单列）**：后台播放依赖 AVSession + 长时任务 + 15s 心跳 + focusRenderer 0.001 静音混流；2026-11-30 起保活流写零样本、40Hz 方波已移除。行为细节、取证命令与「零样本是否被判无有效播放」的未验项统一见 [`blackbox-capabilities.md`](blackbox-capabilities.md) BB-03；约束值见 [`constraints.md`](constraints.md) §AVSession。

---

## 3. 四层分层

```
UI 层        entry/src/main/ets/pages/*.ets + pages/components/*.ets          薄组件：只调 Manager，不碰 IO
   ↓ 调用
业务层       entry/src/main/ets/common/*Manager.ets 等 10 个单例               持有状态、跨页面共享、IO 唯一入口
   ↓ 依赖
纯函数层     common/*Flow.ets / *Parser.ets / *Sort.ets / *Helper.ets            
   ↓ 依赖
基础设施层   common/Storage.ets、common/source/BookSourceEngine.ets、common/source/ArkBookSourceEngine.ets、common/RuleEngineCore.ets
```

**四条反向依赖禁则**（违反即分层失效）：

| 禁则 | 守护 |
|------|------|
| Manager 不得 import page | `dependencies.md` §3（depcruiser 无对应规则→code review） |
| 纯函数不得 import Manager | `dependencies.md` §3（同上） |
| Storage 不得 import Manager | 同上 |
| `pages/` 不得直接 import 引擎实现（BookSourceEngine/HttpHelper/ContentCache/SourceParser） | **机器守护**：depcruiser `pages-not-import-engines`（INV-01） |

依据：分层形态与禁则条文来自原 `docs/architecture/overview.md` §二 / `docs/architecture/constraints.md` §一（原文保留在 `git show 5fcca35:docs/design/01-架构设计.md`）；`pages/` 共 56 处 import 指向 `common/`（`grep -rn "from '\.\./common/\|from '\./common/" entry/src/main/ets/pages --include=*.ets \| wc -l`）。文件级归属见 代码图谱（GitNexus），行数见 `line-counts.md`。

---

## 4. 启动时序（`MainPage.aboutToAppear`）

**同步阶段（顺序不可变：后一步依赖前一步的产物，前一步 await 完成后才进下一步）**
依据：`entry/src/main/ets/pages/MainPage.ets:45-62`

| # | 步骤 | 为什么必须这个位置 |
|---|------|--------------------|
| 1 | `FileLogger.init(filesDir)` | 后续所有步骤要写日志（`:52`） |
| 2 | `Storage.init(ctx)` | 其他 Manager 全部经它读写（`:53`） |
| 3 | `LocalBookManager.init(ctx)` | 需要 `filesDir`（`:59`） |
| 4 | `BookSourceManager.load()` | 从文件恢复书源（`:60`） |
| 5 | `BookshelfManager.load()` → `ContentCache.load()` | 恢复书架与缓存（`:61-62`） |

> 另有一处 fire-and-forget：`Storage.purgeLegacyKeys()`（`:56`，清历史死键），不参与上述阻塞顺序。

**异步阶段（fire-and-forget：不 await，UI 子组件在此期间已创建并在各自 `aboutToAppear` 自加载）**
依据：`:64-70`

| # | 步骤 | 说明 |
|---|------|------|
| 6 | `window.getLastWindow()` | 取状态栏高度 |
| 7 | `AVSessionManager.init(ctx)` | 建会话 + 注册回调 |
| 8 | `TTSManager.init()` | 引擎初始化（秒级，错过则首句无声） |

**关键约束**：子组件首屏数据不能依赖父组件 `@Prop @Watch`（`refreshTrigger` 只用于后续刷新）；见 `docs/architecture/constraints.md` §五。

---

## 5. 关键数据流索引（不复制图，只给入口）

| 流 | 一句话 | 详图位置 |
|----|--------|----------|
| F1 搜索 | 多书源并行 + 批处理 + 去抖 + 结果去重 | `docs/design/02-数据流.md:136` |
| F2 导入书源 | URL/TXT/二维码 → 解析 → 持久化 → 书架注册 | `docs/design/02-数据流.md:157` |
| F3 阅读加载 | 开书 → 目录 → 正文 → 分页 | `docs/design/02-数据流.md:61` |
| F4 TTS 播放 | 逐段 chunk → speak → `onStart` 高亮 / `onComplete` 推进 | `docs/design/02-数据流.md:168` |
| F5 换源 | 按章节名严格匹配，保持阅读位置 | `docs/design/02-数据流.md:185` |
| F6 后台播放 | AVSession + 长时任务 + 焦点保活 | `docs/design/02-数据流.md:202` |
| F7 页码保存恢复 | 章节索引 + 段落索引双重保存 | `docs/design/02-数据流.md:220` |

---

## 6. 规模与测试事实（唯一写入口）

| 指标 | 值 | 取法（可复跑） |
|------|----|----------------|
| 源码文件 | **138** 个 `.ets` | `find entry/src/main/ets modules -name "*.ets" -not -name "BuildProfile.ets" \| wc -l` |
| 源码行数 | **21621** 行 | `find entry/src/main/ets modules -name "*.ets" -not -name "BuildProfile.ets" -exec cat {} + \| wc -l` |
| 最大文件 | `common/source/ArkBookSourceEngine.ets` **592** 行（编排层 600 上限内） | 见 `line-counts.md` §4 |
| node UT | **1111 PASS / 0 FAIL**（唯一权威） | `npm run test:node \| tail -1` |
| 设备 UT | **857** 个 `it()` / **67** 个 `describe()`（单列，永不与 node UT 混称） | `grep -c "^\s*it(" entry/src/ohosTest/ets/test/Ability.test.ets` |
| 用例 | **176** 项 / 11 模块（M01 22 · M02 30 · M03 32 · M04 10 · M05 13 · M06 10 · M07 10 · M08 10 · M09 22 · M10 5 · M11 12） | `for f in docs/usecases/M*.md; do grep -oE '^## [A-Z][0-9]{2}' $f; done \| wc -l` |
| 文档 | `find docs -name "*.md" \| wc -l`（随收敛变动，不写死） | 同上命令 |

> **数值口径**：行数一律 `wc -l`（只数换行符），与校验器 `scripts/doc-consistency-check.py` 的 `wc_lines()` 同源；避免「末行无换行」导致系统性差 1（台账 §10.4）。

---

## 7. 已核实的口径纠正（旧文档与代码冲突时以本节为准）

| 事实 | 旧文档说法 | 代码实测 | 依据 |
|------|-----------|----------|------|
| TTS 播放模式 | `playType:0` + AudioRenderer 自播（design/01 ADR-3、analysis/02 §七） | **当前仅 `playType:0` + PCM 自渲染**：`onComplete(type=0)` 只表示合成给完，`type=1` 永不推进；播放完成由 PCM 队列判定。系统播放回退已删除 | `common/TTSChunker.ets`（`playType:0`）、`common/TTSListenerFactory.ets`、`common/PcmAudioRenderer.ets`、`common/TtsPcmPlaybackFlow.ets` |
| TTS 单次上限 | 10,000 字符（原 design/00 §7） | **8000** 字符（`MAX_CHUNK_LENGTH`） | `common/TTSManager.ets:21` |
| INV-01 违例数 | 「当前有 10 条存量违例」（`dependencies.md` §3 末段） | **实测 0 违例，且已无 `pathNot` 豁免**：页面改经 `CacheService` / `SearchService` / `ReaderPageControls` 访问引擎与缓存（2026-11-25 收敛，原 6 个直连文件已清零） | `npx dependency-cruiser …` → `✔ no dependency violations found (122 modules)`；`.dependency-cruiser.cjs` 无 `pathNot` |

> 结论：文档里的「实测确认」四个字不构成免检理由。凡是涉及系统边界或播放链路的结论，必须能在 `entry/src/main/ets/**` 找到当前代码行号，否则按「待核」处理并写进本节。

## 8. 八条主链路（用户动作 → 模块协作）

| 编号 | 链路 | 入口 | 出口 | 涉及模块 |
|---|---|---|---|---|
| F1 | 搜索 | `SearchService.doSearch` | 结果列表 | `BookSourceEngine`→`ArkBookSourceEngine`、`SearchSort`、`BookshelfManager` |
| F2 | 导入本地 TXT | `LocalBookImportController` 选文件 | 书架出现新书 | `TxtParser`、`LocalBookManager`、`BookshelfManager` |
| F3 | 阅读加载 | `ReaderPage.aboutToAppear`/翻章 | 页面渲染 | `BookSourceEngine`、`ContentCache`、`Pagination` |
| F4 | TTS 播放（含阅读页就地改在线语音参数） | `ReaderPage.togglePlay` / 控制栏「在线语音」面板 | 出声（系统 TTS 或在线 mp3） | `TTSManager`、`TtsOnlineBridge`、`OnlineTtsEngine`、`TTSWatchdog`、`TTSPreloadBuffer`、`TTSChunker`、`AVSessionManager` |
| F5 | 换源 | `ReaderPage` 换源面板 | 新源内容 | `SwitchSourceManager`、`BookSourceEngine`、`BookshelfManager` |
| F6 | 后台播放 | `AVSessionManager.setPlaying(true)` | 通知栏 + 后台 | `AVSessionManager`、`AVSessionBg`、`TTSManager` |
| F7 | 位置保存/恢复 | `aboutToAppear`/`aboutToDisappear` | `BookshelfManager` 持久化 | `BookshelfManager`、`Storage` |
| F8 | 正文净化（内置规则 + 用户自定义规则） | `ReaderContentController.loadContent` / `PurifyRulePage` / 阅读页长按选中 | 排版/朗读用的干净正文 | `ContentPurifier`、`PurifyRules`、`TextPurifySetting` |
| F9 | 关于与合规 | 设置页「关于」→ `AboutPage` | 隐私政策全文 / 脱敏诊断 / 仓库与许可 | `PrivacyText`、`FeedbackInfo`、`LogExporter` |

### 8.1 在线语音通道（用户自定义服务地址，可在设置页开关）

开关打开后 `TTSManager.doInit` 不再创建系统引擎，改由 `TtsOnlineBridge` 装配 `OnlineTtsEngine`：

- 一段 = `POST /v1/audio/speech`，请求体 `{input, voice, speed, pitch, style, volume}`（字段名与 Worker 严格对齐，`pitch`/`volume` 传字符串），返回整段 mp3（24kHz/48kbps，服务端硬编码，没有格式参数）。
- **不切段**：朗读单元 = 一个完整自然段（`SpeechUnits.buildPageSpeechUnits`）。分页把同一段切成两半时
  （后一页首行没有段首缩进），前半句在上一页**不读**，留到下一页与后半合并成整段读一次 —— 同一段永远只请求一次、
  只播一次。`ONLINE_MAX_CHUNK_CHARS = 200` 只剩遗留的整页切段路径在用（试听文本、旧调用）。
  单次请求因此可能是一整段（几百字），起播看门狗按字数伸缩（`onlineStartWatchdogMs`，20s + 20ms/字，上限 90s），
  固定 20 秒会把长段的正常合成误判成哑死。
- **噪声段落不进队列**：纯符号（`***`、`——`、`……`、`◆◆◆`）与单个拉丁字母/数字（页码、选项标记）
  在 `SpeechUnits` 就剔除（`isSpeakableUnit`：去掉标点后只剩 0 个字形，或只剩 1 个拉丁字形即视为噪声；
  单个汉字保留，单字成段是正文）。既不进朗读队列，也不进预取与预热，**连请求都不会发**。
  整页都是这种行时 `speakChapterPage` 返回 false，阅读页按「本页读完」继续下一页；
  手动翻到这种页则停播 —— 不停的话上一页的旧队列会接着读完，声音与页面对不上。
- **预取（向上看三段，跨页不落空）**：`prefetchTexts(chunks, i, depth, nextPageChunks)` 从 `chunks[i+1]` 取
  `depth` 个段落单元，本页取不满就继续吃下一页的单元（`TTSPreloadBuffer.peek` 只读不消费，翻页时那批单元仍整批交给下一页朗读）；
  结果进内存缓存（键含 voice/speed/pitch/style/volume，改参数自动失效）。
  - **单元来源必须同源**：朗读、预读队列、页末预热、章末预热全部走同一个 `buildPageSpeechUnits`。
    以前预读队列按「逐段切」、`speak` 按「攒到 60 字切」，同一页切出的首段文本不同 → 缓存键对不上 → 预热全部落空。
  - **段推进必须 `notifyState()`**：阅读页的高亮换算与页末预读都挂在 `onStateChange` 上；不通知的话
    `currentChunk` 永远停在 0，预读只在页首触发一次且要求本页 ≤2 段 → 翻页必然 cache miss。
  - 跨页：本页最后一段播的时候，下一页首段已经在队列里 → 翻页即起播。
  - 章末：`warmNextChapterFirstPage` 用当前排版把下一章分一次页、取真正的第一页单元交给 `warmPageUnits`，
    翻章后 `loadContent → speak` 首段直接命中缓存（只在正文已在 ContentCache/本地文件时出手，绝不在预读里发网络请求）。
  - 「预取段数」默认 2、上限 3：短句段只有 3~5 秒音频，单段预取赶不上一次 2~5 秒的合成。
- **切段不重建播放器**：`primeNext` 把 `following[0]` 的播放器提前建好并 `prepare` 到 `prepared`（`PrimedPlayer`，**只备一段**）；
  下一段 `speak` 按缓存键认领后直接 `play()`。写文件 + `createAVPlayer` + `prepare` 在真机上要 150~400ms，
  缓存命中省不掉这一段——「翻页顿一下」就是它（2026-12-03 实测）。预备播放器**不受 `stop()` 影响**
  （宿主翻页/换段前必先 `stop`），只在改配置、清缓存、目标文本变化时释放。
- 播放走 AVPlayer：写临时文件 → **关闭写句柄** → 以只读 fd 打开 → `fdSrc = {fd, offset, length}`。
  写完不关、或用旧写法 `url='fd://N'`，state 会立刻进 error。
- 写 mp3 缓存文件**不调 `fsyncSync`**：音频随时可重取，而它会同步阻塞主线程几十毫秒，恰好压在翻页那一帧上。
- **设完 `fdSrc` 必须显式 `prepare()`**：赋值只把状态推到 `initialized`，不调 `prepare()` 就永远停在 `initialized`，
  表现是「HTTP 200、有字节、完全不出声」，20 秒起播看门狗超时重试后放弃（2026-12-03 真机实测）。
  另：`stop()`/`release()` 返回 Promise，状态不合法时 reject，`try/catch` 接不住会变成 `unhandledRejection`，必须挂 `.catch()`。
- 推进仍由 `TTSManager.onChunkComplete` 统管；在线段只 `armStart`（20 秒等首个字节），不 `armProgress`（按字数估朗读时长会把慢网络误判成卡死）。
- 格式固定 mp3：鸿蒙只保证 `m4a/aac/mp3/ogg(VORBIS)/wav(PCM)`，ogg 里装 opus 解不出声，所以这条链路不提供格式选项，也拿不到逐段 PCM 高亮（按段边界高亮）。
- **阅读页就地改参数**：控制栏「在线语音」行（`ReaderControls`）显示 `音色 · 语速` 摘要，点开 `OnlineVoicePanel`
  弹层改音色/风格/语速/音调/音量/预取。面板内是草稿，只有「保存」才落值：`TTSManager.applyOnlineConfigLive`
  只换参数（不 pause / 不 stop / 不重读），`OnlineTtsEngine.setConfig` 按新参数作废旧缓存，紧接着
  `reprefetchFollowing` 用同一套 `prefetchTexts`（含 `preload.peek` 的下一页首段）把后面几段重新取一遍 ——
  当前这段不受影响，下一段开口就是新声音。旧参数的在途请求回来时按 `cfgEpoch` 丢弃，不挤占缓存名额
  （缓存上限只有 `prefetch+1`）。在线模式下阅读页不再单放语速行（避免两个语速入口），
  系统 TTS 模式仍保留语速行。
- **失败语义（网络 ≠ 失败）**：网络类错误（切网/断网/读超时，含看门狗给的 `-2`）不算「这段读不出来」，
  只算「此刻发不出去」→ 保持朗读中、按 2→3→5→8→13→21→30s 退避重发**同一段**，系统报网络可用时立刻掐掉在途请求重发，
  3 分钟拿不到才暂停并告知用户；每次重发主备交替（`TtsNetworkWait`）。服务端明确回错（非 200、不是音频、参数问题）才按
  `MAX_ERROR_RETRY=2` 重试后暂停上报。用户已暂停/清场后迟到的错误直接丢弃，不消耗重试预算。
- **调度**：总并发 2、预取只占 1，当前段永远优先；两个槽都被预取/上一代请求占住时踢掉一条腾位。
  掐断在途请求必须同时把任务从 `inflight` 摘掉作废 —— 等网编排是「先掐断、同一次调用里紧接着重发同一段」，
  不作废就会被去重借到刚掐死的请求、必然再失败一轮（真机 2026-12-10）。暂停只丢「还没发出的预取」，
  在途的当前段请求与已合成字节留下给续读复用。预取失败只写日志、绝不影响当前段。细则见 `constraints.md` §六点五。
- **主备端点**：配置里的 `backupUrl` 可空。同一端点连续失败 `ENDPOINT_FAILOVER_THRESHOLD=3` 次就换另一个
  （只数通路类错误与 5xx，客户端掐断和 4xx 不计），备用连续失败同样次数再回头探主地址；用户在设置页改地址即
  `reset()` 从头计数。真机 2026-12-10：主地址 `tts.coldsoul.net` 连续 `2300028`，没配备用地址时只能干等。
- **请求记录**：每次 `POST /v1/audio/speech` 都留一行开始与一行结束——`[req#N] start host= endpoint= chars= prefetch=`
  与 `[req#N] done ok|fail cost=<ms> code= host= chars=`；客户端主动掐断记 `[req#N] cancelled cost=`，不进成功率。
  同一份记录进 `OnlineRequestTrace` 环形缓冲（24 条），设置页「接口请求记录」直接看最近 12 次。

### 8.2 正文净化（站点广告 / 网址，可在设置页开关）

`ContentPurifier.purifyChapterText` 是唯一净化实现（纯函数，`source-core`），在**分页与朗读之前**执行一次：

- 入口同源：`ReaderContentController.loadContent` 在 `sanitizeChapterHtml` 之后、`buildChapterParagraphs` 之前调
  `purifyIfEnabled`；章末预热 `warmNextChapterFirstPage` 调 `prepareChapterText`（内部就是 sanitize + 净化同一个组合）。
  两边必须一致，否则预热出来的音频接不上翻页首段（同 `SpeechUnits` 的教训）。
- 判定三级，原则是**宁可漏删不可误删**：① 站点强推广词（`请记住本站`/`笔趣阁`/`本章未完`/`一秒记住`…）整行丢；
  ② 行内含网址时，抹掉网址后剩不到 12 字或不成句 → 整行丢，否则只抹网址片段、保留句子；
  ③ 短行（≤30 字）+ 弱词（`本站`/`首发`/`广告`…）+ 句末无标点 → 整行丢（「本站首发」丢，「他喜欢阅读。」留）。
- 顺带丢掉正文首行重复的章节标题（标题由 `buildChapterParagraphs` 统一补）与相邻完全相同的 ≥12 字重复段（采集副作用）。
- **行首缩进（全角空格）必须原样保留**：`SpeechUnits` 靠「续接行没有段首缩进」判断跨页段落归属，trim 掉缩进会把段落切碎。
- 开关 `content_purify_v1` 默认开（只有显式存 `'0'` 才关）；关闭后 `purifyIfEnabled` 原样返回、不改一个字符。
  设置页「朗读设置 → 正文净化」，切换后下一次加载章节生效（已加载的章节不重排）。
- 日志：`[purify] ch=N 1234→1100 字（-134）`，字数为 0 变化时不打。

**规则可编辑**：内置词表只能覆盖常见站点，每个源还有自己那几句，所以规则对用户开放（`PurifyRules`，纯函数）：

| 模式 | 语义 | 适合 | 来源 |
|---|---|---|---|
| `line`（整段删除） | 行内出现这段文字 → 该自然段整段不进排版、不朗读 | 「本章未完请点击下一页」「天才一秒记住本站」 | 内置 + 自定义 |
| `fragment`（只删这段） | 只把这几个字抹掉，句子其余部分保留 | 正文里嵌的网址、公众号、书友群号 | 自定义 |

- **内置词同列表展示**：`ContentPurifier.builtinStrongRules()` 把 `AD_STRONG`（38 条强推广词）转成 `line` 规则，
  规则页把它们作为默认项列出来（标「内置」），可逐条关闭。关闭只把文本记进 `content_purify_builtin_off_v1`，
  净化时 `containsAnyEnabled` 跳过该词 —— 不删代码里的词表，将来词表升级仍能重新启用。
  内置项不可「删除」只可「关闭/启用」，自定义项才是真删（`removePurifyRuleAt` 按 `builtin` 分派）。
- 三个入口、一个存储键：设置页「净化规则」→ `PurifyRulePage`（手输新增/删除/关停内置词）、阅读页**长按选中正文**→
  自定义选中菜单（整段删除 / 只删这段 / 复制）。两处都走 `TextPurifySetting.addPurifyRule`，落到
  `content_purify_rules_v1`（`PurifyRules.parseRules` 宽容解析：坏 JSON/坏行逐条丢，同文本视为改模式，上限 300 条）。
  列表视图由 `buildRuleView` 生成：自定义在前（新加的置顶）+ 内置在后；用户规则与内置词同文本时只留用户那条。
- 匹配口径：正文与规则都先 `normalizeRuleText`（去零宽、空白压成一个空格、去首尾），
  所以连全角缩进一起选中也能命中，而**正文缩进本身一个字都不动**（跨页段落判定依赖它）。
- 生效时机：未朗读时选中加规则 → 记下页码立刻重新加载（当场看效果）；朗读中不重排（会打断当前段），
  提示下一次加载/换页生效。规则页新增后换章生效。
- `PurifyRules` 无 ohos 依赖，命中/解析/增删全部在 node UT 里锁死（`tests/node/purifyrules.test.mjs`）。

## 9. 四台状态机

| 编号 | 状态机 | 宿主 | 状态集 | 关键迁移 |
|---|---|---|---|---|
| S1 | TTS 引擎 | `TTSManager` | `IDLE / SPEAKING / STOPPING` | `speak`/`pause`/`stopOnly`/停稳协议（细则见 `constraints.md` §六） |
| S2 | 阅读页 | `ReaderPage` | `loading → ready → playing → flipping` | `loadContent`/`togglePlay`/`handlePageComplete` |
| S3 | 搜索 | `BookshelfView` | `idle → searching → done` | `doSearch`/批次完成/flush |
| S4 | 睡眠定时 | `ReaderPage` | `-1 本节后 / 0 关闭 / 1~120 分钟` | `handleSleepChange`（滑杆与 ± 都是 1 分钟一步，`-1` 由 `handlePageComplete` 消耗；纯函数 `clampSleepMinutes`/`stepSleepMinutes`） |

协作：S3 开书 → S2 主控；S2 `togglePlay` → S1（回调回报，不反向调用）；S2 `loadContent` → S4 影响自动连播。
