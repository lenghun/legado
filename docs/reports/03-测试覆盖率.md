# 测试覆盖率报告

> 最后更新: 2026-08-03
> **注**：以下明细表截至 2026-08-02（108 项基线）。当前 267 项的完整套件清单见 `PROGRESS.md`。

## 总览

| 类型       | 数量    | 运行方式                  |
| -------- | ----- | --------------------- |
| ohosTest | 267 项 | run-tests.ps1（模拟器/真机） |
| SelfTest | 61 项  | 设置页"自测"按钮（设备端）        |

## ohosTest 分层（267 项，明细见 PROGRESS.md）

| 层      | 套件                        | 项数  | 覆盖                    |
| ------ | ------------------------- | --- | --------------------- |
| L1 单函数 | StorageTest               | 3   | 文件读写/preferences      |
| L1 单函数 | ContentCacheTest          | 6   | 缓存/LRU/flush          |
| L1 单函数 | BookshelfManagerTest      | 5   | 增删/多源/位置/换源           |
| L1 单函数 | TTSManagerTest            | 6   | splitText/clamp/clear |
| L1 单函数 | LocalBookManagerTest      | 5   | 解析/越界                 |
| L1 单函数 | BookSourceManagerTest     | 5   | 解析/去重/开关              |
| L1 单函数 | TTSStateMachineTest       | 12  | 每段一chunk/空行/trim      |
| L1 单函数 | ReaderPageLogicTest       | 5   | paginate页面填充/跨页       |
| L2 流程  | ReadingFlowTest           | 5   | 章节→分页→TTS链路           |
| L3 端到端 | EndToEndFlowTest          | 7   | 搜索→书架→TTS→翻页          |
| L4 IO  | IOFlowTest                | 12  | 文件/缓存/书源IO            |
| L4 回调  | TTSCallbackTest           | 5   | onComplete决策          |
| L4 回调  | PageTransitionTest        | 3   | 翻页/切章/读完              |
| L4 回调  | AVSessionFlowTest         | 5   | stop同步/metadata       |
| L4 引擎  | BookSourceEngineTest      | 5   | bridge解析/空结果          |
| L4 导入  | SourceImportTest          | 4   | 集合/单源/去重              |
| L4 导入  | LocalBookImportTest       | 5   | 章节解析/混合格式             |
| L4 看护组 | CollectionImportGuardTest | 7   | 防合集bug复发              |
| L4 看护组 | AVSessionStopSyncTest     | 3   | stop状态同步              |

## SelfTest（61项，设备端手动触发）

| 模块                | 用例数 | 覆盖                                |
| ----------------- | --- | --------------------------------- |
| BookSourceManager | 9   | 解析/去重/开关                          |
| BookshelfManager  | 12  | 增删/多源/位置/换源                       |
| ContentCache      | 6   | 存取/LRU/清空                         |
| TTSManager        | 13  | splitText/clamp/clear             |
| LocalBookManager  | 8   | 解析/存取/越界                          |
| BookSource补充      | 7   | getSourceCode/getSources          |
| 回归测试              | 6   | makeBookKey/position/switchSource |

## 纯函数提取（可测试）

| 文件                | 函数                        | 从哪里提取                         |
| ----------------- | ------------------------- | ----------------------------- |
| Pagination.ets    | paginate()                | ReaderPage.buildPages         |
| ReadingFlow.ets   | shouldAdvanceOnComplete() | TTSManager.onComplete         |
| ReadingFlow.ets   | getNextReadingTarget()    | ReaderPage.handlePageComplete |
| AVSessionFlow.ets | stopButtonAction()        | AVSessionManager.stop回调       |
| AVSessionFlow.ets | shouldUpdateMetadata()    | ReaderPage.loadContent        |
| AVSessionFlow.ets | shouldStopBackground()    | AVSessionManager.setPlaying   |
| AVSessionFlow.ets | shouldRollbackToPause()   | AVSessionManager.setPlaying   |
