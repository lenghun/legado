# Task Plan — 跨章节翻页TTS停住修复

> 创建时间: 2026-08-27
> 版本: v1.3.3
> 状态: ✅ 已完成

## 目标

修复跨章节翻页时 TTS 播放停住不恢复的 bug。

## 根因分析

`ReaderPage.loadContent()` 内部调用 `tts.pause()` + `tts.clear()`，通过状态回调将 `isPlaying` 重置为 `false`。翻页完成后的 `.then()` 回调检查 `this.isPlaying` 时已经是 `false`，导致 `speakChapter()` 从未被调用。

## 修复方案

1. **wasPlaying 捕获**: 在 `flipLeft()` / `flipRight()` 调用 `loadContent()` 之前，用 `const wasPlaying = this.isPlaying` 捕获播放状态
2. **FlipTtsResume.ets 纯函数提取**: 将翻页决策逻辑提取为纯函数 `computeFlipRight()` / `computeFlipLeft()` / `resolvePrevChapterPage()`，返回 `FlipDecision` 接口（含 `shouldResumeTts` 字段）
3. **UT 覆盖**: 20 个单元测试覆盖所有分支（同章翻页、跨章翻页、首尾章边界、TTS恢复/不恢复）

## Phase 1: 代码修复 ✅
- 新增 `entry/src/main/ets/common/FlipTtsResume.ets`（104行）
- 修改 `entry/src/main/ets/pages/ReaderPage.ets` flipLeft/flipRight（wasPlaying 捕获）
- 新增 20 个 UT in `Ability.test.ets`（FlipTtsResumeTest describe block）

## Phase 2: 文档门控 ✅
- 更新 PROGRESS.md 追加本次修复记录
- 更新 docs/usecases/M02-阅读翻页.md B28 用例（补充 TTS 恢复验证）
- 更新 docs/analysis/02-架构约束.md 行数表（新增 FlipTtsResume.ets）

## Phase 3: 风格审核 ✅
- FlipTtsResume.ets 无硬编码颜色/fontSize
- ReaderPage.ets wasPlaying 代码符合 StyleSpec
- 无未使用 import

## Phase 4: 发布流程 ✅
- build.ps1 -Mode hap 编译通过
- rca-check.py 全 PASS
- git push 完成

## Next Step

全部完成。

## Errors Encountered

| Error | Attempt | Resolution |
|-------|---------|------------|
| 任务描述说"22个UT"但实际为20个 | 1 | 以实际代码为准，记录偏差 |
