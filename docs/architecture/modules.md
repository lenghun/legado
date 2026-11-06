# 模块清单（modules）

> 有哪些模块、在哪个层、是不是单例、关键 API 是什么、对应哪个 `.ets`。
> **本文件是「模块/用例清单」的唯一写入口**；行数只在 `line-counts.md`，依赖规则只在 `dependencies.md`。
> 依据：文件与 API 全部逐条对照 `entry/src/main/ets/**` 实测（行号即证据），总计 **74** 个 `.ets`（`find entry/src/main/ets -name "*.ets" | wc -l`）。

---

## 1. 分层文件分布

| 层 | 目录 | 文件数 | 代表 |
|----|------|-------:|------|
| UI 层 | `entry/src/main/ets/pages/` | 15（页面 8 + 组件 7） | `MainPage.ets`、`ReaderPage.ets`、`components/ReaderControls.ets` |
| 业务层 | `entry/src/main/ets/common/`（Manager/服务型） | 13（10 单例 + 3 非单例服务） | `TTSManager.ets`、`BookshelfManager.ets`、`AVSessionBg.ets` |
| 纯函数层 | `entry/src/main/ets/common/`（Flow/Parser/Sort/Helper/Types） | 44 | `ReadingFlow.ets`、`TxtParser.ets`、`SearchSort.ets` |
| 基础设施层 | `common/Storage.ets`、`common/BookSourceEngine.ets`、`common/ArkBookSourceEngine.ets`、`common/RuleEngineCore.ets`、`common/HttpHelper.ets` | 5 | 规则引擎已完全 ArkTS 化（L4，2026-11-05） |
| 应用骨架 | `entryability/`、`abilitystage/` | 2 | `EntryAbility.ets`、`MyAbilityStage.ets` |

> 计数口径：`find <dir> -name "*.ets" | wc -l`；合计 15 + 57 + 1 + 1 = 74（`common/` 共 57 个文件）。

---

## 2. 业务层：10 个单例（`getInstance()`）

单例判据：`grep -rn "static getInstance" entry/src/main/ets --include=*.ets` 恰好命中下列 10 个文件。

| # | 模块 | 文件 | 职责 | 关键 API（public） | 依据 |
|---|------|------|------|--------------------|------|
| 1 | **TTSManager** | `common/TTSManager.ets` | TTS 引擎生命周期 + 三态状态机（IDLE/SPEAKING/STOPPING）+ 分块推进 + 哑死看门狗 | `init()`、`speak(text,startChunk)`、`preloadNextChunks()`、`recreateEngine()`、`stepBack()`、`onStateChange()`、`onChapterComplete()` | `:56`、`:92`、`:148`、`:177`、`:261` |
| 2 | **BookSourceEngine** | `common/BookSourceEngine.ets` | 门面：四段转发给 `ArkBookSourceEngine`（无 WebView） | `getInstance()`、`search()`、`bookInfo()`、`chapterList()`、`chapterContent()` | 全文 |
| 3 | **BookSourceManager** | `common/BookSourceManager.ets` | 书源解析/导入/校验/持久化 | `load()`、`addSource()`、`removeSource()`、`toggleSource()`、`markSourceUnavailable()`、`getEnabledCount()` | `:52`、`:59`、`:95`、`:120` |
| 4 | **BookshelfManager** | `common/BookshelfManager.ets` | 书架 CRUD + 多源映射 + 位置记忆（章/段/页） | `load()`、`addBook()`、`updatePositionAndPage()`、`switchSource()`、`getActiveSourceUrl()` | `:33`、`:67`、`:156`、`:121` |
| 5 | **ContentCache** | `common/ContentCache.ets` | LRU 章节/目录缓存 + 防抖落盘 | `load()`、`getChapterContent()`、`putChapterContent()`、`clearBook()`、`getCacheSize()` | `:29`、`:50`、`:62`、`:98` |
| 6 | **LocalBookManager** | `common/LocalBookManager.ets` | TXT 导入调度 + 按章文件存储 + 缓存裁剪 | `init(ctx)`、`importBook()`、`getChapterContentAsync()`、`trimCaches()` | `:29`、`:238`、`:178`、`:103` |
| 7 | **AVSessionManager** | `common/AVSessionManager.ets` | 媒体会话、锁屏/通知栏 5 事件、保活 focusRenderer（0.001 音量） | `init(ctx)`、`setMetadata()`、`setPlaying()`、`deactivate()`、`onChapterNavigate()` | `:42`、`:49`、`:150`、`:206`、`:262` |
| 8 | **AudioInterruptHandler** | `common/AudioInterruptHandler.ets` | 音频焦点中断（DUCK/UNDUCK/STOP）→ 幂等动作 | `attach(renderer)`、`detach()` | `:26`、`:37` |
| 9 | **Storage** | `common/Storage.ets` | preferences + 文件 IO 唯一入口 | `init(ctx)`、`put/get`、`putFile/getFile`、`purgeLegacyKeys()` | `:19`、`:26`、`:99`、`:62` |
| 10 | **FileLogger** | `common/FileLogger.ets` | 落盘日志（含 ST/EV 结构化事件流） | `init()`、`log()`、`logEvent()`、`flushNow()`、`readLatestLog()` | `:52`、`:57`、`:79`、`:109` |

**非单例的业务服务**（按需 new，生命周期短于 App）：

| 模块 | 文件 | 职责 | 依据 |
|------|------|------|------|
| **SwitchSourceManager** | `common/SwitchSourceManager.ets` | 换源：构建选项、全量刷新、探测、选择生效；由 Reader 侧持有 | `:127`（`export class`，无 `getInstance`）；实例化于 `common/ReaderPageControls.ets:20` |
| **AVSessionBg** | `common/AVSessionBg.ets` | 长时任务申请/停止 + `continuousTaskSuspend` 监听 | `:25`、`:48`、`:65` |
| **SwitchTaskStore** | `common/SwitchTaskStore.ets` | 换源当日任务缓存持久化 | `:123`（工厂 `new SwitchTaskStore(new StorageSwitchTaskIo())`） |

---

## 3. 纯函数层（42 个，按职责分组）

判据：无 `ohos.*` 副作用、可被 node UT / 设备 UT 直接调用。

| 组 | 模块 | 关键纯函数 |
|----|------|-----------|
| 阅读/翻页决策 | `Pagination`、`ReadingFlow`、`FlipTtsResume`、`FlipTtsAction`、`FlipDebounce`、`ReaderPageHelper` | `paginate()`；`shouldAdvanceOnComplete()`、`getNextReadingTarget()`、`sleepTimerNextState()`；`computeFlipRight/Left()`、`resolvePrevChapterPage()` |
| TTS 状态与分块 | `TTSStateMachineFlow`、`TTSChunker`、`TTSAudioHelper`※ | `dispatchCallback()`、`shouldEnterStopping()`；`splitTextIntoChunks()`、`hardSplit()`、`getParagraphIdx()`、`buildSpeakParams()`、`estimatePcmDurationMs()` |
| 书源解析与协议 | `SourceParser`、`BridgeProtocol`、`SourceFormatCompat`、`BookSourceTypes`、`IBookSourceEngine`、`ContentValidator`、`HtmlSanitizer` | `parseSourceCode()`；`classifyBridgeUrl()`、`parseBridgeId()`、`parseBridgeData()` |
| 排序与匹配 | `SearchSort`、`SourceSort`、`ChapterMatch` | `getMatchType()`、`sortResults()`、`makeSearchKey()`；`findChapterByName()` |
| 章节加载 | `ChapterLoader`、`ChapterListLoader` | `verifyAndLoadChapters()`、`validateChapterResult()`；`loadChapterListWithFallback()`、`fetchChapterListForSource()`、`preloadAdjacentChapters()` |
| TXT 解析 | `TxtParser`、`TxtStreamFlow`、`LocalBookImport` | `parseChapters()`、`findChapterHeadings()`、`splitByHeadings()`；流式解码累加器 + 行游标 |
| 音频/缓存/存储策略 | `AVSessionFlow`、`CacheTrimFlow`、`MaintenanceFlow`、`MemWatermark` | `shouldStopBackground()`、`stopButtonAction()`；裁剪/轮转/内存水位判定 |
| UI 辅助 | `StyleSpec`、`AlertDialogHelper`、`UiVisibility`、`BookshelfNavHelper`、`ReaderPageControls`、`LogExporter`、`SelfTest`/`SelfTestHelper`/`SelfTestHelper2` | 常量 token、弹窗参数、可见性判定、自测入口 |
| 测试替身 | `MockBookSourceEngine` | 设备 UT 的假引擎（`Ability.test.ets:30` 引用） |

※ `TTSAudioHelper` 生产零引用（仅 `Ability.test.ets:26` 引用）——见 §7。

---

## 4. UI 层（15 个）

| 文件 | 职责 | 依据 |
|------|------|------|
| `pages/MainPage.ets` | 应用入口页：3 Tab 容器 + 启动时序（L4 后不再承载 WebView） | `aboutToAppear()` |
| `pages/ReaderPage.ets` | 阅读 + TTS 控制 + 翻页 + 换源面板 + 异步章节加载（依赖最多，故上限 600） | `docs/design/07-阅读器.md` |
| `pages/BookshelfView.ets` | 书架 UI + 搜索 + 本地导入入口 | 同上 |
| `pages/ChapterListPage.ets` | 章节目录薄查看器（UX 重构后不再加载） | `docs/design/08-章节目录.md` |
| `pages/SourceView.ets` | 书源管理 UI + 导入 + 校验 | `docs/design/09-书源管理.md` |
| `pages/SettingsView.ets` | 设置 + 缓存 + 自测 + 测试书 | `docs/design/10-设置与自测.md` |
| `pages/BookshelfActions.ets`、`pages/SourceActions.ets` | 从页面抽出的动作纯函数（`pickLocalFile`/`doSearch`、`doNetworkImport`/`scanQRCode`） | 同名文件顶部注释 |
| `pages/components/`：`ReaderControls`、`ReaderTopBar`、`ReaderStateView`、`SwitchSourcePanel`、`SearchResultsList`、`ChapterListItems`、`ProgressBar` | 阅读页控件（含字号 A± 内联实现）、顶栏、状态视图、换源面板、搜索结果、章节项、顶部进度条 | `grep -rn "stepFontSize" pages/components/ReaderControls.ets` |

> **接口契约**：页面与 Manager 的契约由代码顶部注释 + 本表维护；原 `docs/architecture/overview.md` 末尾的「MainPage.ets 接口契约」已并入本表（`MainPage`：`@State refreshTrigger`、`@State currentTab`、3×`TabContent`、1×1 `Web`）。

---

## 5. 模块 ↔ 用例模块映射（10 模块 / 163 项）

| 用例模块 | 名称 | 用例数 | 主要代码落点 |
|----------|------|-------:|--------------|
| M01 | 导入搜索 | 21 | `BookshelfView`、`BookshelfActions`、`BookSourceManager`、`BookSourceEngine` |
| M02 | 阅读翻页 | 30 | `ReaderPage`、`Pagination`、`ReaderPageHelper`、`ChapterListLoader` |
| M03 | 听书播放 | 32 | `TTSManager`、`TTSChunker`、`AVSessionManager`、`AudioInterruptHandler` |
| M04 | 断点续读 | 10 | `BookshelfManager`（`updatePositionAndPage`）、`ReaderPage` |
| M05 | 换源 | 13 | `SwitchSourceManager`、`ChapterMatch`、`SwitchTaskStore` |
| M06 | 书源管理 | 10 | `SourceView`、`SourceActions`、`SourceParser`、`BookSourceManager` |
| M07 | 书架管理 | 10 | `BookshelfView`、`BookshelfManager` |
| M08 | 设置缓存 | 10 | `SettingsView`、`ContentCache`、`Storage`、`StyleSpec` |
| M09 | 异常边界 | 22 | `ContentValidator`、`AlertDialogHelper`、`FileLogger`、`MockBookSourceEngine` |
| M10 | 睡眠定时 | 5 | `ReadingFlow.sleepTimerNextState()`、`SleepTimerHelper` |
| 规则引擎（L4） | `RuleEngineCore` + `ArkBookSourceEngine` | M11（R01-R12） | `tests/node/blocks/ruleengine.ets`、`arksource.ets` |

取法：`for f in docs/usecases/M*.md; do printf "%s %s\n" "$(grep -coE '^## [A-J][0-9]{2}' $f)" "$(basename $f)"; done` → 合计 163。
**注意**：`docs/usecases/README.md` 与 `docs/README.md` 的合计仍写 128/123（含 `已验证/待验证` 列），属台账 L14–L17 待修项，归 T4；本表为唯一权威。

---

## 6. 新增一个模块/文件的落点

1. 判断层：UI 页面 → `pages/`；有状态跨页面 → `common/*Manager.ets`（并登记进 §2）；无副作用决策 → `common/*Flow.ets` 或 `*Helper.ets`。
2. 行数上限按 `line-counts.md` §2 的分级口径；超限先拆再交。
3. 依赖：`pages/` 不得直连引擎实现（INV-01）；纯函数不得 import Manager（`dependencies.md` §2）。
4. 登记三件事：本文件 §2/§3 表、`line-counts.md`（跑生成命令）、`docs/README.md`（交 T4）。

---

## 7. 零引用 / 待核清单（生产代码零引用，仅设备 UT 或完全无用）

| 文件 | 生产引用 | 设备 UT 引用 | 判定 | 处置 |
|------|---------:|-------------:|------|------|
| `common/TTSAudioHelper.ets` | 0 | 1（`Ability.test.ets:26`） | `playType:1` 后不再自播 PCM，功能已废 | 待清理（含 UT 断言），不属本次范围 |
| `common/MockBookSourceEngine.ets` | 0 | 1（`:30`） | 仅测试替身，符合预期 | 保留 |
| `common/BatchEdit.ets` | 0 | 1（`:41`） | 只剩 UT 引用 | 待核 |
| `common/FlipDebounce.ets` | 0 | 1（`:42`） | 只剩 UT 引用 | 待核 |
| `common/QRImport.ets` | 0 | 1 | 二维码导入入口未接线 | 待核 |

举证命令：`grep -rln "<文件名>" entry/src/main/ets --include=*.ets | grep -v "common/<文件名>.ets"` → 0；`grep -rln "<文件名>" entry/src/ohosTest --include=*.ets` → 1。
