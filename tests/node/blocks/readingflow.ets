import { shouldStopBackground, shouldRollbackToPause, stopButtonAction, shouldUpdateMetadata, shouldIgnoreStopEvent } from '../../../entry/src/main/ets/common/AVSessionFlow';
import { decideEmptyChapterAction, MAX_EMPTY_SKIP } from '../../../entry/src/main/ets/common/ReadingFlow';
import { findChapterHeadings, parseChapters } from '../../../entry/src/main/ets/common/TxtParser';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('AVSessionFlowTest', () => {
    // Test the lockscreen notification fix: pause should NOT stop background
    it('avsession_pauseDoesNotStopBackground', 0, () => {
      // The fix: setPlaying(false) should not call stopBackground
      // This keeps notification bar alive during pause (like music apps)
      expect(false).assertEqual(shouldStopBackground(false));
    });

    it('avsession_playDoesNotStopBackground', 0, () => {
      expect(false).assertEqual(shouldStopBackground(true));
    });

    it('avsession_rollbackOnBgStartFail', 0, () => {
      // When playing but background start failed → rollback to pause
      expect(true).assertEqual(shouldRollbackToPause(true, false));
    });

    it('avsession_noRollbackOnBgStartSuccess', 0, () => {
      expect(false).assertEqual(shouldRollbackToPause(true, true));
    });

    it('avsession_noRollbackOnPause', 0, () => {
      // Not playing → no rollback needed regardless of bg state
      expect(false).assertEqual(shouldRollbackToPause(false, false));
      expect(false).assertEqual(shouldRollbackToPause(false, true));
    });

    // ADV: 对抗式测试 — 期望值来自 §8 架构约束 rule 5/6
    it('ADV_avsession_stopButtonAction_playing_returnsPause', 0, () => {
      // §8 rule 6: stop 回调必须同步 setPlaying() — 播放中按停止 → 暂停。
      expect('pause').assertEqual(stopButtonAction(true));
    });

    it('ADV_avsession_stopButtonAction_paused_returnsResume', 0, () => {
      // §8 rule 6: 暂停中按停止 → 恢复。
      expect('resume').assertEqual(stopButtonAction(false));
    });

    it('ADV_avsession_shouldUpdateMetadata_alwaysTrue', 0, () => {
      // §8 rule 5: 章节切换后必须调 updateAVSession() — 元数据始终更新。
      expect(true).assertEqual(shouldUpdateMetadata(true));
      expect(true).assertEqual(shouldUpdateMetadata(false));
    });

    // === AVSession stop 事件防抖测试 ===
    // BUG: TTS 自然完成时 onComplete(type=1) 后 17ms 触发 AVSession stop 事件，
    //   导致 setPlaying(PAUSE) → 清除 pendingCompleteTimer → engine.stop() → 朗读无声。
    // 修复: 如果刚发生过 onComplete（3秒内），忽略 stop 事件（系统自然结束信号，非用户操作）。

    it('avsession_stopEvent_ignoredWhenOnCompleteJustFired', 0, () => {
      // TTS 刚完成（17ms 前）→ stop 事件应被忽略（防抖窗口内）
      const onCompleteTime = Date.now() - 17;
      const stopTime = Date.now();
      expect(true).assertEqual(shouldIgnoreStopEvent(onCompleteTime, stopTime));
    });

    it('avsession_stopEvent_ignoredWithin3SecondWindow', 0, () => {
      // 3 秒窗口内均应忽略
      const onCompleteTime = Date.now() - 2999;
      const stopTime = Date.now();
      expect(true).assertEqual(shouldIgnoreStopEvent(onCompleteTime, stopTime));
    });

    it('avsession_stopEvent_processedAfter3SecondWindow', 0, () => {
      // 超过 3 秒 → 用户操作，正常处理
      const onCompleteTime = Date.now() - 3001;
      const stopTime = Date.now();
      expect(false).assertEqual(shouldIgnoreStopEvent(onCompleteTime, stopTime));
    });

    it('avsession_stopEvent_processedWhenNoRecentComplete', 0, () => {
      // 没有最近的 onComplete（onCompleteTime = 0 表示从未完成）→ 正常处理
      const stopTime = Date.now();
      expect(false).assertEqual(shouldIgnoreStopEvent(0, stopTime));
    });

    it('avsession_stopEvent_processedForUserManualStop', 0, () => {
      // 用户手动暂停/停止：onComplete 很久以前（或不存在），正常处理
      const onCompleteTime = Date.now() - 10000; // 10 秒前
      const stopTime = Date.now();
      expect(false).assertEqual(shouldIgnoreStopEvent(onCompleteTime, stopTime));
    });

    it('avsession_stopEvent_atExact3SecondBoundary_processed', 0, () => {
      // 恰好 3 秒 = 边界外，正常处理（>3000ms 才忽略窗口外）
      const onCompleteTime = Date.now() - 3000;
      const stopTime = Date.now();
      expect(false).assertEqual(shouldIgnoreStopEvent(onCompleteTime, stopTime));
    });
  });

import { stopButtonAction, shouldUpdateMetadata } from '../../../entry/src/main/ets/common/AVSessionFlow';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('AVSessionStopSyncTest', () => {
    // Regression: stop callback must sync playback state
    it('stop_playing_returns_pause', 0, () => {
      expect('pause').assertEqual(stopButtonAction(true));
    });

    it('stop_paused_returns_resume', 0, () => {
      expect('resume').assertEqual(stopButtonAction(false));
    });

    it('metadata_always_updated_regardless_of_autoContinue', 0, () => {
      expect(true).assertEqual(shouldUpdateMetadata(true));
      expect(true).assertEqual(shouldUpdateMetadata(false));
    });

    // ADV: 对抗式测试 — 期望值来自 §8 架构约束 rule 5/6
    it('ADV_stop_action_playing_and_paused_are_distinct', 0, () => {
      // §8 rule 6: stopButtonAction 应返回不同值 — 播放中→'pause'，暂停中→'resume'。
      const playingAction = stopButtonAction(true);
      const pausedAction = stopButtonAction(false);
      expect(false).assertEqual(playingAction === pausedAction); // must be distinct
      expect('pause').assertEqual(playingAction);
      expect('resume').assertEqual(pausedAction);
    });

    it('ADV_stop_action_never_returns_stop', 0, () => {
      // §8 rule 6: stop 回调不能返回 'stop'（那会真正停止播放，丢失通知栏）。
      // 应返回 'pause' 或 'resume'（保持通知栏存活）。
      const playingResult: string = stopButtonAction(true);
      const pausedResult: string = stopButtonAction(false);
      expect(false).assertEqual(playingResult === 'stop');
      expect(false).assertEqual(pausedResult === 'stop');
    });

    it('ADV_metadata_update_never_returns_false', 0, () => {
      // §8 rule 5: shouldUpdateMetadata 应始终返回 true（无论是否自动连读）。
      expect(true).assertEqual(shouldUpdateMetadata(true));
      expect(true).assertEqual(shouldUpdateMetadata(false));
    });
  });

import { sleepTimerNextState } from '../../../entry/src/main/ets/common/ReadingFlow';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('SleepTimerTest', () => {
    // 定时循环状态机（J02 回归：曾因 stopSleepTimer 先重置导致 if-chain 失效）
    it('cycle_off_to_30', 0, () => {
      expect(30).assertEqual(sleepTimerNextState(0));
    });

    it('cycle_30_to_60', 0, () => {
      expect(60).assertEqual(sleepTimerNextState(30));
    });

    it('cycle_60_to_90', 0, () => {
      expect(90).assertEqual(sleepTimerNextState(60));
    });

    it('cycle_90_to_120', 0, () => {
      expect(120).assertEqual(sleepTimerNextState(90));
    });

    it('cycle_120_to_chapter_end', 0, () => {
      expect(-1).assertEqual(sleepTimerNextState(120));
    });

    it('cycle_chapter_end_to_off', 0, () => {
      // 一次性：本节后(-1) 触发后回到关(0)，恢复播放不会再次自动停止
      expect(0).assertEqual(sleepTimerNextState(-1));
    });

    it('cycle_full_loop', 0, () => {
      // 完整循环：0→30→60→90→120→-1→0
      let state = 0;
      state = sleepTimerNextState(state);
      expect(30).assertEqual(state);
      state = sleepTimerNextState(state);
      expect(60).assertEqual(state);
      state = sleepTimerNextState(state);
      expect(90).assertEqual(state);
      state = sleepTimerNextState(state);
      expect(120).assertEqual(state);
      state = sleepTimerNextState(state);
      expect(-1).assertEqual(state);
      state = sleepTimerNextState(state);
      expect(0).assertEqual(state);
    });
  });

import { computeFlipRight, computeFlipLeft, resolvePrevChapterPage } from '../../../entry/src/main/ets/common/FlipTtsResume';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('FlipTtsResumeTest', () => {
    // === computeFlipRight ===

    it('flipRight_sameChapter_advancesPage', 0, () => {
      const d = computeFlipRight(2, 5, 1, 10, true);
      expect(false).assertEqual(d.crossChapter);
      expect(3).assertEqual(d.targetPage);
      expect(1).assertEqual(d.targetChapterIdx);
    });

    it('flipRight_sameChapter_resumesTts_ifPlaying', 0, () => {
      const d = computeFlipRight(0, 5, 0, 10, true);
      expect(true).assertEqual(d.shouldResumeTts);
    });

    it('flipRight_sameChapter_doesNotResume_ifNotPlaying', 0, () => {
      const d = computeFlipRight(0, 5, 0, 10, false);
      expect(false).assertEqual(d.shouldResumeTts);
    });

    it('flipRight_crossChapter_lastPage_advancesChapter', 0, () => {
      // currentPage = totalPages-1 → cross chapter
      const d = computeFlipRight(4, 5, 2, 10, true);
      expect(true).assertEqual(d.crossChapter);
      expect(3).assertEqual(d.targetChapterIdx);
      expect(0).assertEqual(d.targetPage);
    });

    it('flipRight_crossChapter_resumesTts_ifWasPlaying', 0, () => {
      // KEY REGRESSION: isPlaying captured BEFORE loadContent() resets it
      const d = computeFlipRight(4, 5, 2, 10, true);
      expect(true).assertEqual(d.shouldResumeTts);
    });

    it('flipRight_crossChapter_doesNotResume_ifWasNotPlaying', 0, () => {
      const d = computeFlipRight(4, 5, 2, 10, false);
      expect(false).assertEqual(d.shouldResumeTts);
    });

    it('flipRight_lastChapter_lastPage_doesNotAdvance', 0, () => {
      const d = computeFlipRight(4, 5, 9, 10, true);
      expect(false).assertEqual(d.crossChapter);
      expect(9).assertEqual(d.targetChapterIdx);
      expect(false).assertEqual(d.shouldResumeTts);
    });

    // === computeFlipLeft ===

    it('flipLeft_sameChapter_advancesBackward', 0, () => {
      const d = computeFlipLeft(3, 5, 1, 10, true);
      expect(false).assertEqual(d.crossChapter);
      expect(2).assertEqual(d.targetPage);
    });

    it('flipLeft_sameChapter_resumesTts_ifPlaying', 0, () => {
      const d = computeFlipLeft(3, 5, 1, 10, true);
      expect(true).assertEqual(d.shouldResumeTts);
    });

    it('flipLeft_crossChapter_firstPage_goesToPrevChapter', 0, () => {
      const d = computeFlipLeft(0, 5, 3, 10, true);
      expect(true).assertEqual(d.crossChapter);
      expect(2).assertEqual(d.targetChapterIdx);
    });

    it('flipLeft_crossChapter_resumesTts_ifWasPlaying', 0, () => {
      // KEY REGRESSION: isPlaying captured BEFORE loadContent()
      const d = computeFlipLeft(0, 5, 3, 10, true);
      expect(true).assertEqual(d.shouldResumeTts);
    });

    it('flipLeft_crossChapter_doesNotResume_ifWasNotPlaying', 0, () => {
      const d = computeFlipLeft(0, 5, 3, 10, false);
      expect(false).assertEqual(d.shouldResumeTts);
    });

    it('flipLeft_firstChapter_firstPage_doesNotAdvance', 0, () => {
      const d = computeFlipLeft(0, 5, 0, 10, true);
      expect(false).assertEqual(d.crossChapter);
      expect(0).assertEqual(d.targetChapterIdx);
      expect(false).assertEqual(d.shouldResumeTts);
    });

    // === resolvePrevChapterPage ===

    it('resolvePrevChapterPage_normalTotal', 0, () => {
      expect(4).assertEqual(resolvePrevChapterPage(5));
    });

    it('resolvePrevChapterPage_singlePage', 0, () => {
      expect(0).assertEqual(resolvePrevChapterPage(1));
    });

    it('resolvePrevChapterPage_zeroPages_clampsTo0', 0, () => {
      expect(0).assertEqual(resolvePrevChapterPage(0));
    });

    // === Regression: the original bug ===
    // BUG: flipRight set autoContinue=false and checked this.isPlaying in .then()
    //      after loadContent() had already reset isPlaying to false.
    // FIX: capture wasPlaying before loadContent(), use that in the callback.

    it('REGRESSION_crossChapterFlipRight_resumesTts_whenWasPlaying', 0, () => {
      // Simulate: playing on last page of ch2 (5 pages), flip right to ch3
      const wasPlaying = true; // captured before loadContent()
      // loadContent() internally calls tts.pause()+tts.clear() → isPlaying becomes false
      // But we use wasPlaying, not this.isPlaying
      const d = computeFlipRight(4, 5, 2, 10, wasPlaying);
      expect(true).assertEqual(d.crossChapter);
      expect(true).assertEqual(d.shouldResumeTts);
      // After loadContent completes, speakChapter() IS called because shouldResumeTts=true
    });

    it('REGRESSION_crossChapterFlipLeft_resumesTts_whenWasPlaying', 0, () => {
      const wasPlaying = true;
      const d = computeFlipLeft(0, 5, 3, 10, wasPlaying);
      expect(true).assertEqual(d.crossChapter);
      expect(true).assertEqual(d.shouldResumeTts);
    });

    it('REGRESSION_crossChapterFlipRight_doesNotResume_whenWasNotPlaying', 0, () => {
      const wasPlaying = false;
      const d = computeFlipRight(4, 5, 2, 10, wasPlaying);
      expect(true).assertEqual(d.crossChapter);
      expect(false).assertEqual(d.shouldResumeTts);
    });

    it('REGRESSION_sameChapterFlip_resumesTts_whenPlaying', 0, () => {
      // Same-chapter flip doesn't go through loadContent, so isPlaying is intact
      const d = computeFlipRight(2, 5, 1, 10, true);
      expect(false).assertEqual(d.crossChapter);
      expect(true).assertEqual(d.shouldResumeTts);
    });
  });
  describe('EmptyChapterSkipTest', () => {
    it('hasText_alwaysRead', 0, () => {
      expect('read').assertEqual(decideEmptyChapterAction(true, true, 3));
      expect('read').assertEqual(decideEmptyChapterAction(true, false, 99));
    });

    it('autoContinue_empty_skipsUpToLimit', 0, () => {
      expect('skip').assertEqual(decideEmptyChapterAction(false, true, 1));
      expect('skip').assertEqual(decideEmptyChapterAction(false, true, MAX_EMPTY_SKIP));
    });

    it('autoContinue_empty_stopsOverLimit', 0, () => {
      expect('stop').assertEqual(decideEmptyChapterAction(false, true, MAX_EMPTY_SKIP + 1));
    });

    it('manualNav_empty_stopsImmediately', 0, () => {
      expect('stop').assertEqual(decideEmptyChapterAction(false, false, 1));
    });
  });

  describe('TxtParserHeadingsTest', () => {
    it('findChapterHeadings_returnsLineStartIndices', 0, () => {
      const NL = String.fromCharCode(10);
      const txt = ['第一章 开局','正文A','第二章 转折','正文B','第三章 收尾','正文C'].join(NL);
      const idx = findChapterHeadings(txt);
      expect(3).assertEqual(idx.length);
      expect(0).assertEqual(idx[0]);
      expect(txt.indexOf('第二章 转折')).assertEqual(idx[1]);
    });

    it('parseChapters_splitsByHeadings_withBodyText', 0, () => {
      const NL = String.fromCharCode(10);
      const txt = ['第一章 开局','正文A','第二章 转折','正文B'].join(NL);
      const chs = parseChapters(txt);
      expect(2).assertEqual(chs.length);
      expect('第一章 开局').assertEqual(chs[0].name);
      expect(true).assertEqual(chs[0].content.indexOf('正文A') >= 0);
    });
  });
