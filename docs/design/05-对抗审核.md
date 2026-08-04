# 07 — 对抗式审核报告

> 对 6 个设计文档 + 1 个约束文档修正的对抗式审核。
> 审核维度：一致性 / 完整性 / 矛盾 / 可执行性 / 错题防护。

---

## 一、新建文档清单

| 文档                        | 路径                                           | 行数   | 核心内容                                                                                                                                      |
| ------------------------- | -------------------------------------------- | ---- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| 01-architecture.md        | docs/design/                                 | ~150 | C2 容器 + C3 组件视图，4 层职责，通信机制（bridge:// + AudioRenderer PCM），初始化顺序，业界参考                                                                      |
| 02-interface-contracts.md | docs/design/                                 | ~280 | 所有 Manager 公开方法签名 + 12 个纯函数签名 + ReaderPage 关键方法，从 codegraph 提取非编造                                                                         |
| 03-data-flow.md           | docs/design/                                 | ~180 | 7 条核心流程：搜索/导入/阅读/TTS/换源/AVSession/页码保存，每步标注调用链                                                                                            |
| 04-state-machines.md      | docs/design/                                 | ~150 | 4 个状态机：TTS（idle/speaking/waiting_advance/chapterComplete）/ReaderPage/search/sleep timer                                                   |
| 05-algorithms.md          | docs/design/                                 | ~180 | 10 个算法：paginate/sortResults/makeSearchKey/parseChapters/splitTextIntoChunks/estimatePcmDurationMs/LRU/preload/findChapterByName/bridge 解析 |
| 06-tts-design.md          | docs/design/                                 | ~200 | TTS 引擎回调语义、playType:0 选择理由、onComplete 单触发模式、AudioRenderer 状态机、pause 用 stop 理由、ENGINE_RECOVERY_MS、chunk 时序图、错题 #7 对应表                      |
| **约束修正**                  | docs/analysis/02-architecture-constraints.md | 第七节  | 修正 onComplete 双触发→单触发描述，对齐 playType:0 实际实现                                                                                                |

---

## 二、审核发现

### 2.1 一致性（设计与代码）

| 项                      | 结果  | 证据                                                |
| ---------------------- | --- | ------------------------------------------------- |
| 01-architecture 文件清单   | ✅   | 与 glob 结果 23 common + 9 pages 一致                  |
| 02-interface 签名        | ✅   | 全部从 codegraph 提取，逐个核对                             |
| 03-data-flow 流程        | ✅   | 调用链与 codegraph call path 一致                       |
| 04-state-machines 状态转换 | ✅   | 与 TTSManager.onComplete/onChunkComplete 源码一致      |
| 05-algorithms 算法逻辑     | ✅   | 与 Pagination/SearchSort/TTSChunker/TxtParser 源码一致 |
| 06-tts-design 回调语义     | ✅   | 与 TTSManager.ets:87-104 onComplete 实现一致           |

### 2.2 🔴 已修正：约束文档过时

**发现**：`docs/analysis/02-architecture-constraints.md` 第七节描述 TTS 回调模型为：

- `onComplete` 第一次 = 合成完成 → 忽略
- `onComplete` 第二次 = 播放完成 → 推进

**实际代码**（TTSManager.ets:87-104）：

- `playType: 0`（仅合成，不内部播放）
- `onComplete` **仅触发一次** = 合成完成
- 估算播放时长 `estimatePcmDurationMs(pcmBytesWritten)` + `setTimeout(durationMs)` 推进
- 兜底：`handleAudioStateChange(STATE_STOPPED)` 100ms 后推进

**修正**：已更新约束文档第七节，对齐 playType:0 实际实现，并引用 `06-tts-design.md` 作为权威来源。

### 2.3 🟡 发现：6 个纯函数是死代码

**发现**：以下纯函数在 `ReadingFlow.ets` / `AVSessionFlow.ets` 中定义并导出，但**从未被生产代码或测试调用**（grep 全工作区无匹配）：

| 函数                          | 文件                | 应调用方                          | 实际状态                                  |
| --------------------------- | ----------------- | ----------------------------- | ------------------------------------- |
| `shouldAdvanceOnComplete()` | ReadingFlow.ets   | TTSManager.onComplete         | ❌ 死代码（onComplete 内联逻辑）                |
| `getNextReadingTarget()`    | ReadingFlow.ets   | ReaderPage.handlePageComplete | ❌ 死代码（handlePageComplete 内联逻辑）        |
| `shouldStopBackground()`    | AVSessionFlow.ets | AVSessionManager.setPlaying   | ❌ 死代码（永远返回 false，内联）                  |
| `shouldRollbackToPause()`   | AVSessionFlow.ets | AVSessionManager.setPlaying   | ❌ 死代码（内联 `isPlaying && !isBgRunning`） |
| `stopButtonAction()`        | AVSessionFlow.ets | AVSessionManager.stop 回调      | ❌ 死代码（内联 if-else）                     |
| `shouldUpdateMetadata()`    | AVSessionFlow.ets | ReaderPage.loadContent        | ❌ 死代码（永远返回 true，内联）                   |

**对比**：以下纯函数**已被实际调用**（grep 确认）：

| 函数                                               | 文件                    | 调用位置                                |
| ------------------------------------------------ | --------------------- | ----------------------------------- |
| `sleepTimerNextState()`                          | ReadingFlow.ets       | ReaderPage.ets:771 ✅                |
| `findChapterByName()`                            | ChapterMatch.ets      | ReaderPage.ets:758 ✅                |
| `paginate()`                                     | Pagination.ets        | ReaderPage.buildPages ✅             |
| `splitTextIntoChunks()`                          | TTSChunker.ets        | TTSManager.speak ✅                  |
| `sortResults()` / `makeSearchKey()`              | SearchSort.ets        | BookshelfView.doSearch ✅            |
| `classifyBridgeUrl()` 等                          | BridgeProtocol.ets    | BookSourceEngine.handleUrl ✅        |
| `parseSourceCode()`                              | SourceParser.ets      | BookSourceManager.parseSourceCode ✅ |
| `verifyAndLoadChapters()`                        | ChapterLoader.ets     | ChapterListLoader ✅                 |
| `loadChapterListWithFallback()` 等                | ChapterListLoader.ets | ReaderPage/ChapterListPage ✅        |
| `estimatePcmDurationMs()` / `buildSpeakParams()` | TTSChunker.ets        | TTSManager ✅                        |
| `createAudiobookRenderer()`                      | TTSAudioHelper.ets    | TTSManager.init ✅                   |
| `parseChapters()`                                | TxtParser.ets         | LocalBookManager ✅                  |

**影响**：

- 02-architecture-constraints.md 第十二节将这些列为"已提取的纯函数"，暗示已使用
- 02-interface-contracts.md 准确列出了签名（无误导）
- ReadingFlow.ets 中 `shouldAdvanceOnComplete` 的注释仍然说"onComplete fires twice"（过时）

**建议**（不在本次范围，记录待后续处理）：

1. 删除 6 个死代码函数，或
2. 将生产代码中的内联逻辑改为调用这些纯函数（实现原始的"可测试"目标）

### 2.4 完整性（遗漏检查）

| 项                                    | 结果   | 说明                                                                          |
| ------------------------------------ | ---- | --------------------------------------------------------------------------- |
| SelfTest.ets (525 行)                 | ✅ 跳过 | 测试代码，设计文档不需覆盖实现                                                             |
| SourceView/SettingsView UI 方法        | ✅ 跳过 | UI 事件处理，非公开 API                                                             |
| AlertDialogHelper.ets                | ✅ 跳过 | UI 辅助，非核心逻辑                                                                 |
| pages/components/*                   | ✅ 覆盖 | 01-architecture.md 文件表列出                                                    |
| BookSourceManager.fetchUrl (private) | ⚠️   | 与 BookSourceEngine.fetchUrl 是独立私有副本（不同 header 处理），02 已在 BookSourceEngine 覆盖 |
| TTSManager.shutdown()                | ✅    | 02-interface-contracts 列出，06-tts-design 已知限制提及                              |

### 2.5 矛盾检查（跨文档）

| 文档对                                              | 矛盾项             | 状态                                |
| ------------------------------------------------ | --------------- | --------------------------------- |
| 06-tts-design vs 02-architecture-constraints 第七节 | onComplete 触发次数 | ✅ 已修正（约束文档对齐 playType:0）          |
| 04-state-machines vs 06-tts-design               | TTS 状态机描述       | ✅ 一致（均为 playType:0 单触发 + 估算 + 兜底） |
| 03-data-flow TTS 流程 vs 06-tts-design             | chunk 推进时序      | ✅ 一致                              |
| 02-interface-contracts vs 01-architecture        | 文件清单            | ✅ 一致                              |
| 05-algorithms vs 02-interface-contracts          | 纯函数签名           | ✅ 一致                              |

### 2.6 可执行性

| 文档                     | 可照着写代码？ | 理由                       |
| ---------------------- | ------- | ------------------------ |
| 01-architecture        | ✅       | 文件清单 + 分层规则 + 通信机制完整     |
| 02-interface-contracts | ✅       | 每个方法签名/参数/返回/副作用明确       |
| 03-data-flow           | ✅       | 每步调用链完整，含错误分支            |
| 04-state-machines      | ✅       | 状态转换表 + 守卫 + 关键标志        |
| 05-algorithms          | ✅       | 伪代码 + 复杂度 + 边界 + 修正历史    |
| 06-tts-design          | ✅       | 回调语义 + 时序图 + 参数构建 + 已知限制 |

### 2.7 错题本防护检查

| 错题                               | 防护位置                                                                  | 状态         |
| -------------------------------- | --------------------------------------------------------------------- | ---------- |
| #1 stop→speak 时序                 | 06-tts-design 第六节 ENGINE_RECOVERY_MS + 04 TTS 状态机守卫                   | ✅          |
| #2 不运行测试就声称完成                    | docs/workflow/01-workflow.md（已有）                                      | ✅ 不在设计文档范围 |
| #3 ForEach 需要 @State             | 03-data-flow 搜索流程（batch 重新赋值）                                         | ✅          |
| #4 fileIo API 不兼容 picker URI     | 02-interface-contracts Storage.getFile（openSync+readSync+TextDecoder） | ✅          |
| #5 状态栏高度硬编码                      | 01-architecture 初始化步骤 6（window.getLastWindow）                         | ✅          |
| #6 ContentCache 大数据存 preferences | 02-interface-contracts ContentCache（putFile + 防抖）                     | ✅          |
| #7 TTS 声音与高亮不同步                  | 06-tts-design 全文 + 第十二节对应表                                            | ✅          |
| #8 子组件依赖父组件异步加载                  | 01-architecture 第五节初始化顺序约束                                            | ✅          |
| #9 阅读页码丢失                        | 03-data-flow 第七节页码保存流程                                                | ✅          |

---

## 三、迭代修正结果

| 轮次  | 发现                                                 | 修正                                            | 验证             |
| --- | -------------------------------------------------- | --------------------------------------------- | -------------- |
| 1   | 02-architecture-constraints 第七节 onComplete 双触发描述过时 | 更新为 playType:0 单触发 + 估算 + 兜底，引用 06-tts-design | grep 确认无其他过时引用 |
| 1   | 6 个纯函数死代码                                          | 记录在审核报告，未删除（不在本次范围）                           | grep 全工作区确认无调用 |
| 1   | ReadingFlow.ets shouldAdvanceOnComplete 注释过时       | 记录在审核报告，未修改（不在本次范围）                           | —              |

**结论**：6 个设计文档与代码 1:1 对应，无矛盾（已修正约束文档），可执行。发现的死代码和过时注释为后续清理项，不影响设计文档准确性。
