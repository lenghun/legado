# 架构总览（overview）

> 一页看懂：这是什么 App、跑在哪几个进程里、代码分几层、启动什么顺序、关键数据流在哪、规模与测试事实是多少。
> **本文件是版本/规模/测试数三个事实的唯一写入口**（`docs/README.md` §3）。细则不在这里：数据流→`docs/design/02`，状态机→`docs/design/03`，算法→`docs/design/04`，约束→。
>
> 图示：[系统架构图](architecture.html)（archify 生成，可交互）；矢量版：[深色](architecture-dark.svg) / [浅色](architecture-light.svg)。

---

## 1. 系统身份

| 项 | 值 | 依据 |
|----|----|------|
| App 名 / Bundle | 开源听书 / `com.opensource.audiobook` | `AppScope/app.json5`（bundleName） |
| 平台 | HarmonyOS NEXT，API 24 | `entry/src/main/module.json5`（deviceTypes + compileSdkVersion） |
| 语言 | ArkTS 严格模式（禁 any/unknown/delete/Set） | `docs/architecture/constraints.md` §二 |
| 版本号 | **2.3.21 / versionCode 1002130** | `grep -E "versionName\|versionCode" AppScope/app.json5` |
| 当前 HEAD | 现取 | `git rev-parse --short HEAD` |
| 工程根 | 仓库根 = DevEco 工程根（`build-profile.json5`、`hvigorfile.ts`、`AppScope/`、`entry/`） | `ls` 根目录 |

> 版本历史见根 `README.md` 的版本表；本文件不复制历史，只在上面写当前值（当前值由 app.json5 派生，改版本时两处同时改或只信 app.json5）。

---

## 1.1 构建模块（当前：entry + 5 个 HAR）

| 模块 | 职责 | 依赖 |
|---|---|---|
| `entry` | 页面、UI 中间层、应用编排与组装 | 其余 HAR |
| `modules/shared-infra` | 日志、存储、计时器、内存指标与瘦身端口 | 无 |
| `modules/playback-core` | 分块、状态机、PCM 队列 | shared-infra |
| `modules/source-core` | 书源规则/校验/选择器/换源纯逻辑/TXT | shared-infra |
| `modules/playback-tts` | TTS、PCM 自渲染、AVSession、音频中断 | shared-infra + playback-core + reader-core |
| `modules/reader-core` | 分页、阅读流程、排版与字号纯逻辑 | 无 |

依赖方向：`entry → feature → core → shared-infra`。各 HAR 只通过根 `Index.ets` 暴露接口；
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
| B7 | **用户书源脚本运行时**（Legado JSON/.js 兼容层） | 用户自带规则，语义与异常形态不受控，解析必须容错 | `common/BookSourceEngine.ets`、`docs/adr/ADR-001-rule-engine-arkts.md` |

**保活事实（易被误读，单列）**：后台播放依赖「AVSession + 长时任务 + 15s 心跳 + focusRenderer 0.001 静音混流」。2026-11-30 起 focusRenderer 写全零样本，40Hz ±1 方波已移除：它只在「正在播放」时存在，而那时 TTS 流本身就是有效播放；方波收益未被证实，且 `setVolume` 失败时会变成可闻底噪。「写零会被判无有效播放」是旧推测，锁屏 30 分钟复测尚未做。
依据：`modules/playback-tts/src/main/ets/AVSessionManager.ets`（`holdFocus`：`createAudioRenderer` → `setSilentModeAndMixWithOthers(true)` → `setVolume(0.001)` → 零样本 writer）。

---

## 3. 四层分层

```
UI 层        entry/src/main/ets/pages/*.ets + pages/components/*.ets          薄组件：只调 Manager，不碰 IO
   ↓ 调用
业务层       entry/src/main/ets/common/*Manager.ets 等 10 个单例               持有状态、跨页面共享、IO 唯一入口
   ↓ 依赖
纯函数层     common/*Flow.ets / *Parser.ets / *Sort.ets / *Helper.ets            
   ↓ 依赖
基础设施层   common/Storage.ets、common/BookSourceEngine.ets、common/ArkBookSourceEngine.ets、common/RuleEngineCore.ets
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
| 源码文件 | **106** 个 `.ets` | `find entry/src/main/ets modules -name "*.ets" \| wc -l` |
| 源码行数 | **14967** 行 | `find entry/src/main/ets modules -name "*.ets" -exec cat {} + \| wc -l` |
| 最大文件 | `common/ArkBookSourceEngine.ets` **592** 行（编排层 600 上限内） | 见 `line-counts.md` §4 |
| node UT | **783 PASS / 0 FAIL**（唯一权威） | `npm run test:node \| tail -1` |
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
| INV-01 违例数 | 「当前有 10 条存量违例」（`dependencies.md` §3 末段） | **实测 0 违例，且已无 `pathNot` 豁免**：页面改经 `CacheService` / `SearchService` / `ReaderPageControls` 访问引擎与缓存（2026-11-25 收敛，原 6 个直连文件已清零） | `npx dependency-cruiser …` → `✔ no dependency violations found (101 modules)`；`.dependency-cruiser.cjs` 无 `pathNot` |

> 结论：文档里的「实测确认」四个字不构成免检理由。凡是涉及系统边界或播放链路的结论，必须能在 `entry/src/main/ets/**` 找到当前代码行号，否则按「待核」处理并写进本节。

## 8. 七条主链路（用户动作 → 模块协作）

| 编号 | 链路 | 入口 | 出口 | 涉及模块 |
|---|---|---|---|---|
| F1 | 搜索 | `BookshelfActions.doSearch` | 结果列表 | `BookSourceEngine`→`ArkBookSourceEngine`、`SearchSort`、`BookshelfManager` |
| F2 | 导入本地 TXT | `BookshelfActions` 选文件 | 书架出现新书 | `TxtParser`、`LocalBookManager`、`BookshelfManager` |
| F3 | 阅读加载 | `ReaderPage.aboutToAppear`/翻章 | 页面渲染 | `BookSourceEngine`、`ContentCache`、`Pagination` |
| F4 | TTS 播放 | `ReaderPage.togglePlay` | 系统 TTS 出声 | `TTSManager`、`TTSWatchdog`、`TTSPreloadBuffer`、`TTSChunker`、`AVSessionManager` |
| F5 | 换源 | `ReaderPage` 换源面板 | 新源内容 | `SwitchSourceManager`、`BookSourceEngine`、`BookshelfManager` |
| F6 | 后台播放 | `AVSessionManager.setPlaying(true)` | 通知栏 + 后台 | `AVSessionManager`、`AVSessionBg`、`TTSManager` |
| F7 | 位置保存/恢复 | `aboutToAppear`/`aboutToDisappear` | `BookshelfManager` 持久化 | `BookshelfManager`、`Storage` |

## 9. 四台状态机

| 编号 | 状态机 | 宿主 | 状态集 | 关键迁移 |
|---|---|---|---|---|
| S1 | TTS 引擎 | `TTSManager` | `IDLE / SPEAKING / STOPPING` | `speak`/`pause`/`stopOnly`/停稳协议（细则见 `constraints.md` §六） |
| S2 | 阅读页 | `ReaderPage` | `loading → ready → playing → flipping` | `loadContent`/`togglePlay`/`handlePageComplete` |
| S3 | 搜索 | `BookshelfView` | `idle → searching → done` | `doSearch`/批次完成/flush |
| S4 | 睡眠定时 | `ReaderPage` | `0→30→60→90→120→-1→0` | `toggleSleepTimer`（纯函数 `sleepTimerNextState`） |

协作：S3 开书 → S2 主控；S2 `togglePlay` → S1（回调回报，不反向调用）；S2 `loadContent` → S4 影响自动连播。
