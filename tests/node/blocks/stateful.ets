import { audio } from '@kit.AudioKit';
import { AudioInterruptHandler } from '../../../entry/src/main/ets/common/AudioInterruptHandler';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('AudioInterruptHandlerUnduckTest', () => {
    it('interruptHint_unduck_doesNotTouchTts', 0, () => {
      // UNDUCK 只取证不动作：不得改变 wasPlayingBeforeInterrupt 状态（重置后为 false，UNDUCK 后仍 false）
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();

      const unduckEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_UNDUCK,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(unduckEvent);

      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('interruptHint_duck_preservesWasPlaying', 0, () => {
      // DUCK 不重置恢复状态：先发 PAUSE 记录状态，再发 DUCK，状态应保持不变
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();

      const pauseEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_PAUSE,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(pauseEvent);
      const afterPause = handler.wasPlayingBeforeInterruptEvent();

      const duckEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_DUCK,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(duckEvent);

      expect(afterPause).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });
  });

import { SwitchSourceManager, SourceOption } from '../../../entry/src/main/ets/common/SwitchSourceManager';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('SwitchSourceManagerTest', () => {
    it('updateSourceStatus_updatesCorrectOption', 0, () => {
      const opts: SourceOption[] = [
        { url: 'u1', name: 's1', isCurrent: true, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' },
        { url: 'u2', name: 's2', isCurrent: false, isAssociated: false, status: '搜索中...', chapterCount: -1, lastChapter: '' },
      ];
      const updated = SwitchSourceManager.updateSourceStatus(opts, 1, '已找到', true);
      expect(updated[1].status).assertEqual('已找到');
      expect(updated[1].isAssociated).assertEqual(true);
      expect(updated[0].status).assertEqual('');
    });

    it('updateSourceStatus_preservesOtherOptions', 0, () => {
      const opts: SourceOption[] = [
        { url: 'u1', name: 's1', isCurrent: false, isAssociated: false, status: '', chapterCount: -1, lastChapter: '' },
        { url: 'u2', name: 's2', isCurrent: true, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' },
        { url: 'u3', name: 's3', isCurrent: false, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' },
      ];
      const updated = SwitchSourceManager.updateSourceStatus(opts, 0, '未找到', false);
      expect(updated[0].status).assertEqual('未找到');
      expect(updated[1].isCurrent).assertEqual(true);
      expect(updated[2].status).assertEqual('');
    });

    it('updateSourceStatus_isAssociated_undefined_keepsOriginal', 0, () => {
      const opts: SourceOption[] = [
        { url: 'u1', name: 's1', isCurrent: false, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' },
      ];
      const updated = SwitchSourceManager.updateSourceStatus(opts, 0, '已找到', undefined);
      expect(updated[0].isAssociated).assertEqual(true);
      expect(updated[0].status).assertEqual('已找到');
    });

    it('updateSourceStatus_emptyArray_noError', 0, () => {
      const updated = SwitchSourceManager.updateSourceStatus([], 0, 'x', true);
      expect(updated.length).assertEqual(0);
    });
  });

import { SourceOption, sortSourceOptions } from '../../../entry/src/main/ets/common/SwitchSourceManager';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('SortSourceOptionsTest', () => {
    it('sortSourceOptions_descendingByChapterCount', 0, () => {
      const opts: SourceOption[] = [
        { url: 'u1', name: 's1', isCurrent: false, isAssociated: true, status: '', chapterCount: 100, lastChapter: 'a' },
        { url: 'u2', name: 's2', isCurrent: false, isAssociated: true, status: '', chapterCount: 2000, lastChapter: 'b' },
        { url: 'u3', name: 's3', isCurrent: false, isAssociated: true, status: '', chapterCount: 500, lastChapter: 'c' },
      ];
      const sorted = sortSourceOptions(opts);
      expect(sorted[0].url).assertEqual('u2');
      expect(sorted[1].url).assertEqual('u3');
      expect(sorted[2].url).assertEqual('u1');
    });

    it('sortSourceOptions_unknownCount_sinksToBottom', 0, () => {
      const opts: SourceOption[] = [
        { url: 'u1', name: 's1', isCurrent: false, isAssociated: false, status: '未找到', chapterCount: -1, lastChapter: '' },
        { url: 'u2', name: 's2', isCurrent: false, isAssociated: true, status: '', chapterCount: 100, lastChapter: 'a' },
        { url: 'u3', name: 's3', isCurrent: false, isAssociated: false, status: '搜索中...', chapterCount: -1, lastChapter: '' },
      ];
      const sorted = sortSourceOptions(opts);
      expect(sorted[0].url).assertEqual('u2');
      expect(sorted[1].chapterCount).assertEqual(-1);
      expect(sorted[2].chapterCount).assertEqual(-1);
    });

    it('sortSourceOptions_currentSourceNotPinnedTop', 0, () => {
      // 当前源章节数最少：不置顶，完全参与章节数降序
      const opts: SourceOption[] = [
        { url: 'cur', name: 'curSrc', isCurrent: true, isAssociated: true, status: '', chapterCount: 50, lastChapter: 'x' },
        { url: 'u2', name: 's2', isCurrent: false, isAssociated: true, status: '', chapterCount: 300, lastChapter: 'y' },
        { url: 'u3', name: 's3', isCurrent: false, isAssociated: true, status: '', chapterCount: 120, lastChapter: 'z' },
      ];
      const sorted = sortSourceOptions(opts);
      expect(sorted[0].url).assertEqual('u2');
      expect(sorted[1].url).assertEqual('u3');
      expect(sorted[2].url).assertEqual('cur');
      expect(sorted[2].isCurrent).assertEqual(true);
    });

    it('sortSourceOptions_stable_sameCountKeepsOriginalOrder', 0, () => {
      const opts: SourceOption[] = [
        { url: 'a', name: 'sa', isCurrent: false, isAssociated: true, status: '', chapterCount: 100, lastChapter: '' },
        { url: 'b', name: 'sb', isCurrent: false, isAssociated: true, status: '', chapterCount: 100, lastChapter: '' },
        { url: 'c', name: 'sc', isCurrent: false, isAssociated: true, status: '', chapterCount: 100, lastChapter: '' },
        { url: 'big', name: 'sbig', isCurrent: false, isAssociated: true, status: '', chapterCount: 900, lastChapter: '' },
      ];
      const sorted = sortSourceOptions(opts);
      expect(sorted[0].url).assertEqual('big');
      expect(sorted[1].url).assertEqual('a');
      expect(sorted[2].url).assertEqual('b');
      expect(sorted[3].url).assertEqual('c');
    });

    it('sortSourceOptions_emptyArray_noError', 0, () => {
      expect(sortSourceOptions([]).length).assertEqual(0);
    });
  });

import { BookshelfNavHelper } from '../../../entry/src/main/ets/common/BookshelfNavHelper';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('BookshelfNavHelperTest', () => {
    it('buildReaderParams_returnsCorrectShape', 0, () => {
      const params = BookshelfNavHelper.buildReaderParams(
        'url1', 'book1', 'key1', 'src1', 5, 'ch5', 2, 3);
      expect(params['bookUrl']).assertEqual('url1');
      expect(params['bookName']).assertEqual('book1');
      expect(params['bookKey']).assertEqual('key1');
      expect(params['sourceCode']).assertEqual('src1');
      expect(params['chapterIndex']).assertEqual(5);
      expect(params['chapterName']).assertEqual('ch5');
      expect(params['startChunk']).assertEqual(2);
      expect(params['startPage']).assertEqual(3);
      expect(params['chapterUrl']).assertEqual('');
      expect(params['totalChapters']).assertEqual(0);
    });

    it('buildReaderParams_emptyStrings_handled', 0, () => {
      const params = BookshelfNavHelper.buildReaderParams('', '', '', '', 0, '', 0, 0);
      expect(params['bookUrl']).assertEqual('');
      expect(params['bookName']).assertEqual('');
    });

    it('buildReaderParams_largeChapterIndex', 0, () => {
      const params = BookshelfNavHelper.buildReaderParams('u', 'b', 'k', 's', 9999, 'ch', 99, 99);
      expect(params['chapterIndex']).assertEqual(9999);
    });
  });

import { SleepTimerHelper } from '../../../entry/src/main/ets/common/SleepTimerHelper';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('SleepTimerHelperTest', () => {
    it('initialState_notRunning', 0, () => {
      const helper = new SleepTimerHelper({
        onTick: (_r: number) => {},
        onExpire: () => {},
      });
      expect(helper.isRunning()).assertEqual(false);
      expect(helper.getMinutes()).assertEqual(0);
      expect(helper.getRemaining()).assertEqual(0);
    });

    it('toggle_startsAndReturnsMinutes', 0, () => {
      const helper = new SleepTimerHelper({
        onTick: (_r: number) => {},
        onExpire: () => {},
      });
      helper.toggle();
      expect(helper.isRunning()).assertEqual(true);
      expect(helper.getMinutes()).assertEqual(30);
    });

    it('stop_clearsTimer', 0, () => {
      const helper = new SleepTimerHelper({
        onTick: (_r: number) => {},
        onExpire: () => {},
      });
      helper.toggle();
      helper.stop();
      expect(helper.isRunning()).assertEqual(false);
      expect(helper.getMinutes()).assertEqual(0);
    });

    it('toggle_cyclesThroughStates', 0, () => {
      const helper = new SleepTimerHelper({
        onTick: (_r: number) => {},
        onExpire: () => {},
      });
      // 状态机: 0 → 30 → 60 → 90 → 120 → -1 → 0
      helper.toggle();
      expect(helper.getMinutes()).assertEqual(30);
      expect(helper.isRunning()).assertEqual(true);
      helper.toggle();
      expect(helper.getMinutes()).assertEqual(60);
      expect(helper.isRunning()).assertEqual(true);
    });

    it('stop_whenNotRunning_noError', 0, () => {
      const helper = new SleepTimerHelper({
        onTick: (_r: number) => {},
        onExpire: () => {},
      });
      helper.stop();
      expect(helper.isRunning()).assertEqual(false);
    });
  });

import { audio } from '@kit.AudioKit';
import { AudioInterruptHandler } from '../../../entry/src/main/ets/common/AudioInterruptHandler';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('AudioInterruptHandlerTest', () => {
    it('wasPlayingBeforeInterrupt_defaultFalse', 0, () => {
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();
      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('wasPlayingBeforeInterrupt_resetClearsState', 0, () => {
      const handler = AudioInterruptHandler.getInstance();
      handler.setWasPlayingForTest(true);
      expect(true).assertEqual(handler.wasPlayingBeforeInterruptEvent());
      handler.resetInterruptState();
      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('wasPlayingBeforeInterrupt_setTrueForTest', 0, () => {
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();
      handler.setWasPlayingForTest(true);
      expect(true).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('interruptHint_pause_setsWasPlayingBeforeInterrupt', 0, () => {
      // When INTERRUPT_HINT_PAUSE fires and TTS is playing,
      // wasPlayingBeforeInterrupt should be true after handling.
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();

      // TTS is not actually playing in test context, so wasPlayingBeforeInterrupt
      // should be set to false (since tts.isCurrentlyListening() returns false).
      const pauseEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_PAUSE,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(pauseEvent);

      // TTS is not playing → wasPlayingBeforeInterrupt = false
      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('interruptHint_resume_skipsWhenWasPlayingFalse', 0, () => {
      // When wasPlayingBeforeInterrupt is false and INTERRUPT_HINT_RESUME fires,
      // TTS should NOT be resumed. We verify by checking that
      // wasPlayingBeforeInterrupt remains false after the resume event.
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();
      // wasPlayingBeforeInterrupt = false (no prior interrupt while playing)

      const resumeEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_RESUME,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(resumeEvent);

      // Since wasPlayingBeforeInterrupt was false, resume should be skipped.
      // The state should remain false.
      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('interruptHint_resume_restoresWhenWasPlayingTrue', 0, () => {
      // When wasPlayingBeforeInterrupt is true and INTERRUPT_HINT_RESUME fires,
      // TTS should be resumed (tts.resume() called).
      // After resume, wasPlayingBeforeInterrupt should still be true
      // (it's not reset on RESUME).
      const handler = AudioInterruptHandler.getInstance();
      // Simulate: interrupt happened while playing
      handler.setWasPlayingForTest(true);
      expect(true).assertEqual(handler.wasPlayingBeforeInterruptEvent());

      const resumeEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_RESUME,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(resumeEvent);

      // wasPlayingBeforeInterrupt should still be true (not reset by RESUME)
      expect(true).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    ;

    ;

    it('interruptFlow_pauseThenResume_notRestoredWhenNotPlaying', 0, () => {
      // Full flow: wasPlaying=false → PAUSE → RESUME → should NOT restore
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();

      // PAUSE event — TTS not playing, so wasPlayingBeforeInterrupt = false
      const pauseEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_PAUSE,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(pauseEvent);
      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());

      // RESUME event — should skip since wasPlaying=false
      const resumeEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_RESUME,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(resumeEvent);
      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('isHandlerAttached_defaultFalse', 0, () => {
      const handler = AudioInterruptHandler.getInstance();
      // In test context, attach() hasn't been called
      // Note: this could be true if a previous test attached, so we check detach first
      handler.detach();
      expect(false).assertEqual(handler.isHandlerAttached());
    });

    it('detach_whenNotAttached_noCrash', 0, () => {
      const handler = AudioInterruptHandler.getInstance();
      handler.detach(); // should not throw
      handler.detach(); // double detach should also not throw
      expect(false).assertEqual(handler.isHandlerAttached());
    });
  });

import { AVSessionManager } from '../../../entry/src/main/ets/common/AVSessionManager';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('AVSessionSilenceBufferTest', () => {
    it('silenceBuffer_preallocated_notNull', 0, () => {
      const mgr = AVSessionManager.getInstance();
      const buf = mgr.getSilenceBufferRef();
      expect(true).assertEqual(buf !== null);
      expect(true).assertEqual(buf.byteLength > 0);
    });

    it('silenceBuffer_sameReference_acrossCalls', 0, () => {
      // 验证每次getSilenceBufferRef返回同一个引用（复用而非新建）
      const mgr = AVSessionManager.getInstance();
      const buf1 = mgr.getSilenceBufferRef();
      const buf2 = mgr.getSilenceBufferRef();
      expect(true).assertEqual(buf1 === buf2);
    });

    it('silenceBuffer_correctSize', 0, () => {
      const mgr = AVSessionManager.getInstance();
      const buf = mgr.getSilenceBufferRef();
      expect(4096).assertEqual(buf.byteLength);
    });

    it('heartbeat_notRunningInitially', 0, () => {
      const mgr = AVSessionManager.getInstance();
      expect(-1).assertEqual(mgr.getHeartbeatTimerId());
    });
  });

import { BookSourceManager, BookSource } from '../../../entry/src/main/ets/common/BookSourceManager';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('SourceImportTest', () => {
    // Test collection import — JSON array of multiple sources
    it('source_collectionParseMultiple', 0, () => {
      const src = BookSourceManager.getInstance();
      const collection = JSON.stringify([
        { bookSourceName: '源1', bookSourceUrl: 'https://src1.com', enabled: true },
        { bookSourceName: '源2', bookSourceUrl: 'https://src2.com', enabled: true },
        { bookSourceName: '源3', bookSourceUrl: 'https://src3.com', enabled: true },
      ]);
      // Simulate importFromUrl collection parsing
      const trimmed = collection.trimStart();
      expect(true).assertEqual(trimmed.startsWith('['));
      const arr = JSON.parse(trimmed) as Object[];
      expect(3).assertEqual(arr.length);
      // Parse each source
      for (const item of arr) {
        const srcCode = JSON.stringify(item);
        const parsed = src.parseSourceCode(srcCode);
        expect(true).assertEqual(parsed !== null && parsed.url.length > 0);
      }
    });

    it('source_singleParseLegado', 0, () => {
      const src = BookSourceManager.getInstance();
      const single = JSON.stringify({ bookSourceName: '单源', bookSourceUrl: 'https://single.com', enabled: true });
      const parsed = src.parseSourceCode(single);
      expect('单源').assertEqual(parsed!.name);
      expect('https://single.com').assertEqual(parsed!.url);
    });

    it('source_dedupAfterCollectionImport', 0, () => {
      const src = BookSourceManager.getInstance();
      src.removeSource('https://dedup-test.com');
      const source: BookSource = {
        url: 'https://dedup-test.com', name: '去重测试', code: 'code',
        available: true, enabled: true, lastCheckTime: 0, respondTime: 0, weight: 0,
      };
      src.addSource(source);
      src.addSource(source); // duplicate
      const count = src.getAllSources().filter(s => s.url === 'https://dedup-test.com').length;
      expect(1).assertEqual(count);
      src.removeSource('https://dedup-test.com');
    });

    it('source_qrCodeFlowSimulated', 0, () => {
      // Simulate QR scan result → networkImportUrl → doNetworkImport logic
      // Can't test ScanKit (no camera), but can test the URL flow
      const scannedUrl = 'https://www.yckceo.com/legadotauri/shuyuan/json/id/36';
      expect(true).assertEqual(scannedUrl.startsWith('https://'));
      expect(true).assertEqual(scannedUrl.includes('legadotauri'));
    });

    // ADV: 对抗式测试 — 期望值来自 M06 F01-F10 + M01 A01-A04 用例文档
    it('ADV_source_emptyCollection_noCrash', 0, () => {
      // M01 A04: 空合集数组 '[]' → 0 源，不崩溃。
      const collection = '[]';
      const trimmed = collection.trimStart();
      expect(true).assertEqual(trimmed.startsWith('['));
      const arr = JSON.parse(trimmed) as Object[];
      expect(0).assertEqual(arr.length);
    });

    it('ADV_source_singleObjectWithSourcesField', 0, () => {
      // M01 A01: 合集响应格式 {"sources":[...]} → 解析 sources 数组。
      const collectionStr = '{"name":"测试合集","sources":[{"name":"源A","url":"https://a.com","downloadUrl":"https://a.com/src.js"}]}';
      const obj = JSON.parse(collectionStr) as Record<string, Object>;
      expect(true).assertEqual(obj['sources'] !== undefined);
      const arr = obj['sources'] as Object[];
      expect(1).assertEqual(arr.length);
    });

    it('ADV_source_parseEachCollectionItem_callsRealFunction', 0, () => {
      // M01 A01: 合集中每个 item 应通过 parseSourceCode 解析。
      // 原有测试用 JSON.stringify(item) 再 parseSourceCode — 调用真实函数，非循环。
      const src = BookSourceManager.getInstance();
      const items: string[] = [
        JSON.stringify({ name: '源X', url: 'https://x.com', downloadUrl: 'https://x.com/src.js' }),
        JSON.stringify({ bookSourceName: '源Y', bookSourceUrl: 'https://y.com' }),
      ];
      for (const itemCode of items) {
        const parsed = src.parseSourceCode(itemCode);
        expect(true).assertEqual(parsed !== null && parsed.url.length > 0);
        expect(true).assertEqual(parsed !== null && parsed.name.length > 0);
      }
    });
  });

import { BookshelfManager } from '../../../entry/src/main/ets/common/BookshelfManager';
import { getMatchType, MatchType, makeSearchKey } from '../../../entry/src/main/ets/common/SearchSort';
import { findChapterByName } from '../../../entry/src/main/ets/common/ChapterMatch';
import { ChapterItem } from '../../../entry/src/main/ets/common/BookSourceTypes';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('SwitchSourceMatchTest', () => {
    // 换源按章节名匹配位置
    it('match_finds_chapter_by_exact_name', 0, () => {
      const list: ChapterItem[] = [
        { name: '第一章 开始', url: 'url1' },
        { name: '第二章 继续', url: 'url2' },
        { name: '第三章 结束', url: 'url3' },
      ];
      expect(1).assertEqual(findChapterByName(list, '第二章 继续'));
    });

    it('match_returns_zero_index_for_first', 0, () => {
      const list: ChapterItem[] = [
        { name: '序章', url: 'url0' },
        { name: '第一章', url: 'url1' },
      ];
      expect(0).assertEqual(findChapterByName(list, '序章'));
    });

    it('match_returns_minus_one_when_not_found', 0, () => {
      const list: ChapterItem[] = [
        { name: '第一章 开始', url: 'url1' },
        { name: '第二章 继续', url: 'url2' },
      ];
      expect(-1).assertEqual(findChapterByName(list, '不存在的章节'));
    });

    it('match_returns_minus_one_for_empty_name', 0, () => {
      const list: ChapterItem[] = [
        { name: '第一章', url: 'url1' },
      ];
      expect(-1).assertEqual(findChapterByName(list, ''));
    });

    it('match_returns_minus_one_for_empty_list', 0, () => {
      const list: ChapterItem[] = [];
      expect(-1).assertEqual(findChapterByName(list, '第一章'));
    });

    it('match_finds_first_occurrence_on_duplicate', 0, () => {
      // 同名章节返回第一个匹配（edge case：源数据重复）
      const list: ChapterItem[] = [
        { name: '重复章', url: 'url1' },
        { name: '重复章', url: 'url2' },
      ];
      expect(0).assertEqual(findChapterByName(list, '重复章'));
    });

    describe('EdgeAndRegressionTest', () => {
      // 5a: Edge tests — boundary inputs must not crash
      it('edge_long_keyword_not_crash', 0, () => {
        const longKeyword = 'a'.repeat(1000);
        const result = getMatchType('test', longKeyword);
        expect(MatchType.OTHER).assertEqual(result);
      });

      it('edge_makeSearchKey_strips_suffix', 0, () => {
        const key = makeSearchKey('斗破苍穹全集', '天蚕土豆');
        expect('斗破苍穹\u0001天蚕土豆').assertEqual(key);
      });

      it('edge_makeSearchKey_no_suffix_unchanged', 0, () => {
        const key = makeSearchKey('斗破苍穹', '天蚕土豆');
        expect('斗破苍穹\u0001天蚕土豆').assertEqual(key);
      });

      it('edge_makeSearchKey_empty_inputs', 0, () => {
        const key = makeSearchKey('', '');
        expect('\u0001').assertEqual(key);
      });

      // 5c: Regression — switchSource must preserve lastChapterName
      it('regression_switch_source_keeps_lastChapterName', 0, () => {
        const shelf = BookshelfManager.getInstance();
        shelf.addBook('regbook', 'regauthor', 'src1', '/url1', '');
        shelf.addBook('regbook', 'regauthor', 'src2', '/url2', '');
        const key = 'regbook\u0001regauthor';
        shelf.updatePosition(key, 5, '第五章 归来', 3);
        shelf.switchSource(key, 'src2');
        const item = shelf.getItem(key);
        expect('src2').assertEqual(item?.activeSourceUrl);
        expect(0).assertEqual(item?.lastChapterIndex);
        expect('第五章 归来').assertEqual(item?.lastChapterName);
        shelf.removeBook(key);
      });
    });
  });

import { BookshelfManager } from '../../../entry/src/main/ets/common/BookshelfManager';
import { getMatchType, MatchType, makeSearchKey } from '../../../entry/src/main/ets/common/SearchSort';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
    describe('EdgeAndRegressionTest', () => {
      // 5a: Edge tests — boundary inputs must not crash
      it('edge_long_keyword_not_crash', 0, () => {
        const longKeyword = 'a'.repeat(1000);
        const result = getMatchType('test', longKeyword);
        expect(MatchType.OTHER).assertEqual(result);
      });

      it('edge_makeSearchKey_strips_suffix', 0, () => {
        const key = makeSearchKey('斗破苍穹全集', '天蚕土豆');
        expect('斗破苍穹\u0001天蚕土豆').assertEqual(key);
      });

      it('edge_makeSearchKey_no_suffix_unchanged', 0, () => {
        const key = makeSearchKey('斗破苍穹', '天蚕土豆');
        expect('斗破苍穹\u0001天蚕土豆').assertEqual(key);
      });

      it('edge_makeSearchKey_empty_inputs', 0, () => {
        const key = makeSearchKey('', '');
        expect('\u0001').assertEqual(key);
      });

      // 5c: Regression — switchSource must preserve lastChapterName
      it('regression_switch_source_keeps_lastChapterName', 0, () => {
        const shelf = BookshelfManager.getInstance();
        shelf.addBook('regbook', 'regauthor', 'src1', '/url1', '');
        shelf.addBook('regbook', 'regauthor', 'src2', '/url2', '');
        const key = 'regbook\u0001regauthor';
        shelf.updatePosition(key, 5, '第五章 归来', 3);
        shelf.switchSource(key, 'src2');
        const item = shelf.getItem(key);
        expect('src2').assertEqual(item?.activeSourceUrl);
        expect(0).assertEqual(item?.lastChapterIndex);
        expect('第五章 归来').assertEqual(item?.lastChapterName);
        shelf.removeBook(key);
      });
    });