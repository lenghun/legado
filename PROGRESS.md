# 项目进度

> 最后更新: 2026-08-02

## 当前状态

项目重构完成（根目录=DevEco工程），UT防护网 201 项全绿（模拟器验证），第三轮超标文件拆分完成（5个超标文件全部降到上限以内 + 6个新提取文件 + 45项新纯函数测试），ContentCache tocs 内存泄漏修复，重复 BookSource 接口合并。

---

## 测试防护网

### ohosTest 自动化测试 (201 项 — 模拟器全绿)

| 测试套件                  | 用例数 | 覆盖                                               |
| --------------------- | --- | ------------------------------------------------ |
| StorageTest           | 3   | 文件读写/preferences                                 |
| ContentCacheTest      | 7   | 缓存/LRU/flush持久化/tocs LRU淘汰                       |
| BookshelfManagerTest  | 5   | 增删/多源/位置/换源/孤儿                                   |
| TTSManagerTest        | 6   | splitText/clamp/hasContent/chunkParaMap/clear    |
| LocalBookManagerTest  | 5   | 解析/越界/节回卷                                        |
| BookSourceManagerTest | 5   | 解析/去重/开关/禁用                                      |
| TTSStateMachineTest   | 12  | 每段一chunk/空行/trim/缩进/clear/clamp                  |
| ReaderPageLogicTest   | 5   | paginate纯函数：页面填充/无丢失/跨页拆分/空/单段                   |
| ReadingFlowTest       | 5   | 流程：章节→分页→填充/TTS对齐/无丢失/clear重置/长段落跨页              |
| EndToEndFlowTest      | 7   | 端到端：搜索→书架→章节→缓存→分页→TTS→翻页 + 多源换源 + 缓存持久化 + TTS边界 |
| IOFlowTest            | 12  | 文件IO + 缓存IO + 书源IO                               |
| TTSCallbackTest       | 5   | shouldAdvanceOnComplete：合成/推进/过期/重复/完整流程         |
| PageTransitionTest    | 3   | getNextReadingTarget：翻页/切章/读完                    |
| TTSChunkerTest        | 18  | splitTextIntoChunks/hardSplit/getParagraphIdx/buildSpeakParams/estimatePcmDurationMs |
| BridgeProtocolTest    | 15  | classifyBridgeUrl/parseBridgeId/parseBridgeData  |
| SourceParserTest      | 8   | Legado JSON/Tauri JS/合集元数据/边界                     |

**测试基础设施:**

- `entry/src/ohosTest/ets/testability/TestAbility.ets` — 测试Ability
- `entry/src/ohosTest/ets/testrunner/OpenHarmonyTestRunner.ets` — 测试运行器
- `entry/src/ohosTest/ets/test/TestContext.ets` — 严格模式安全的上下文存储
- `run-tests.ps1` — 强制验证脚本

### SelfTest (61 项 — 手动触发，设置页"自测"按钮)

### 纯函数提取（可测试）

- `common/Pagination.ets` — `paginate()` 从 ReaderPage.buildPages 提取
- `common/ReadingFlow.ets` — `shouldAdvanceOnComplete()` + `getNextReadingTarget()` 从 TTSManager/ReaderPage 提取
- `common/TTSChunker.ets` — `splitTextIntoChunks()` + `hardSplit()` + `getParagraphIdx()` + `buildSpeakParams()` + `estimatePcmDurationMs()` 从 TTSManager 提取（18 项测试）
- `common/TTSAudioHelper.ets` — `createAudiobookRenderer()` 从 TTSManager 提取
- `common/BridgeProtocol.ets` — `classifyBridgeUrl()` + `parseBridgeId()` + `parseBridgeData()` 从 BookSourceEngine 提取（15 项测试）
- `common/SourceParser.ets` — `parseSourceCode()` 从 BookSourceManager 提取（8 项测试）
- `common/ChapterLoader.ets` — `verifyAndLoadChapters()` 从 ChapterListPage 提取

### 第三轮拆分（2026-08-02）

| 文件 | 前 | 后 | 上限 | 提取到 |
|------|-----|-----|------|--------|
| TTSManager.ets | 446 | 303 | 360 | TTSChunker.ets + TTSAudioHelper.ets |
| BookSourceEngine.ets | 371 | 346 | 350 | BridgeProtocol.ets |
| BookSourceManager.ets | 262 | 232 | 250 | SourceParser.ets (+ 修复重复 BookSource 接口) |
| ChapterListPage.ets | 250 | 179 | 200 | ChapterLoader.ets + ChapterListItems.ets 子组件 |
| MainPage.ets | 128 | 94 | 120 | 简化 onUrlLoadIntercept (BridgeProtocol 复用) + 压缩 |
| ContentCache.ets | 140 | 138 | 140 | 修复 tocs 无淘汰内存泄漏 (+MAX_TOCS=50 LRU) |

---

## 已完成功能

### 核心功能

- 导入 Legado 书源（单个+合集）
- 多书源并行搜索，结果去重
- 章节列表 + TTS 朗读
- 后台播放 + 自动连读
- 书架 + 阅读位置记忆（章节+页码+chunk）
- 倍速调节（0.5x~2.0x）+ 睡眠定时
- 本地 TXT 导入
- 二维码扫描导入书源
- 换源面板
- 纯黑 OLED 主题

### TTS 朗读

- 每段单独一个 chunk（onStart 按段触发高亮）
- onComplete 双触发处理（第一次=合成完成，第二次=播放完成）
- 段落间 ~150ms 安全延迟（流畅度优化）
- 暂停/恢复续播
- 速度切换

### 阅读界面

- 分页精确计算（charsPerLine=14, linesPerPage=17）
- 段落跨页拆分（页面填满，无空白）
- 段落缩进 + 章节标题合并

### AVSession + 后台

- 锁屏控制（播放/暂停/上一段/下一段）
- 通知栏常驻（暂停时不消失）
- 后台连续播放

---

## 2026-07-29 修复记录

| 问题                                | 根因                                         | 修复                                           | 验证         |
| --------------------------------- | ------------------------------------------ | -------------------------------------------- | ---------- |
| ohosTest 从未编译运行                   | 无测试Ability + getContext(this)严格模式违规 + 语法错误 | 新建 TestAbility/TestRunner/TestContext + 修复语法 | ✅ 71/71 全绿 |
| 5 项测试期望值是幻觉                       | LLM 生成的测试不调用实际代码                           | 修复测试期望值                                      | ✅ 全绿       |
| 排版下方1/3空白                         | buildPages 整段搬移不拆分                         | 重写 paginate：段落跨页拆分                           | ✅ 真机验证     |
| 页间文字不连贯                           | 同上                                         | 同上                                           | ✅ 真机验证     |
| TTS 没读完就下一句                       | onComplete 可能在音频结束前触发                      | 加 150ms 安全延迟                                 | ✅ 真机验证     |
| TTSManager.clear 不重置 chunkParaMap | clear() 漏了 chunkParaMap=[]                 | 补充重置                                         | ✅ UT 验证    |
| splitText 不更新 this.chunks         | splitText 返回 chunks 但不赋值给 this.chunks      | 加 this.chunks = chunks                       | ✅ UT 验证    |
| 书源校验误报不可用                         | CHECK_TIMEOUT=3s 被 engine init 占用          | CHECK_TIMEOUT 3000→10000                     | ✅ 真机验证     |
| 搜索被 available=false 阻止            | getSources 过滤了 available=false             | 去掉 available 过滤                              | ✅ 真机验证     |
| 网络导入对话框无输入框                       | AlertDialog 无 TextInput                    | 改为内联 TextInput                               | ✅ 真机验证     |
| TTS 段落间停顿长                        | 300ms 安全延迟 + 200ms 恢复延迟 = 500ms            | 300ms→150ms + 移除不必要的 lastStopTime            | ⏳ 待真机验证    |
| 锁屏暂停后通知栏消失                        | setPlaying(false) 调用 stopBackground        | 暂停时不停止后台任务                                   | ⏳ 待真机验证    |
| STATUS.md 测试数虚报                   | 声称"50项"但从未编译运行                             | 更正为实际 108 项                                  | ✅          |

---

## 模拟器验证状态 (2026-07-30)

| 验证项         | 状态  | 证据                                                                |
| ----------- | --- | ----------------------------------------------------------------- |
| App 启动      | ✅   | 全子系统 init：Engine ready + TTS engine created + AVSession activated |
| 书源导入        | ✅   | "Import OK: 天悦小说" (fetchUrl OK, len=21453)                        |
| Engine 搜索   | ✅   | execute OK: search, bridgeRequest + fetchUrl 正常                   |
| 搜索结果        | ⚠️  | 书源 JS 规则返回空数组 "[]" — 书源问题非 app bug                                |
| checkSource | ✅   | 修复后正确报告 FAIL（results.length > 0）                                  |
| TTS 引擎      | ✅   | "TTS engine created" (10s 超时修复后正常)                                |
| ohosTest    | ✅   | 108/108 全绿 (OHOS_REPORT_CODE: 0) — 历史记录: 79/79 (2026-07-30)       |
| 阅读器         | ✅   | 模拟器验证: 导入测试书→阅读器→布局填满→TTS播放                                       |
| TTS 播放      | ✅   | onComplete双触发+150ms延迟, 模拟器验证                                      |
| 锁屏          | ⚠️  | 模拟器锁屏TTS继续, 通知栏控件需真机验证                                            |

## 已知限制

1. ~~搜索用 Promise.all 等全部完成（业界建议流式合并）~~ → ✅ 已优化为 Promise.allSettled + 流式合并 + 100ms 防抖
2. ~~睡眠定时缺"章末模式"~~ → ✅ 已实现（sleepTimerNextState 状态机）
3. ~~TXT 章节解析缺序章/楔子/Chapter X 格式~~ → ✅ 已实现（TxtParser 组合正则）
4. ~~换源后位置重置（业界建议按章节名匹配）~~ → ✅ 已实现（findChapterByName 纯函数）
5. 软件图标未更新（SVG 不支持，需手动用 DevEco 创建 PNG）
6. TTS 流畅度+锁屏通知栏改动待真机验证
7. 书源搜索返回空结果（书源 JS 规则过时，非 app bug）
8. ⚠️ SignHap keystore/JDK 版本不匹配 — 阻塞 run-tests.ps1，需修复签名配置
9. ⚠️ BookSourceEngine(371)/TTSManager(446)/BookSourceManager(262)/ChapterListPage(250)/MainPage(128) 超行数上限 — 待拆分

## 下一步优先级

1. ⏳ 真机验证 TTS 流畅度 + 锁屏通知栏
2. 🔴 更新书源（当前天悦小说 JS 规则过时，搜索返回空）
3. 🔴 搜索改流式合并 + 四级排序
4. 🔴 睡眠定时加章末模式
5. 🟡 换源按章节名匹配
6. 🟡 TXT 解析补序章/楔子格式
7. 🟢 软件图标设计

---

## 2026-08-02 文档体系重构（用户指令冻结开发）

### 待验证项（冻结前遗留）

#### J02 睡眠定时循环 — 代码已修复，未验证

- **commit**: `7f495be`
- **文件**: `entry/src/main/ets/pages/ReaderPage.ets` L759-766
- **bug**: `toggleSleepTimer()` 先调 `stopSleepTimer()` 把 `sleepMinutes` 重置为 0，再判断 `sleepMinutes === 0`，导致永远走第一个分支，卡在 30min
- **修复**: 用 `const prev = this.sleepMinutes` 在 stop 前捕获原值，if-chain 判断 `prev`
- **验证状态**: ⏳ 未在模拟器验证（用户指令冻结开发，先重构文档体系）
- **验证步骤**: 启动 TTS → 点击定时按钮 → 观察循环 30min→60min→90min→120min→本节后→定时

#### C03-C20 听书场景部分待验证

- 已验证: C01,C02,C04,C05,C07,C08,C09,C11,C14,C15,C16（11 项）
- 待验证: C03,C06,C10,C12,C13,C17,C18,C19,C20（9 项）
- 详见: `docs/usecases/M03-听书播放.md`

### 文档体系重构

- 用户指令: 先重构文档体系（用例/分析/设计），再恢复编码
- 旧 `docs/08-test-cases.md` 已迁移到 `docs/_legacy/`
- 新结构: `docs/usecases/` `docs/analysis/` `docs/design/` `docs/workflow/` `docs/reports/`
- 顶层 docs 文件保留为流程把控索引，细节渐进式补充到子目录

---

## 2026-08-02 四功能编码（OpenCode GLM-5.2 委托）

### 已完成

| 任务 | 新建文件 | 修改文件 | 新增测试 |
|------|----------|----------|----------|
| 搜索四级排序+进度 | SearchSort.ets | BookshelfView.ets | SearchSortTest 12项 |
| TXT章节解析扩展 | TxtParser.ets | LocalBookManager.ets | TxtParserTest 13项 |
| 睡眠定时章末模式 | — | ReadingFlow.ets, ReaderPage.ets | SleepTimerTest 7项 |
| 换源按章节名匹配 | — | SwitchSourceManager.ets, BookshelfManager.ets, ReaderPage.ets | SwitchSourceMatchTest 6项 |

### 纯函数提取

- `SearchSort.getMatchType()` + `sortResults()` — 四级排序（equal>tags>contains>other）
- `TxtParser.parseChapters()` — 组合正则（序章/楔子/Chapter X/卷X + 防误匹配）
- `ReadingFlow.sleepTimerNextState()` — 定时循环状态机（0→30→60→90→120→-1→0）
- `SwitchSourceManager.findChapterByName()` — 按章节名匹配索引

### Bug 修复

- 搜索排序只按 sourceCount → 四级排序
- TXT 解析缺序章/楔子 → 组合正则扩展
- J03 本节后缺 tts.clear() → 补充
- J03 一次性触发失效（stopSleepTimer 有 !== -1 守卫）→ 移除守卫
- 换源后位置重置 → findChapterByName 按名匹配
- 前序会话 Set 违规 → 改用数组
- 前序会话中文 tags 失效（[^\w] 对 CJK 无效）→ 改用 split token

### 编译验证

- main + ohosTest 均 BUILD SUCCESSFUL（0 错误）
- 签名通过（JAVA_HOME 修复为 DevEco JBR JDK 21）
- 测试: 145 项（原 108 + 新增 37）

### 代码审查（OpenCode 自审）— 已全部修复

- P0: BookshelfView.ets 430 行 → 379 行 ✅（提取 SearchResultsList 子组件）
- P1: 无问题（ArkTS 严格模式零违规、分层正确、测试调实际代码）
- P2: 全部修复 ✅（SwitchSourceManager 拆分、searchProgress 清空、纯函数 hilog、空 catch、模糊匹配去重）

### 待模拟器验证

1. ohosTest 150 项全绿（run-tests.ps1）— ⚠️ SignHap keystore 问题阻塞，CompileArkTS 已通过
2. 搜索四级排序 + 进度显示 + 流式合并（Promise.allSettled + 100ms 防抖）
3. TXT 序章/楔子解析
4. 睡眠定时循环 + 本节后一次性触发
5. 换源按名匹配（findChapterByName 已提取到 ChapterMatch.ets）
6. 缓存方向感知预加载 + LRU/命中率 hilog

### 环境修复

- `JAVA_HOME` 用户级环境变量从 `E:\soft\java`（Java 1.8）改为 `E:\soft\DevEco Studio\jbr`（JDK 21）

- 测试报告: `test-reports/2026-08-02-四功能编码.md`

---

## 2026-08-02 OpenCode 优化第二轮（5 任务）

### 任务 1: P0 — BookshelfView 拆分（430→379 行）

- **新建**: `pages/components/SearchResultsList.ets`（76 行）— 搜索结果列表子组件，含进度行 + 本地/书源分区 + 单项行
- **修改**: `BookshelfView.ets` — 提取搜索结果 UI 块 + SearchResultItem @Builder 到子组件，替换为 `<SearchResultsList />` 调用
- **行为不变**：纯 UI 拆分

### 任务 2: P2 — searchProgress 清空 + hilog + 空 catch

- **2a**: `searchProgress = '搜索完成'` 后 2s 延迟清空（`if (!this.searching)` 守卫防新搜索被误清）
- **2b**: 每 batch 完成后 hilog: `Searched %d/%d sources, %d results`
- **2c**: 补全空 catch — BookshelfView closeSync + LocalBookManager closeSync + LocalBookManager hasBook accessSync（举一反三）

### 任务 3: P2 — SwitchSourceManager 拆分（119→107 行）

- **新建**: `common/ChapterMatch.ets`（17 行）— `findChapterByName` 纯函数
- **修改**: SwitchSourceManager 移除 static findChapterByName + 清理 ChapterItem import
- **修改**: ReaderPage + Ability.test 更新 import 和调用

### 任务 4: 性能优化

- **4a 搜索流式合并**: `Promise.all` → `Promise.allSettled`；每源完成即合并 + 100ms 防抖刷新；移除死代码 `allItems`
- **4b 缓存优化**: ContentCache 加 LRU 淘汰 hilog + 缓存命中率 hilog；ReaderPage 预加载改方向感知（前方 5 章 + 后方 1 章）
- **4c 搜索去重**: 新增 `makeSearchKey()` — 去掉"全集/完结版/完整版/精校版/无删减/无错字"后缀后再比较

### 任务 5: 防护加强

- **5a 边界测试**: 4 项新增（1000 字关键词、makeSearchKey 后缀剥离/无后缀/空输入）
- **5b 异常处理**: BookSourceEngine 超时后清理 WebView 残留 iframe；fetchUrl 网络错误分类（timeout/dns/http/unknown）；TTSManager.speak 引擎未就绪时排队（pendingText）
- **5c 防回归**: switchSource 保留 lastChapterName 回归测试（J02 睡眠定时 + TXT"第一封信"已有测试跳过）

### 新增/修改文件清单

| 类型 | 文件 |
|------|------|
| 新建 | `pages/components/SearchResultsList.ets`、`common/ChapterMatch.ets` |
| 修改（main） | BookshelfView.ets、ReaderPage.ets、SwitchSourceManager.ets、ContentCache.ets、LocalBookManager.ets、BookSourceEngine.ets、TTSManager.ets、SearchSort.ets |
| 修改（test） | Ability.test.ets（+5 测试，1482→1521 行） |
| 修改（docs） | architecture-constraints.md、M05-换源.md、PROGRESS.md |

### 编译验证

- `CompileArkTS` (main): ✅ PASS
- `OhosTestCompileArkTS`: ✅ PASS
- `SignHap`: ❌ FAIL（keystore/JDK 版本不匹配 — 前序环境问题，非代码问题）
- `run-tests.ps1`: ⚠️ 被 SignHap 阻塞，需修复签名后运行

### 测试数量

- 前序: 145 项
- 本次新增: 5 项（edge_long_keyword、edge_makeSearchKey×3、regression_switch_source_keeps_lastChapterName）
- 当前: 150 项
