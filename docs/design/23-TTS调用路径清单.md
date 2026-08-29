# TTS调用路径清单

> 修改任何TTS播放逻辑时，必须检查以下所有路径是否一致。

## 所有调用speakChapter/speak/speakPreloaded的路径

| 路径 | 入口 | 需要pause+clear? | 当前状态 |
|------|------|------------------|----------|
| togglePlay恢复 | ReaderPageControls.togglePlay | 否（isPlaying=false） | ✅ 走speakChapter |
| togglePlay暂停 | ReaderPageControls.togglePlay | 是（pause） | ✅ |
| flipLeft同章翻页 | ReaderPage.flipLeft | 是（pause+clear+speakChapter） | ✅ v1.5.2修复 |
| flipLeft跨章翻页 | ReaderPage.flipLeft | 是（pause+clear） | ✅ v1.5.2修复 |
| flipRight同章翻页 | ReaderPage.flipRight | 是（pause+clear+speakChapter） | ✅ v1.5.2修复 |
| flipRight跨章翻页 | ReaderPage.flipRight | 是（pause+clear） | ✅ v1.5.2修复 |
| 跨页自动继续 | ReaderPage.handlePageComplete | 否（isPlaying=false） | ✅ 走speakPreloaded |
| loadContent完成 | ReaderPage.loadContent | 是（开头pause+clear） | ✅ |
| 锁屏中断恢复 | TTSManager.onStop | 否（重播当前chunk） | ✅ v1.5.1修复 |
| audioInterrupt RESUME | AudioInterruptHandler | 否（走resume） | ✅ 走resume |

## 修改TTS时的检查清单

1. grep所有调用speak/speakChapter/speakPreloaded的路径
2. 确认每条路径的pause+clear状态
3. 确认isPlaying状态在调用前是false
4. 确认wasInterrupted/isUserPaused标记正确
5. 翻页路径必须pause+clear+speakChapter
6. 恢复路径必须从当前页第一段开始

## 历史问题记录

| 日期 | 问题 | 根因 | 修复版本 |
|------|------|------|----------|
| 2026-08-28 | MultiTTS选择不了 | @Builder参数不响应@State | v1.3.4 内联Button |
| 2026-08-28 | MultiTTS切换死循环 | selectTtsEngine调recreateEngine | v1.3.4 删recreateEngine |
| 2026-08-28 | speak被反复调用60+次 | isPlaying guard没生效 | v1.3.4 加isPlaying guard |
| 2026-08-28 | MultiTTS失败后跳段翻页 | onError自动currentChunkIndex++ | v1.3.4 失败只停住报错 |
| 2026-08-30 | 段落间停顿感 | 50ms+100ms人为等待+timer异步延迟 | v1.4.5-1.4.6 去掉等待和timer |
| 2026-08-30 | 暂停后恢复位置不对 | resume()从上次段落继续 | v1.4.9 走speakChapterPage |
| 2026-08-30 | 锁屏后跳段 | onComplete/onStop时序不确定 | v1.5.0 状态机wasInterrupted |
| 2026-08-30 | 锁屏onComplete跳段 | onBackground后onComplete先到 | v1.5.1 markInterrupted |
| 2026-08-30 | 手动翻页不读新页 | flipLeft/flipRight没pause+clear | v1.5.2 加pause+clear |
