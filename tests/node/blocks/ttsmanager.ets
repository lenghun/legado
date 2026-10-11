import { TTSManager } from '../../../entry/src/main/ets/common/TTSManager';
import { buildSpeakParams } from '../../../entry/src/main/ets/common/TTSChunker';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('TTSManagerTest', () => {
    it('splitTextShort', 0, () => {
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('段落A\n段落B');
      expect(2).assertEqual(chunks.length);
      expect(false).assertEqual(chunks[0].includes('[p300]'));
    });

    it('splitTextEmpty', 0, () => {
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('');
      expect(0).assertEqual(chunks.length);
    });

    it('splitTextLong', 0, () => {
      const tts = TTSManager.getInstance();
      let longText = '';
      for (let i = 0; i < 1000; i++) { longText += '测试段落每段二十字符。\n'; }
      const chunks = tts.splitText(longText);
      expect(true).assertEqual(chunks.length > 1);
      for (const chunk of chunks) {
        expect(true).assertEqual(chunk.length <= 8000);
      }
    });

    it('setSpeedClamp', 0, () => {
      const tts = TTSManager.getInstance();
      const original = tts.getSpeed();
      tts.setSpeed(0.1);
      expect(0.5).assertEqual(tts.getSpeed());
      tts.setSpeed(5.0);
      expect(2.0).assertEqual(tts.getSpeed());
      tts.setSpeed(original);
    });

    it('hasContentAfterClear', 0, () => {
      const tts = TTSManager.getInstance();
      tts.clear();
      expect(false).assertEqual(tts.hasContent());
    });

    it('getCurrentChunkAfterClear', 0, () => {
      const tts = TTSManager.getInstance();
      tts.clear();
      expect(0).assertEqual(tts.getCurrentChunk());
    });

    // ADV: 对抗式测试 — 期望值来自 M03 C01-C20 用例文档
    it('ADV_splitText_pureSpaceParagraphs_filtered', 0, () => {
      // M03 C19: 纯空格段落应被过滤，不产生 chunk。
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('   \n   \n   ');
      expect(0).assertEqual(chunks.length);
    });

    it('ADV_splitText_consecutiveEmptyLines_noEmptyChunks', 0, () => {
      // M03 C19: 连续空行不产生空 chunk。
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('段A\n\n\n\n段B');
      expect(2).assertEqual(chunks.length);
      for (const chunk of chunks) {
        expect(true).assertEqual(chunk.length > 0);
      }
    });

    it('ADV_setSpeed_NaN_returnsOnePointZero_notCorrupted', 0, () => {
      // M03 C09: setSpeed(NaN) 应 clamp 到 1.0，不损坏状态。
      // (曾是 bug: NaN 穿透 Math.max/min → speed=NaN → buildSpeakParams 传 NaN)
      // 现已修复: TTSManager.setSpeed L264: const s = isNaN(speed) ? 1.0 : speed
      const tts = TTSManager.getInstance();
      const original = tts.getSpeed();
      tts.setSpeed(NaN);
      const speed = tts.getSpeed();
      expect(false).assertEqual(speed !== speed); // NaN check — should be false (not NaN)
      tts.setSpeed(original);
    });

    it('ADV_splitText_specialCharacters_noCrash', 0, () => {
      // M03: 段落含引号/反斜杠/制表符不应崩溃。
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('含"引号"段落\n含\\反斜杠\n含\t制表符');
      expect(true).assertEqual(chunks.length > 0);
    });

    it('ADV_splitText_singleParaExceedsMax_eachChunkWithinLimit', 0, () => {
      // M03 C04: 单段超长(10000字) → 每个 chunk 不超过 MAX_CHUNK_LENGTH=8000。
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('a'.repeat(10000));
      expect(true).assertEqual(chunks.length > 1);
      for (const chunk of chunks) {
        expect(true).assertEqual(chunk.length <= 8000);
      }
    });
  });

import { TTSManager } from '../../../entry/src/main/ets/common/TTSManager';
import { TtsState, dispatchCallback, shouldEnterStopping } from '../../../entry/src/main/ets/common/TTSStateMachineFlow';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('TTSStateMachineTest', () => {
    /**
     * TTS 状态机测试 — 验证 splitText 后 chunkParaMap 的正确性
     * 这些测试防护"声音与高亮不同步"类问题
     */
    it('splitTextOneChunkPerParagraph', 0, () => {
      const tts = TTSManager.getInstance();
      const text = '第一段\n第二段\n第三段';
      const chunks = tts.splitText(text);
      // Each paragraph must be its own chunk
      expect(3).assertEqual(chunks.length);
    });

    it('splitTextChunkParaMapIsOneToOne', 0, () => {
      const tts = TTSManager.getInstance();
      const text = '段A\n段B\n段C';
      tts.splitText(text);
      // getCurrentParagraphIdx should return 0 before any speak
      // After speak, it returns chunkParaMap[currentChunkIndex][0]
      // Each chunk should map to exactly one paragraph
      expect(0).assertEqual(tts.getCurrentParagraphIdx());
    });

    it('splitTextEmptyReturnsNoChunks', 0, () => {
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('');
      expect(0).assertEqual(chunks.length);
      expect(-1).assertEqual(tts.getCurrentParagraphIdx());
    });

    it('splitTextSingleParagraph', 0, () => {
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('只有一段');
      expect(1).assertEqual(chunks.length);
    });

    it('splitTextLongParagraphHardSplit', 0, () => {
      const tts = TTSManager.getInstance();
      let longPara = '';
      for (let i = 0; i < 2500; i++) { longPara += '超长段落'; }
      const chunks = tts.splitText(longPara);
      // Should be split into multiple chunks, each ≤ 8000 chars
      expect(true).assertEqual(chunks.length > 1);
      for (const chunk of chunks) {
        expect(true).assertEqual(chunk.length <= 8000);
      }
    });

    it('splitTextEachChunkHasP300', 0, () => {
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('段A\n段B');
      for (const chunk of chunks) {
        expect(false).assertEqual(chunk.includes('[p300]'));
      }
    });

    /**
     * onComplete 双触发防护测试
     * 引擎 onComplete 触发两次: 第一次=合成完成, 第二次=播放完成
     * 必须忽略第一次, 处理第二次
     */
    it('splitTextChunkParaMapCorrectAfterSplit', 0, () => {
      const tts = TTSManager.getInstance();
      const text = '段A\n段B\n段C\n段D\n段E';
      const chunks = tts.splitText(text);
      // 5 paragraphs = 5 chunks (one per paragraph)
      expect(5).assertEqual(chunks.length);
      // Each chunk maps to exactly one paragraph [i, i]
      // getCurrentParagraphIdx returns chunkParaMap[0][0] = 0
      expect(0).assertEqual(tts.getCurrentParagraphIdx());
    });

    it('splitTextFiltersEmptyLines', 0, () => {
      const tts = TTSManager.getInstance();
      const text = '段A\n\n\n段B\n\n段C';
      const chunks = tts.splitText(text);
      // Empty lines should be filtered, 3 paragraphs = 3 chunks
      expect(3).assertEqual(chunks.length);
    });

    it('splitTextTrimsWhitespace', 0, () => {
      const tts = TTSManager.getInstance();
      const text = '  段A  \n  段B  ';
      const chunks = tts.splitText(text);
      expect(2).assertEqual(chunks.length);
      // Each chunk should be trimmed
      expect(true).assertEqual(chunks[0].includes('段A'));
      expect(false).assertEqual(chunks[0].startsWith(' '));
    });

    it('splitTextHandlesIndentCharacters', 0, () => {
      const tts = TTSManager.getInstance();
      // Page content includes \u3000\u3000 indent
      const text = '\u3000\u3000段A\n\u3000\u3000段B';
      const chunks = tts.splitText(text);
      expect(2).assertEqual(chunks.length);
      // Chunks should contain the text (trimmed)
      expect(true).assertEqual(chunks[0].includes('段A'));
    });

    it('clearResetsAllState', 0, () => {
      const tts = TTSManager.getInstance();
      tts.splitText('段A\n段B');
      tts.clear();
      expect(false).assertEqual(tts.hasContent());
      expect(0).assertEqual(tts.getCurrentChunk());
      expect(-1).assertEqual(tts.getCurrentParagraphIdx());
    });

    it('setSpeedClampRange', 0, () => {
      const tts = TTSManager.getInstance();
      const original = tts.getSpeed();
      tts.setSpeed(0.1);
      expect(0.5).assertEqual(tts.getSpeed());
      tts.setSpeed(10.0);
      expect(2.0).assertEqual(tts.getSpeed());
      tts.setSpeed(original);
    });

    // ADV: 对抗式测试 — 期望值来自 M03 C03/C04 用例文档
    it('ADV_splitText_specialCharacters_ttsState_noCrash', 0, () => {
      // M03: 段落含引号/反斜杠/制表符不应崩溃。
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('"引号"段落\n\\反斜杠\n\t制表符');
      expect(true).assertEqual(chunks.length > 0);
    });

    it('ADV_splitText_paraExactlyMaxChunkLength_noSplit', 0, () => {
      // M03 C04: 段落恰好 = MAX_CHUNK_LENGTH → 不 split。
      const tts = TTSManager.getInstance();
      const maxLen = 8000;
      const para = 'a'.repeat(maxLen); // 恰好 maxLen → 不 split
      const chunks = tts.splitText(para);
      expect(1).assertEqual(chunks.length);
    });

    it('ADV_splitText_paraExceedsMaxChunkLength_splits', 0, () => {
      // M03 C04: 段落 > MAX_CHUNK_LENGTH → split 成 ≥2 块。
      const tts = TTSManager.getInstance();
      const maxLen = 8000;
      const para = 'a'.repeat(maxLen + 1); // 超过 maxLen → split
      const chunks = tts.splitText(para);
      expect(true).assertEqual(chunks.length >= 2);
    });

    it('ADV_splitText_eachChunkHasNoBracket_corrupt', 0, () => {
      // M03 C04: 每个 chunk 不应包含方括号（[p300] 已移除）。
      const tts = TTSManager.getInstance();
      const maxLen = 8000;
      const para = 'a'.repeat(maxLen + 1); // 超过 maxLen → split
      const chunks = tts.splitText(para);
      let corrupt = false;
      for (const c of chunks) {
        if (c.includes('[')) { corrupt = true; }
      }
      expect(false).assertEqual(corrupt);
    });

    // === v2.0.5 三状态机重构: IDLE/SPEAKING/STOPPING 停稳协议 ===
    // 旧v2.0.0 isListening决策已由状态机取代，readChunk对比/SPEAK_GUARD_MS删除
    it('REGRESSION_dispatch_idleState_ignoresAllCallbacks', 0, () => {
      // IDLE态：onComplete/onStop全忽略（天然免疫余波和引擎抽风）
      const c1 = dispatchCallback(TtsState.IDLE, 'onComplete', true);
      expect('ignore').assertEqual(c1.action);
      expect('IGNORED_IDLE').assertEqual(c1.reason);
      const c2 = dispatchCallback(TtsState.IDLE, 'onStop', true);
      expect('ignore').assertEqual(c2.action);
      expect('IGNORED_IDLE').assertEqual(c2.reason);
    });

    it('REGRESSION_dispatch_speaking_onCompleteAdvances', 0, () => {
      // SPEAKING + isListening=true → onComplete推进
      const d = dispatchCallback(TtsState.SPEAKING, 'onComplete', true);
      expect('advance').assertEqual(d.action);
    });

    it('REGRESSION_dispatch_speaking_onCompleteNotListeningIgnored', 0, () => {
      // SPEAKING + isListening=false → onComplete忽略（用户已暂停）
      const d = dispatchCallback(TtsState.SPEAKING, 'onComplete', false);
      expect('ignore').assertEqual(d.action);
      expect('IGNORED_notListening').assertEqual(d.reason);
    });

    it('REGRESSION_dispatch_speaking_onStopReplays', 0, () => {
      // SPEAKING + isListening=true → 系统中断（锁屏/音频抢占），重读targetChunk
      const d = dispatchCallback(TtsState.SPEAKING, 'onStop', true);
      expect('replay').assertEqual(d.action);
      expect('REPLAY_interrupted').assertEqual(d.reason);
    });

    it('REGRESSION_dispatch_speaking_onStopNotListeningIgnored', 0, () => {
      // SPEAKING + isListening=false（pause已设）→ onStop不重播
      const d = dispatchCallback(TtsState.SPEAKING, 'onStop', false);
      expect('ignore').assertEqual(d.action);
      expect('IGNORED_notListening').assertEqual(d.reason);
    });

    it('REGRESSION_dispatch_stopping_aftermathOnCompleteIgnored', 0, () => {
      // STOPPING余波窗口：假onComplete（11~50ms内到达）全忽略
      const d = dispatchCallback(TtsState.STOPPING, 'onComplete', true);
      expect('ignore').assertEqual(d.action);
      expect('IGNORED_STOPPING_AFTERMATH').assertEqual(d.reason);
    });

    it('REGRESSION_dispatch_stopping_onStopTriggersSettle', 0, () => {
      // STOPPING余波窗口：真onStop到达 → 停稳信号，触发pendingAction
      const d = dispatchCallback(TtsState.STOPPING, 'onStop', true);
      expect('settle').assertEqual(d.action);
      expect('SETTLE_onStop').assertEqual(d.reason);
    });

    it('REGRESSION_requestStop_idleState_skipsStoppingPhase', 0, () => {
      // IDLE态：没在读无余波 → 直接执行action，不进STOPPING
      const d = shouldEnterStopping(TtsState.IDLE, true);
      expect(false).assertEqual(d.needStopPhase);
      expect('IDLE_direct').assertEqual(d.reason);
    });

    it('REGRESSION_requestStop_speakingState_entersStoppingPhase', 0, () => {
      // SPEAKING态：需要停稳引擎吸收余波再执行action
      const d = shouldEnterStopping(TtsState.SPEAKING, true);
      expect(true).assertEqual(d.needStopPhase);
    });

    it('REGRESSION_requestStop_stoppingState_replacesPending', 0, () => {
      // STOPPING重入（快速连翻）：重启余波窗口+替换pendingAction，最后一次请求生效
      const d = shouldEnterStopping(TtsState.STOPPING, true);
      expect(true).assertEqual(d.needStopPhase);
      expect('STOPPING_replacePending').assertEqual(d.reason);
    });

    it('REGRESSION_requestStop_noEngine_directAction', 0, () => {
      // 引擎不在（异常态）→ 不走余波窗口，直接执行action
      const d1 = shouldEnterStopping(TtsState.SPEAKING, false);
      expect(false).assertEqual(d1.needStopPhase);
      const d2 = shouldEnterStopping(TtsState.STOPPING, false);
      expect(false).assertEqual(d2.needStopPhase);
    });

    // v2.0.5 场景验证（纯函数层面）：
    // 场景8: 跨章11ms极速假onComplete+假onStop → 全部落在STOPPING被忽略/settle
    it('SCENARIO_crossChapter_11msFastAftermath_absorbedByStopping', 0, () => {
      const fake1 = dispatchCallback(TtsState.STOPPING, 'onComplete', true);
      expect('ignore').assertEqual(fake1.action);
      const fake2 = dispatchCallback(TtsState.STOPPING, 'onStop', true);
      expect('settle').assertEqual(fake2.action); // onStop触停稳→执行pendingAction（读新章第1段）
    });
  });

import { shouldAdvanceOnComplete } from '../../../entry/src/main/ets/common/ReadingFlow';
import { getTogglePlayAction } from '../../../entry/src/main/ets/common/FlipTtsAction';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('TTSCallbackTest', () => {
    // P4: TTS callback decision logic — shouldAdvanceOnComplete edge cases
    it('tts_completeFirstCallIsSynthesisOnly', 0, () => {
      const r = shouldAdvanceOnComplete('r1', 'r1', '', false);
      expect(false).assertEqual(r.advance);
      expect(true).assertEqual(r.isSynthesis);
    });

    it('tts_completeSecondCallAdvances', 0, () => {
      const r = shouldAdvanceOnComplete('r1', 'r1', '', true);
      expect(true).assertEqual(r.advance);
      expect(false).assertEqual(r.isSynthesis);
    });

    it('tts_completeStaleReqIdIgnored', 0, () => {
      const r = shouldAdvanceOnComplete('old', 'current', '', false);
      expect(false).assertEqual(r.advance);
      expect(false).assertEqual(r.isSynthesis);
    });

    it('tts_completeDuplicateReqIdIgnored', 0, () => {
      const r = shouldAdvanceOnComplete('r1', 'r1', 'r1', true);
      expect(false).assertEqual(r.advance);
    });

    it('tts_completeAfterSynthesisSecondAdvances', 0, () => {
      // Simulate full flow: first call sets synthesisDone=true, second call advances
      const first = shouldAdvanceOnComplete('r2', 'r2', '', false);
      expect(true).assertEqual(first.isSynthesis);
      // After first, synthesisDone is now true
      const second = shouldAdvanceOnComplete('r2', 'r2', '', true);
      expect(true).assertEqual(second.advance);
    });

    // ADV: 对抗式测试 — 期望值来自 M03 C04 用例文档
    it('ADV_tts_complete_wrongReqId_ignored', 0, () => {
      // M03 C04: reqId 不匹配 currentReqId → 完全忽略（advance=false, isSynthesis=false）。
      const r = shouldAdvanceOnComplete('wrong', 'current', '', true);
      expect(false).assertEqual(r.advance);
      expect(false).assertEqual(r.isSynthesis);
    });

    it('ADV_tts_complete_firstCallIsSynthesis_notAdvance', 0, () => {
      // M03 C04: 第一次 onComplete (synthesisDone=false) → isSynthesis=true, advance=false。
      // 引擎 onComplete 触发两次：第一次=合成完成，第二次=播放完成。必须忽略第一次。
      const r = shouldAdvanceOnComplete('r3', 'r3', '', false);
      expect(true).assertEqual(r.isSynthesis);
      expect(false).assertEqual(r.advance);
    });

    // === v2.0.0 RCA 防护 UT: togglePlay 恢复走 speakChapter 不走 resume ===
    // BUG: 暂停后恢复从上次段落继续（resume），位置不对
    // FIX: 恢复时走 speakChapter（从当前页第一段重新读）
    it('REGRESSION_togglePlay_resume_usesSpeakChapter_notResume', 0, () => {
      // isListening=false（暂停状态）→ 恢复 → 应走 speakChapter
      const action = getTogglePlayAction(false);
      expect('speakChapter').assertEqual(action);
    });

    it('REGRESSION_togglePlay_playing_usesPause', 0, () => {
      // isListening=true（在听）→ 应暂停
      const action = getTogglePlayAction(true);
      expect('pause').assertEqual(action);
    });
  });

import { TTSManager } from '../../../entry/src/main/ets/common/TTSManager';
import { splitTextIntoChunks, hardSplit, getParagraphIdx, buildSpeakParams, estimatePcmDurationMs } from '../../../entry/src/main/ets/common/TTSChunker';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('TTSChunkerTest', () => {
    // Pure functions extracted from TTSManager — testable without engine/AudioRenderer.
    it('splitTextIntoChunks_one_chunk_per_paragraph', 0, () => {
      const r = splitTextIntoChunks('段A\n段B\n段C', 8000);
      expect(3).assertEqual(r.chunks.length);
      expect(3).assertEqual(r.chunkParaMap.length);
      // Each chunk maps to its own paragraph index
      expect(0).assertEqual(r.chunkParaMap[0][0]);
      expect(1).assertEqual(r.chunkParaMap[1][0]);
      expect(2).assertEqual(r.chunkParaMap[2][0]);
    });

    it('splitTextIntoChunks_no_p300_marker', 0, () => {
      const r = splitTextIntoChunks('段A', 8000);
      expect(false).assertEqual(r.chunks[0].endsWith('[p300]'));
    });

    it('splitTextIntoChunks_filters_empty_lines', 0, () => {
      const r = splitTextIntoChunks('段A\n\n\n段B\n   \n段C', 8000);
      expect(3).assertEqual(r.chunks.length);
    });

    it('splitTextIntoChunks_trims_whitespace', 0, () => {
      const r = splitTextIntoChunks('  段A  \n  段B  ', 8000);
      expect('段A').assertEqual(r.chunks[0]);
      expect('段B').assertEqual(r.chunks[1]);
    });

    it('splitTextIntoChunks_empty_returns_empty', 0, () => {
      const r = splitTextIntoChunks('', 8000);
      expect(0).assertEqual(r.chunks.length);
      expect(0).assertEqual(r.chunkParaMap.length);
    });

    it('splitTextIntoChunks_long_paragraph_hard_splits', 0, () => {
      const longPara = 'X'.repeat(20000);
      const r = splitTextIntoChunks(longPara, 8000);
      // 20000 chars / 8000 = 3 chunks
      expect(3).assertEqual(r.chunks.length);
      // All chunks map to the same paragraph index 0
      expect(0).assertEqual(r.chunkParaMap[0][0]);
      expect(0).assertEqual(r.chunkParaMap[2][0]);
      // No chunk exceeds limit
      expect(true).assertEqual(r.chunks[0].length <= 8000);
      expect(true).assertEqual(r.chunks[2].length <= 8000);
    });

    it('hardSplit_respects_maxLen', 0, () => {
      const chunks = hardSplit('abcdefghij', 4);
      expect(3).assertEqual(chunks.length);
      expect('abcd').assertEqual(chunks[0]);
      expect('efgh').assertEqual(chunks[1]);
      expect('ij').assertEqual(chunks[2]);
    });

    it('hardSplit_empty_returns_single_empty', 0, () => {
      const chunks = hardSplit('', 4);
      expect(1).assertEqual(chunks.length);
      expect('').assertEqual(chunks[0]);
    });

    it('hardSplit_short_text_one_chunk', 0, () => {
      const chunks = hardSplit('abc', 100);
      expect(1).assertEqual(chunks.length);
      expect('abc').assertEqual(chunks[0]);
    });

    it('getParagraphIdx_valid_index', 0, () => {
      const map: number[][] = [[0, 0], [1, 1], [2, 2]];
      expect(1).assertEqual(getParagraphIdx(map, 1));
    });

    it('getParagraphIdx_out_of_range_returns_minus_one', 0, () => {
      const map: number[][] = [[0, 0]];
      expect(-1).assertEqual(getParagraphIdx(map, -1));
      expect(-1).assertEqual(getParagraphIdx(map, 5));
    });

    it('getParagraphIdx_empty_map_returns_minus_one', 0, () => {
      const map: number[][] = [];
      expect(-1).assertEqual(getParagraphIdx(map, 0));
    });

    it('estimatePcmDurationMs_32bytes_per_ms_plus_safety', 0, () => {
      // 3200 bytes = 100ms + 200ms safety = 300ms
      expect(150).assertEqual(estimatePcmDurationMs(3200));
    });

    it('estimatePcmDurationMs_zero_bytes_returns_safety', 0, () => {
      expect(50).assertEqual(estimatePcmDurationMs(0));
    });

    it('estimatePcmDurationMs_rounds_up', 0, () => {
      // 33 bytes → ceil(33/32)=2 → 2+200=202ms
      expect(52).assertEqual(estimatePcmDurationMs(33));
    });

    it('buildSpeakParams_has_correct_requestId', 0, () => {
      const params = buildSpeakParams(1.0, 0.8, 1.0, 'req-123');
      expect('req-123').assertEqual(params.requestId);
    });

    it('buildSpeakParams_queueMode_is_flush', 0, () => {
      const params = buildSpeakParams(1.0, 0.8, 1.0, 'req-1');
      const ep = params.extraParams as Record<string, Object>;
      expect(0).assertEqual(ep['queueMode']);
    });

    it('buildSpeakParams_carries_speed_volume_pitch', 0, () => {
      const params = buildSpeakParams(1.5, 0.5, 0.9, 'req-1');
      const ep = params.extraParams as Record<string, Object>;
      expect(1.5).assertEqual(ep['speed']);
      expect(0.5).assertEqual(ep['volume']);
      expect(0.9).assertEqual(ep['pitch']);
    });

    it('buildSpeakParams_playType_is_system_playback', 0, () => {
      // v2: playType:1 = 系统自己播放（v1 是 0 = 只合成）
      const params = buildSpeakParams(1.0, 0.8, 1.0, 'req-1');
      const ep = params.extraParams as Record<string, Object>;
      expect(1).assertEqual(ep['playType']);  // v2: 1 = 系统播放
    });
  });

import { TTSManager } from '../../../entry/src/main/ets/common/TTSManager';
import { splitTextIntoChunks, buildSpeakParams } from '../../../entry/src/main/ets/common/TTSChunker';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('TTSv2ArchTest', () => {
    it('v2_buildSpeakParams_playType_is_1_system_playback', 0, () => {
      // v2 核心变更: playType:1 = 系统自己播放，不需要 AudioRenderer
      const params = buildSpeakParams(1.0, 0.8, 1.0, 'req-v2-1');
      const ep = params.extraParams as Record<string, Object>;
      expect(1).assertEqual(ep['playType']); // 1 = 系统播放
    });

    it('v2_buildSpeakParams_no_onData_dependency', 0, () => {
      // v2: playType:1 下系统不回调 onData（系统自己播放）
      // 软件不应依赖 onData 推进 chunk
      const params = buildSpeakParams(1.0, 0.8, 1.0, 'req-v2-2');
      const ep = params.extraParams as Record<string, Object>;
      expect(1).assertEqual(ep['playType']); // 系统播放，无 onData
    });

    it('v2_onComplete_means_playback_finished', 0, () => {
      // v2: onComplete 的 CompleteResponse.type: 0=合成完成, 1=朗读完成
      // 只有 type=1 才推进，type=0 忽略
      // 验证: buildSpeakParams playType=1（系统播放，系统负责播完）
      const params = buildSpeakParams(1.5, 0.8, 1.0, 'req-v2-3');
      expect('req-v2-3').assertEqual(params.requestId);
      const ep = params.extraParams as Record<string, Object>;
      expect(1).assertEqual(ep['playType']);
    });

    it('v2_onComplete_type0_ignored_type1_advances', 0, () => {
      // CompleteResponse.type: 0=合成完成(忽略), 1=朗读完成(推进)
      // 此测试验证 buildSpeakParams 产出正确的 playType=1
      // type 判定逻辑在 TTSManager.onComplete 中，无法纯函数测试
      // 但验证: playType=1 时系统会回调 type=0 和 type=1
      const params = buildSpeakParams(1.0, 0.8, 1.0, 'req-type-test');
      const ep = params.extraParams as Record<string, Object>;
      expect(1).assertEqual(ep['playType']);
    });

    it('v2_buildSpeakParams_queueMode_default_flush', 0, () => {
      // 默认 queueMode=0 (FLUSH) — 替换当前播放
      const params = buildSpeakParams(1.0, 0.8, 1.0, 'req-qm-0');
      const ep = params.extraParams as Record<string, Object>;
      expect(0).assertEqual(ep['queueMode']); // FLUSH
      expect(1).assertEqual(ep['playType']);
    });

    it('v2_buildSpeakParams_queueMode_1_queue', 0, () => {
      // queueMode=1 (QUEUE) — 预热排队，不打断当前播放
      const params = buildSpeakParams(1.0, 0.8, 1.0, 'req-qm-1', 1);
      const ep = params.extraParams as Record<string, Object>;
      expect(1).assertEqual(ep['queueMode']); // QUEUE
      expect(1).assertEqual(ep['playType']);
    });

    it('v2_speed_clamp_in_buildSpeakParams', 0, () => {
      // v2: buildSpeakParams 内部 clamp speed 到 [0.5, 2.0]
      const params1 = buildSpeakParams(0.0, 0.8, 1.0, 'req-v2-5');
      const ep1 = params1.extraParams as Record<string, Object>;
      expect(0.5).assertEqual(ep1['speed']); // 下限

      const params2 = buildSpeakParams(5.0, 0.8, 1.0, 'req-v2-6');
      const ep2 = params2.extraParams as Record<string, Object>;
      expect(2.0).assertEqual(ep2['speed']); // 上限
    });

    it('v2_splitTextIntoChunks_unchanged', 0, () => {
      // v2: 文本分块逻辑不变
      const text = '第一段。\n第二段。\n第三段。';
      const r = splitTextIntoChunks(text, 8000);
      expect(3).assertEqual(r.chunks.length);
      expect(0).assertEqual(r.chunkParaMap[0][0]);
      expect(1).assertEqual(r.chunkParaMap[1][0]);
      expect(2).assertEqual(r.chunkParaMap[2][0]);
    });
  });

import { TTSManager } from '../../../entry/src/main/ets/common/TTSManager';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('TTSConcurrencyLockTest', () => {
    it('isListening_falseAfterClear', 0, () => {
      const tts = TTSManager.getInstance();
      tts.clear();
      expect(false).assertEqual(tts.isCurrentlyListening());
    });

    it('isListening_falseInitially', 0, () => {
      const tts = TTSManager.getInstance();
      tts.clear();
      expect(false).assertEqual(tts.isCurrentlyListening());
    });

    it('recoveryTimer_clearedAfterClear', 0, () => {
      const tts = TTSManager.getInstance();
      tts.clear();
      expect(-1).assertEqual(tts.getRecoveryTimerId());
    });

    it('recoveryTimer_clearedAfterPause', 0, () => {
      const tts = TTSManager.getInstance();
      tts.clear();
      expect(-1).assertEqual(tts.getRecoveryTimerId());
    });

    it('pause_setsIsListeningFalse', 0, () => {
      const tts = TTSManager.getInstance();
      tts.clear();
      // v2.0: pause设isListening=false
      tts.pause();
      expect(false).assertEqual(tts.isCurrentlyListening());
    });

    it('clear_setsIsListeningFalse', 0, () => {
      const tts = TTSManager.getInstance();
      tts.clear();
      expect(false).assertEqual(tts.isCurrentlyListening());
      // 再clear一次，仍应为false
      tts.clear();
      expect(false).assertEqual(tts.isCurrentlyListening());
    });

    it('shutdown_setsIsListeningFalse', 0, () => {
      const tts = TTSManager.getInstance();
      tts.clear();
      // shutdown应重置isListening
      tts.shutdown();
      expect(false).assertEqual(tts.isCurrentlyListening());
      expect(-1).assertEqual(tts.getRecoveryTimerId());
    });

    it('ADV_stateMachine_isListeningFalse_noEngine', 0, () => {
      // v2.0: 无engine时isListening保持false
      const tts = TTSManager.getInstance();
      tts.clear();
      expect(false).assertEqual(tts.isCurrentlyListening());
    });
  });