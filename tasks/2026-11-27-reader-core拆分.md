# reader-core 拆分报告（2026-11-27）

## 目标

把阅读域从 entry 与 playback-core 独立出来：阅读纯逻辑不再和 TTS/AVSession 混在一个包里。

## 迁移内容

新增 `modules/reader-core` HAR：

- `Pagination.ets`（从 playback-core 移入）
- `ReadingFlow.ets`（从 playback-core 移入）
- `ReaderLayoutFlow.ets`（从 ReaderPageHelper 抽出的纯排版：前进宽度、行高、字号、布局、锚点）

entry 保留：
- `ReaderPage`：UI 与事件编排
- `ReaderPageHelper`：display 读取、TTS/AVSession/章节预读等设备编排
- `ReaderPageControls` / `ReaderControls`：UI 中间层

`StyleSpec` 的字号常量改为从 reader-core re-export，避免 UI 组件大面积改 import。
`ReaderPageHelper` 从 178 行降到 **93 行**，不再持有排版算法。

## 边界

- reader-core 不依赖 entry、TTS、AVSession、UI。
- depcruise 新增 `reader-core-no-business-deps`（error）。
- reader-core `Index.ets` 显式导出，不使用 `export *`；`moduleboundaries.test.mjs` 已把 reader-core 纳入检查。

## 验证

- node UT：**771 PASS / 0 FAIL**
- depcruise：**100 modules / 145 dependencies / 0 violations**
- `build.ps1 -Mode hap`：端到端签名成功，HAP **1,810.6 KB**
- `bash scripts/ci.sh`：**ALL GREEN**（含 CompileArkTS）
- 行数对账：**105 个 .ets / 14684 行**

## 远端确认

- 提交 `03a9dfd` 已推送 `origin/master`；`workflow_dispatch`（reason=`reader-core`）→ run `d9f39d7d`：**12 个 step 全部 COMPLETED**。

## 未验证

- 真机阅读页冒烟与视觉复核（手机离线）：分页/小字号空白改善仍只有离线 UT，没有真机截图。
- 设备 UT 857 的 import 已改到 reader-core，但本轮没有重跑设备 UT。

## 回滚

按提交 `git revert` 本轮回退；回退只涉及模块归属与 import，不涉及阅读/播放语义变化。
