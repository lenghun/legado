# 打磨进度记录

> **[已冻结 2026-09-27]** 本文件为v1.3.x时代进度日志，不再更新。当前进度看 git log + openspec/changes/。


## Session 1 — 2026-08-21

### Phase 1: 文件名乱码 + 书源导入回归验证

**lifecycle-hooks 会话开始检查:**
- 代码文件: 57 .ets | 文档文件: 69 .md → ✅ 文档覆盖良好
- 版本号: v1.3.3 (app.json5) → ✅
- Git状态: clean → ✅
- RCA: 38/38 PASS → ✅
- 测试: 938 UT in Ability.test.ets

**grill-me 追问检查:**
- GBK/UTF-8: extractBookNameFromUri_chineseFilename_decoded ✅
- BOM: extractBookNameFromUri_bomEncodedFilename_decoded ✅ (新增覆盖)
- 特殊字符: ADV_putFile_chineseAndEmoji_decodedCorrectly ✅
- 空文件: extractBookNameFromUri_emptyUri_returnsUnknown ✅
- 超长文件名: extractBookNameFromUri_extraLongChineseFilename_decoded ✅ (新增覆盖)
- 9个文件名UT确认: extractBookNameFromUri_*系列 (9个)

**TDD检查:**
- 7个文件名UT: extractBookNameFromUri_* (7个) ✅
- 书源解析UT: parseSourceCode_*系列, guard_parseSourceCode*, ADV_parseSourceCode_* ✅
- 总计938个UT ✅

## Session 1 续 — 全方位梳理+对抗式诊断+文档补全

### 第一步: 功能×用例×UT矩阵
- 源文件: 50个.ets (39 common/ + 1 entryability/ + 6 pages/ + 4 components/)
- 用例模块: 10个 (M01-M10), 128项用例, 45已验证/83待验证 (35%)
- UT: 926个 (73个describe块), 纯函数UT覆盖率100%
- 对抗式UT: ~280个 (38%), 端到端UT: ~60个 (8%), 回归UT: ~70个 (9%)
- 输出: `docs/reports/04-功能用例UT矩阵.md`

### 第二步: 20轮对抗式诊断
- R1-R3 书架管理: 0问题 ✅
- R4-R6 书源管理: 2问题 (P2缺口-01 F07批量编辑, P3缺口-02 F09二维码)
- R7-R9 阅读翻页: 0问题 ✅
- R10-R12 听书播放: 0问题 ✅
- R13-R15 设置缓存: 2问题 (P3限制-01 clearBook限制, P3缺口-03 版本号)
- R16-R18 异常边界: 2问题 (P2缺口-04 I03防抖, P2缺口-05 I04防抖)
- R19-R20 发布流程: 2问题 (P4风格-01/02)
- **汇总: 8个问题, 无P0/P1严重问题**
- 输出: `docs/reports/05-对抗式诊断报告-20轮.md`

### 第三步: 文档补全
- 新增: `docs/reports/04-功能用例UT矩阵.md`
- 新增: `docs/reports/05-对抗式诊断报告-20轮.md`
- 更新: `docs/README.md` 索引
- 更新: `PROGRESS.md`

## Session 2 — 2026-08-27

### 跨章节翻页TTS停住修复

**问题描述**: 用户在朗读状态下翻页跨章节时，TTS 播放停住不恢复。

**根因**: `loadContent()` 内部调用 `tts.pause()` + `tts.clear()`，通过状态回调将 `isPlaying` 重置为 `false`。翻页完成后 `.then()` 回调检查 `this.isPlaying` 时已经是 `false`，导致 `speakChapter()` 从未被调用。

**修复**:
1. `flipLeft()` / `flipRight()` 在调用 `loadContent()` 之前用 `const wasPlaying = this.isPlaying` 捕获播放状态
2. 新增 `FlipTtsResume.ets` 纯函数（`computeFlipRight` / `computeFlipLeft` / `resolvePrevChapterPage`），返回 `FlipDecision` 接口含 `shouldResumeTts` 字段
3. 20 个 UT 覆盖所有分支（同章翻页、跨章翻页、首尾章边界、TTS 恢复/不恢复）

**文件变更**:
- 新增 `entry/src/main/ets/common/FlipTtsResume.ets`（104行）
- 修改 `entry/src/main/ets/pages/ReaderPage.ets` flipLeft/flipRight
- 新增 20 个 UT（FlipTtsResumeTest describe block）

**测试**: 876→896 UT（+20），RCA 38/38 PASS

## v1.3.4 (2026-08-28)

### Bug修复
1. **章节切割不完整** — 23MB本地书籍只切出79章，实际333+章。正则增强匹配"大雄的性事上/下卷第XXX章"格式+垃圾行清理+尾部目录列表检测+状态机切割
2. **本地书籍卡死** — 23MB整本JSON改为按章存储，选章节只读一章（几十KB）
3. **MultiTTS引擎切换不响应** — @Builder参数是值传递不响应@State重渲染，改为内联Button直接读this.ttsEngineType
4. **recreateEngine死循环** — 删除selectTtsEngine里的recreateEngine调用，切换只保存状态不recreate
5. **MultiTTS连接失败自动切回** — 改为只提示用户不自动切回，保持用户选择
6. **MultiTTS URL** — 127.0.0.1改为localhost + 添加network_config.json允许cleartext HTTP
7. **clear死循环** — TTSManager.clear加防护：chunks已空时return
8. **AudioInterruptHandler DUCK/UNDUCK** — hintType 4/5未处理，加break
9. **阅读页目录按钮丢失** — 恢复目录按钮，首次进入不空白
10. **按钮高度** — 48→40
11. **UI设计规范v2.0** — 无色块+极淡分割线+统一按钮+悬浮菜单+全App统一

### 技术要点
- ArkTS @Builder参数是值传递，@State变化后@Builder不会自动重渲染 → 改用内联组件
- ArkTS Circle组件在Stack里会拦截点击事件 → 用Button包裹
- 本地书籍按章存储：index.json(章节名) + chapter_{idx}.txt(单章内容)
- 章节切割状态机：逐行处理，区分标题行/垃圾行/正文行/结束标记行
