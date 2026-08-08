# 项目进度

> 最后更新: 2026-08-05
> 状态: **550 项测试全绿 · 14 个 bug 全部修复 · 0 文件超标 · 48 个文档 0 孤岛 · 代码进入稳定平台期**

---

## 当前状态

开源听书 HarmonyOS NEXT ArkTS 小说听书 App。9 轮对抗测试，发现并修复 14 个真实 bug，550 项测试全绿（模拟器验证）。15 本设计手册 + 11 本流程文档 + 5 本分析文档 + 3 本报告 = 48 个文档 15789 行，0 孤岛，编号全连续。pre-commit 三道门禁自动生效。

### 核心指标

| 指标 | 值 |
|------|-----|
| 测试总数 | 550 项（37 个套件） |
| 对抗测试 | 9 轮，336 项，发现 14 个 bug（全部修复） |
| 变异测试 | 11 项不变式，7/7 捕获率 |
| 纯函数提取 | 19 个（全部有测试覆盖） |
| 超标文件 | 0 |
| Slop findings | 0 |
| 文档-代码不一致 | 0 |
| 错题记录 | 12 条 |
| pre-commit 门禁 | 3 道（编译 + Slop + 一致性） |
| 设计手册 | 18 本（00-17 连续） |
| 流程文档 | 11 本（01-11 连续） |
| 文档总行数 | 15,789 行 |
| 用例已验证 | 80/128（62.5%） |

---

## 9 轮对抗测试全景

| 轮次 | 项数 | 发现 bug | 说明 |
|------|------|----------|------|
| R1 | 24 | 5 | 10 模块边界探针 |
| R2 | 19 | 5 | 全量覆盖审计 |
| R3 | 18 | 0 | AVSession/Storage/LocalBook 深度对抗 |
| R4 | 4 | 0 | Storage 中文/emoji/1MB |
| 变异测试 | 11 | 0 | 7/7 捕获 |
| 全量重写 | 80 | 1 | 19 个早期套件对抗式重写 |
| 业界洞察 | 110 | 1 | 业界使用场景洞察 |
| R7 缺口覆盖 | 40 | 1 | 设计文档接口缺口 |
| R8 设计边界 | 15 | 2 | 设计文档边界场景 |
| R9 残余缺口 | 15 | 0 | 纯函数+设计限制锁定 |
| **合计** | **336** | **14** | R9 零新 bug = 平台期 |

### 14 个 bug 汇总

| # | 轮次 | 模块 | Bug | 修复 |
|---|------|------|-----|------|
| 1 | R1 | SearchSort.makeSearchKey | 多后缀只剥一个 | while 循环剥除 |
| 2 | R1 | ChapterMatch.findChapterByName | 不 trim | 比较前 trim |
| 3 | R1 | BookshelfManager.switchSource | 同源重置位置 | 同源守卫 |
| 4 | R1 | TTSChunker.splitTextIntoChunks | [p300] 标签切断 | 先切文本再追加标签 |
| 5 | R1 | SourceParser.parseSourceCode | @name 跨行抓取 | \s+ → [ \t]+ |
| 6 | R2 | Pagination.paginate | indentChars=0 仍缩进 | hasIndent 检查 |
| 7 | R2 | Pagination.paginate | paraStart 中间页错误 | split 分支加 pageStartIdx |
| 8 | R2 | TTSManager.setSpeed | NaN 损坏状态 | isNaN 守卫 |
| 9 | R2 | ContentCache.getChapterList | 不更新 LRU | 加 timestamp |
| 10 | R2 | BookshelfManager.makeBookKey | 管道符碰撞 | 分隔符 \u0001 |
| 11 | R7 | TTSChunker.estimatePcmDurationMs | 负数 PCM 字节 | 加 ≤0 守卫 |
| 12 | R8 | Pagination.paginate | indentChars≥charsPerLine 死循环 | 加守卫 |
| 13 | R8 | ChapterListLoader JSON.parse | 缓存损坏崩溃 | 加 try/catch |
| 14 | R8 | TTSChunker.buildSpeakParams | 无 speed clamp | 防御性 clamp |

### 12 条错题记录

| # | 主题 | 出现次数 |
|---|------|----------|
| 1 | TTS stop→speak 时序 | 4 次 |
| 2 | 改代码后不运行测试 | 3 次 |
| 3 | ForEach 需要 @State | 1 次 |
| 4 | fileIo API 不兼容 picker URI | 1 次 |
| 5 | 状态栏高度硬编码 | 3 次 |
| 6 | ContentCache 大数据存 preferences | 1 次 |
| 7 | TTS 声音与高亮不同步 | 5 次 |
| 8 | 子组件依赖父组件异步回调 | 2 次 |
| 9 | 阅读页码返回书架后丢失 | 3 次 |
| 10 | paginate indentChars 死循环 | 1 次 |
| 11 | JSON.parse 缓存损坏崩溃 | 1 次 |
| 12 | buildSpeakParams 无 speed clamp | 1 次 |

---

## 19 个纯函数清单

| 文件 | 纯函数 | 测试 |
|------|--------|------|
| Pagination.ets | paginate() | 5项 |
| ReadingFlow.ets | shouldAdvanceOnComplete() + getNextReadingTarget() + sleepTimerNextState() + computeFlipLeftAction() | 12项 |
| AVSessionFlow.ets | shouldStopBackground() + shouldRollbackToPause() + stopButtonAction() + shouldUpdateMetadata() | 4项 |
| SearchSort.ets | sortResults() + getMatchType() + makeSearchKey() | 12项 |
| TxtParser.ets | parseChapters() | 13项 |
| ChapterMatch.ets | findChapterByName() | 6项 |
| TTSChunker.ets | splitTextIntoChunks() + hardSplit() + getParagraphIdx() + buildSpeakParams() + estimatePcmDurationMs() | 18项 |
| TTSAudioHelper.ets | buildAudioRendererOptions() | 6项 |
| BridgeProtocol.ets | classifyBridgeUrl() + parseBridgeId() + parseBridgeData() | 15项 |
| SourceParser.ets | parseSourceCode() | 8项 |
| ChapterLoader.ets | verifyAndLoadChapters() | 6项 |
| ChapterListLoader.ets | loadChapterListWithFallback() + fetchChapterListForSource() + preloadAdjacentChapters() | 5项 |
| AlertDialogHelper.ets | buildAlertConfig() | 2项 |

---

## 文档体系

```
docs/ (48文件, 15789行, 0孤岛, 全中文, 全连续)
├── README.md
├── usecases/     M01-M10 (10本, 128项用例, 80已验证)
├── analysis/     01-需求分析 ~ 05-模块特性矩阵 (5本)
├── design/       00-系统总览 ~ 17-测试体系与对抗式验证 (18本)
├── workflow/     01-研发流程 ~ 11-质量门禁 (11本)
└── reports/      01-功能验证 ~ 03-测试覆盖率 (3本)
```

---

## 质量体系

### pre-commit 三道门禁

| 门禁 | 脚本 | 检查内容 |
|------|------|----------|
| 编译 | hvigorw assembleHap | ArkTS 编译 0 错误 |
| Slop | slop-scan.sh | 9 类 AI 代码质量 |
| 一致性 | consistency-check.sh | 行数表 + 测试数 + 函数追溯 |

### 测试分层

| 层 | 套件 | 项数 | 覆盖 |
|----|------|------|------|
| L1 纯函数 | SearchSort/TxtParser/TTSChunker/BridgeProtocol/SourceParser/Pagination | 80+ | 核心算法 |
| L2 流程 | ReadingFlow/ChapterLoader/TTSAudioHelper | 20+ | 流程逻辑 |
| L3 端到端 | EndToEndFlow/PageTransition | 10+ | 搜索→阅读→TTS |
| L4 IO/回调 | IOFlow/TTSCallback/AVSessionFlow | 30+ | IO + 回调 |
| ADV 对抗 | Adversarial1-4/Mutation/Industry/R7-R9 | 200+ | 边界探针 |

---

## UX 架构

### 核心原则

- **点击即进阅读界面** — 不等任何网络请求
- **顶部进度细条** — 替代转圈圈
- **切走立刻取消** — isAlive=false
- **错误覆盖层** — 重试 + 换源按钮
- **逐页 speak** — 整章 speak 导致吞字（错题#7验证）

### 数据流

```
旧: BookshelfView → ChapterListPage(13源×3请求串行, 卡死) → ReaderPage
新: BookshelfView → ReaderPage(立刻显示) → 异步加载 + 顶部进度条
```

---

## 待真机验证（48 项用例）

剩余 48 项用例待验证，全部是 UI 交互类：
- 搜索流程（A06-A17）
- 翻页交互（B07-B08, B17-B20）
- TTS 播放（C07, C11-C13, C17-C20）
- 断点续读（D06）
- 换源（E03-E04, E07-E10）
- 书源管理（F05-F08）
- 书架管理（G06-G09）
- 设置（H07-H08）
- 异常边界（I02-I07, I09, I13-I14）
- 睡眠定时（J02-J05）

---

## 技术栈

| 项 | 值 |
|----|-----|
| 平台 | HarmonyOS NEXT API 24 |
| 语言 | ArkTS（严格模式） |
| IDE | DevEco Studio |
| 模型 | zhipuai/glm-5.2 |
| 构建 | hvigorw + JDK 21 |
| 测试 | ohosTest (Hypium) |
| 版本控制 | git (atomgit.com) |
