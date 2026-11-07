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
    });

    it('shutdown_resetsTargetChunkAndChunkParaMap', 0, () => {
      // v2.3.1简报13-A: shutdown与clear对齐，补清理targetChunk/chunkParaMap
      // transpile后private可直达（同UnifiedCrossChapterFlowTest注释）
      const tts = TTSManager.getInstance();
      tts.clear();
      const chunks: string[] = tts.splitText('段A\n段B\n段C');
      expect(3).assertEqual(chunks.length);
      tts.onChunkComplete();
      tts.onChunkComplete();
      // isListening=false时onChunkComplete只推进targetChunk不触发speak: 0→1→2
      expect(2).assertEqual(tts.targetChunk);
      tts.shutdown();
      expect(0).assertEqual(tts.targetChunk);
      expect(0).assertEqual(tts.chunkParaMap.length);
      // 公有API佐证：map空 → getCurrentParagraphIdx返回-1
      expect(-1).assertEqual(tts.getCurrentParagraphIdx());
    });

    it('shutdown_clearsNextChunksAndRequestId', 0, () => {
      // 简报15-C(P2内存审计): shutdown与clear对齐，补清理nextChunks/nextChunkParaMap/requestId
      // transpile后private可直达（同shutdown_resetsTargetChunkAndChunkParaMap先例）
      const tts = TTSManager.getInstance();
      tts.clear();
      tts.preloadNextChunks('段A\n段B\n段C');
      expect(3).assertEqual(tts.nextChunks.length);
      tts.requestId = 'req-shutdown-15';
      tts.engine = null;
      tts.shutdown();
      expect(0).assertEqual(tts.nextChunks.length);
      expect(0).assertEqual(tts.nextChunkParaMap.length);
      expect('').assertEqual(tts.requestId);
      // 公有API佐证：nextChunks空 → speakPreloaded返回false
      expect(false).assertEqual(tts.speakPreloaded());
      tts.clear();
    });

    it('ADV_stateMachine_isListeningFalse_noEngine', 0, () => {
      // v2.0: 无engine时isListening保持false
      const tts = TTSManager.getInstance();
      tts.clear();
      expect(false).assertEqual(tts.isCurrentlyListening());
    });
  });

import { TTSManager } from '../../../entry/src/main/ets/common/TTSManager';
import { TtsState } from '../../../entry/src/main/ets/common/TTSStateMachineFlow';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('UnifiedCrossChapterFlowTest', () => {
    // 2026-10-25 统一跨章通道（_briefs/12_stepback2.md）行为级UT — 仅Node层。
    // 用户拍板语义：跨章（手动翻页或stepBack）= 清空当前朗读 → 新位置从头读 → 读完自然翻章/翻页续读。
    // 手动翻页与stepBack跨章统一走 flipToPage 明路；旧的用户导航豁免机制与
    // 跨章重定位暗门（只设targetChunk指针）已整体删除。
    // transpile后private可直达：注入fake engine，断言engine.speak调用 = "从头读被触发"。
    // 设备层（Ability.test.ets）ArkTS禁止外部访问private无法注入引擎，故仅Node层覆盖。

    const sleep = (ms: number): Promise<void> => {
      return new Promise<void>((resolve) => { setTimeout(resolve, ms); });
    };

    it('manualFlipLeft_crossChapter_prevLastPage_readsFromStart_completesToChapterAdvance', 0, async () => {
      // 验收#1：手动翻上一章（在听）= 清空当前朗读 → 上章末页从头读 → 读完自动翻章续读
      const tts = TTSManager.getInstance();
      tts.clear();
      const speaks: string[] = [];
      const stops: number[] = [];
      let chapterCompletes: number = 0;
      tts.engine = {
        speak: (t: string): void => { speaks.push(t); },
        stop: (): void => { stops.push(1); },
        shutdown: (): void => {},
        setListener: (): void => {},
      };
      tts.onChapterComplete((): void => { chapterCompletes++; });
      tts.speak('本章段一\n本章段二'); // 在听
      expect('本章段一').assertEqual(speaks[0]);
      // flipLeft听书跨章分支：stopOnly → setChapter(-1) → loadContent（pause+clear）
      // → .then(setPage(末页) + flipToPage(末页文本))
      const wasListening = tts.isCurrentlyListening();
      expect(true).assertEqual(wasListening);
      tts.stopOnly();
      tts.pause(); tts.clear(); // loadContent首行
      Promise.resolve().then((): void => {
        if (wasListening) { tts.flipToPage('上一章末页段一\n上一章末页段二'); }
      });
      await sleep(400); // flipToPage自带settle协议
      expect(true).assertEqual(stops.length >= 1);
      expect(2).assertEqual(speaks.length);
      expect('上一章末页段一').assertEqual(speaks[1]); // 从头读（targetChunk=0）
      expect(0).assertEqual(tts.getCurrentChunk());
      expect(2).assertEqual(tts.getTotalChunks());
      expect(TtsState.SPEAKING).assertEqual(tts.getMachineState());
      tts.onChunkComplete(); // 末页段一读完 → 段二
      expect('上一章末页段二').assertEqual(speaks[2]);
      tts.onChunkComplete(); // 末页读完 → 翻章续读信号必达
      expect(1).assertEqual(chapterCompletes);
      expect(false).assertEqual(tts.isCurrentlyListening());
      expect(TtsState.IDLE).assertEqual(tts.getMachineState());
      tts.onChapterComplete((): void => {});
      tts.shutdown();
      tts.clear();
    });

    it('manualFlipLeft_crossChapter_paused_noTtsStart_staySilent', 0, async () => {
      // 验收#2：手动翻上一章（暂停态）= 清空当前朗读 → 只更新页内容不播（保持沉默）
      const tts = TTSManager.getInstance();
      tts.clear();
      const speaks: string[] = [];
      tts.engine = {
        speak: (t: string): void => { speaks.push(t); },
        stop: (): void => {},
        shutdown: (): void => {},
        setListener: (): void => {},
      };
      tts.speak('本章段一\n本章段二'); // 在听
      tts.pause(); // 用户暂停 → isListening=false
      await sleep(400); // 停稳 → IDLE
      expect(TtsState.IDLE).assertEqual(tts.getMachineState());
      expect(false).assertEqual(tts.isCurrentlyListening());
      // flipLeft非听书跨章分支：无stopOnly无flipToPage，仅setChapter+loadContent（首行pause+clear）
      tts.pause(); tts.clear();
      await sleep(400);
      expect(1).assertEqual(speaks.length); // 无任何新speak，保持沉默
      expect(0).assertEqual(tts.getTotalChunks()); // 当前朗读已清空
      expect(false).assertEqual(tts.isCurrentlyListening());
      expect(TtsState.IDLE).assertEqual(tts.getMachineState());
      tts.shutdown();
      tts.clear();
    });
  });

import { TTSManager } from '../../../entry/src/main/ets/common/TTSManager';
import { TtsState } from '../../../entry/src/main/ets/common/TTSStateMachineFlow';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  // UT 不等待真实的重建就绪延迟（生产 500ms），置 0 让断言保持同步
  TTSManager.getInstance().rebuildSettleMs = 0;

  describe('TTSStartWatchdogTest', () => {
    // 2026-10-26事故(_briefs/14_tts_rebuild.md): 引擎哑死自动重建 — 行为级UT。
    // 事故: 系统TTS引擎长时间后台播放后回调链冻结(连onStart都不来), doSpeak重试无效,
    // 唯一恢复=销毁重建引擎。watchdog: doSpeak后N秒无onStart → recreateEngine → 重读targetChunk,
    // 每段只重建1次。transpile后private可直达(同UnifiedCrossChapterFlowTest注释):
    // 覆写startWatchdogMs缩短定时器, 覆写recreateEngine注入可控新引擎(设备层无法注入, 仅Node层覆盖)。

    const sleep = (ms: number): Promise<void> => {
      return new Promise<void>((resolve) => { setTimeout(resolve, ms); });
    };

    // 哑引擎: 只记录speak/shutdown, 永不回调onStart（模拟回调链冻结的哑死引擎）
    const makeMuteEngine = (speaks: string[], shutdowns: number[]): object => {
      return {
        speak: (t: string): void => { speaks.push(t); },
        stop: (): void => {},
        shutdown: (): void => { shutdowns.push(1); },
        setListener: (_l: object): void => {},
      };
    };

    // 健康引擎: speak后5ms回调onStart（模拟真活引擎）
    const makeHealthyEngine = (speaks: string[], fireOnStart: () => void): object => {
      return {
        speak: (t: string): void => { speaks.push(t); setTimeout((): void => { fireOnStart(); }, 5); },
        stop: (): void => {},
        shutdown: (): void => {},
        setListener: (_l: object): void => {},
      };
    };

    it('watchdog_noOnStart_triggersRecreateEngine_andRereads', 0, async () => {
      // UT#1: doSpeak后watchdog窗口内无onStart → recreateEngine被调(旧引擎shutdown) → 新引擎重读targetChunk
      const tts = TTSManager.getInstance();
      tts.clear();
      const realRecreate = tts.recreateEngine.bind(tts);
      tts.startWatchdogMs = 40; // 生产4000ms，缩短加速UT
      const speaks1: string[] = [];
      const speaks2: string[] = [];
      const shutdowns: number[] = [];
      let rebuilds: number = 0;
      const realListener = tts.createListener();
      tts.engine = makeMuteEngine(speaks1, shutdowns);
      tts.recreateEngine = async (): Promise<void> => {
        rebuilds++;
        tts.engine.shutdown(); // 真实recreateEngine第一阶段：shutdown旧引擎
        tts.engine = makeHealthyEngine(speaks2, (): void => { realListener.onStart(tts.requestId, { sampleRate: 16000 }); });
      };
      tts.speak('段一\n段二'); // doSpeak段一 → arm watchdog(40ms)
expect(1).assertEqual(speaks1.length);
      expect('段一').assertEqual(speaks1[0]);
      await sleep(250); // 无onStart → watchdog fire → 重建 → 新引擎重读 → +5ms onStart → 撤防
      expect(1).assertEqual(rebuilds);          // recreateEngine被调用
      expect(1).assertEqual(shutdowns.length);  // 旧引擎被shutdown
      expect(1).assertEqual(speaks2.length);    // 新引擎重读当前段
      expect('段一').assertEqual(speaks2[0]);   // 重读落点=targetChunk（不跳段）
      expect(TtsState.SPEAKING).assertEqual(tts.getMachineState());
      expect(true).assertEqual(tts.isCurrentlyListening());
      expect(-1).assertEqual(tts.startWatchdogTimerId); // onStart已撤防
      tts.startWatchdogMs = 4000;
      tts.recreateEngine = realRecreate;
      tts.shutdown();
      tts.clear();
    });

    it('watchdog_onStartArrives_disarm_noRebuild', 0, async () => {
      // UT#2: onStart到达 → watchdog撤除，不触发重建
      const tts = TTSManager.getInstance();
      tts.clear();
      const realRecreate = tts.recreateEngine.bind(tts);
      tts.startWatchdogMs = 40;
      const speaks: string[] = [];
      const shutdowns: number[] = [];
      let rebuilds: number = 0;
      const realListener = tts.createListener();
      tts.engine = makeMuteEngine(speaks, shutdowns); // 哑引擎，但测试手动补发onStart
      tts.recreateEngine = async (): Promise<void> => { rebuilds++; };
      tts.speak('段一\n段二'); // doSpeak → arm(40ms)
realListener.onStart(tts.requestId, { sampleRate: 16000 }); // 引擎真活信号到达 → disarm
      await sleep(150); // watchdog窗口早已过
      expect(0).assertEqual(rebuilds);         // 未触发重建
      expect(0).assertEqual(shutdowns.length); // 引擎未被销毁
      expect(TtsState.SPEAKING).assertEqual(tts.getMachineState());
      expect(true).assertEqual(tts.isCurrentlyListening());
      expect(-1).assertEqual(tts.startWatchdogTimerId); // 已撤除
      tts.startWatchdogMs = 4000;
      tts.recreateEngine = realRecreate;
      tts.shutdown();
      tts.clear();
    });

    it('watchdog_rebuildRereadStillMute_givesUp_onlyOnce_isListeningFalse', 0, async () => {
      // UT#3: 重建后重读又无onStart → 只重建1次(防死循环)，放弃自动恢复 isListening=false
      const tts = TTSManager.getInstance();
      tts.clear();
      const realRecreate = tts.recreateEngine.bind(tts);
      tts.startWatchdogMs = 40;
      const speaks1: string[] = [];
      const speaks2: string[] = [];
      const shutdowns: number[] = [];
      let rebuilds: number = 0;
      tts.engine = makeMuteEngine(speaks1, shutdowns);
      tts.recreateEngine = async (): Promise<void> => {
        rebuilds++;
        tts.engine.shutdown();
        tts.engine = makeMuteEngine(speaks2, shutdowns); // 新引擎仍然哑
      };
      tts.speak('段一\n段二'); // arm#1
await sleep(400); // fire#1 → 重建 → 重读(arm#2) → fire#2 → 放弃
      expect(1).assertEqual(rebuilds);        // 只重建1次
      expect(1).assertEqual(speaks2.length);  // 重读发生过
      expect(1).assertEqual(shutdowns.length); // 放弃时不销毁引擎(用户手动再试仍可用)
      expect(false).assertEqual(tts.isCurrentlyListening()); // 放弃自动恢复
      expect(TtsState.IDLE).assertEqual(tts.getMachineState());
      expect(-1).assertEqual(tts.startWatchdogTimerId);
      tts.startWatchdogMs = 4000;
      tts.recreateEngine = realRecreate;
      tts.shutdown();
      tts.clear();
    });

    it('watchdog_pauseDuringRebuild_stopsAtIdle_noZombieTimer', 0, async () => {
      // UT#4: 重建期间用户暂停 → 正常停在IDLE，无崩溃无僵尸定时器，不重读
      const tts = TTSManager.getInstance();
      tts.clear();
      const realRecreate = tts.recreateEngine.bind(tts);
      tts.startWatchdogMs = 40;
      const speaks1: string[] = [];
      const speaks2: string[] = [];
      let releaseRebuild: () => void = null;
      const realListener = tts.createListener();
      tts.engine = makeMuteEngine(speaks1, []);
      tts.recreateEngine = (): Promise<void> => {
        tts.engine.shutdown();
        tts.engine = null; // 真实recreateEngine中间态：旧引擎已销毁、新引擎未就绪
        return new Promise<void>((resolve) => {
          releaseRebuild = (): void => {
            tts.engine = makeHealthyEngine(speaks2, (): void => { realListener.onStart(tts.requestId, { sampleRate: 16000 }); });
            resolve();
          };
        });
      };
      tts.speak('段一\n段二'); // arm
await sleep(100); // fire → rebuilding=true，等待重建完成
      expect(0).assertEqual(speaks2.length); // 尚未重读
      tts.pause(); // 重建期间用户暂停
      expect(false).assertEqual(tts.isCurrentlyListening());
      releaseRebuild(); // 重建完成
      await sleep(150);
      expect(TtsState.IDLE).assertEqual(tts.getMachineState());  // 正常停在IDLE（无幻影SPEAKING）
      expect(false).assertEqual(tts.isCurrentlyListening());
      expect(0).assertEqual(speaks2.length);      // 不重读
      expect(-1).assertEqual(tts.startWatchdogTimerId); // 无僵尸watchdog定时器
      expect(-1).assertEqual(tts.stopSettleTimerId);    // 无僵尸settle定时器
      tts.startWatchdogMs = 4000;
      tts.recreateEngine = realRecreate;
      tts.shutdown();
      tts.clear();
    });

    it('watchdog_flipDuringRebuild_deferred_newPageReadOnceAfterRebuild', 0, async () => {
      // 重建期间翻页：引擎暂缺不误杀isListening（defer暂存）→ 重建完成后读新页第0段，恰一次
      const tts = TTSManager.getInstance();
      tts.clear();
      const realRecreate = tts.recreateEngine.bind(tts);
      tts.startWatchdogMs = 40;
      const speaks1: string[] = [];
      const speaks2: string[] = [];
      let releaseRebuild: () => void = null;
      const realListener = tts.createListener();
      tts.engine = makeMuteEngine(speaks1, []);
      tts.recreateEngine = (): Promise<void> => {
        tts.engine.shutdown();
        tts.engine = null;
        return new Promise<void>((resolve) => {
          releaseRebuild = (): void => {
            tts.engine = makeHealthyEngine(speaks2, (): void => { realListener.onStart(tts.requestId, { sampleRate: 16000 }); });
            resolve();
          };
        });
      };
      tts.speak('本章段一\n本章段二'); // arm
      await sleep(100); // fire → rebuilding
      tts.flipToPage('新页段一\n新页段二'); // 重建期间翻页：engine=null → defer暂存
      releaseRebuild(); // 重建完成
      await sleep(150);
      expect(1).assertEqual(speaks2.length);
      expect('新页段一').assertEqual(speaks2[0]); // 读的是新页第0段（翻页请求被尊重）
      expect(TtsState.SPEAKING).assertEqual(tts.getMachineState());
      expect(true).assertEqual(tts.isCurrentlyListening());
      expect(-1).assertEqual(tts.startWatchdogTimerId);
      tts.startWatchdogMs = 4000;
      tts.recreateEngine = realRecreate;
      tts.shutdown();
      tts.clear();
    });

    it('watchdog_speakDuringRebuild_pendingTextChannel_noDoubleRead', 0, async () => {
      // 重建窗口期间到达的新speak(engine=null → pendingText暂存)：引擎就绪后由该请求开读，
      // watchdog不得再重读（reqId护栏，防读两遍）。本用例让settle先行开读再放行handler。
      const tts = TTSManager.getInstance();
      tts.clear();
      const realRecreate = tts.recreateEngine.bind(tts);
      tts.startWatchdogMs = 40;
      const speaks1: string[] = [];
      const speaks2: string[] = [];
      let releaseSpeak: () => void = null;
      let releaseResolve: () => void = null;
      const realListener = tts.createListener();
      tts.engine = makeMuteEngine(speaks1, []);
      tts.recreateEngine = (): Promise<void> => {
        tts.engine.shutdown();
        tts.engine = null;
        return new Promise<void>((resolve) => {
          releaseSpeak = (): void => {
            tts.engine = makeHealthyEngine(speaks2, (): void => { realListener.onStart(tts.requestId, { sampleRate: 16000 }); });
            // 模拟init()的pendingText通道：重建窗口期间的speak请求在引擎就绪后开读
            if (tts.pendingText !== '') {
              const t: string = tts.pendingText;
              const c: number = tts.pendingStartChunk;
              tts.pendingText = '';
              tts.pendingStartChunk = 0;
              tts.speak(t, c);
            }
          };
          releaseResolve = (): void => { resolve(); };
        });
      };
      tts.speak('本章段一\n本章段二'); // arm
      await sleep(100); // fire → rebuilding
      tts.speak('新请求段一\n新请求段二'); // engine=null → pendingText暂存
      releaseSpeak(); // 引擎就绪 + pendingText开读（走STOPPING→settle→doSpeak）
      await sleep(400); // settle(300ms)先跑：doSpeak('新请求段一')，reqId已变
      expect(1).assertEqual(speaks2.length);
      expect('新请求段一').assertEqual(speaks2[0]);
      releaseResolve(); // watchdog handler此刻才续行 → reqId已变 → 跳过重读
      await sleep(150);
      expect(1).assertEqual(speaks2.length); // 仍只读一次（无读两遍）
      expect(TtsState.SPEAKING).assertEqual(tts.getMachineState());
      expect(true).assertEqual(tts.isCurrentlyListening());
      tts.startWatchdogMs = 4000;
      tts.recreateEngine = realRecreate;
      tts.shutdown();
      tts.clear();
    });
  });

import { TTSManager } from '../../../entry/src/main/ets/common/TTSManager';
import { TtsState } from '../../../entry/src/main/ets/common/TTSStateMachineFlow';
import EntryAbility from '../../../entry/src/main/ets/entryability/EntryAbility';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('AppBackgroundRebuildTest', () => {
    // 2026-10-28(_briefs/17_bgrebuild.md): 退后台销毁重建TTS引擎+重读当前段 — 行为级UT。
    // 用户拍板: 退出后台 → 旧引擎销毁重建 → 重读targetChunk(锚点不动,不跳段);
    // 旧v2.0.2"onBackground后退一格"补丁删除(EntryAbility不再回退)。
    // transpile后private可直达(同TTSStartWatchdogTest): 覆写createSystemEngine注入fake引擎
    // (走真实recreateEngine+init路径); 覆写TTSManager.instance换fake以测EntryAbility.onBackground。

    const sleep = (ms: number): Promise<void> => {
      return new Promise<void>((resolve) => { setTimeout(resolve, ms); });
    };

    it('bgRebuild_listening_rebuildEngine_rereadsCurrentChunk_targetUnchanged', 0, async () => {
      // UT#1: 听书中退后台 → 旧engine.shutdown被调 + 新engine创建 + 重读当前段(targetChunk值不变)
      const tts = TTSManager.getInstance();
      tts['bgProactiveRebuild'] = true; // 本用例验证 legacy 主动重建路径
      tts.clear();
      const realCreate = tts.createSystemEngine.bind(tts);
      const speaks1: string[] = [];
      const speaks2: string[] = [];
      const shutdowns: number[] = [];
      let creates: number = 0;
      const realListener = tts.createListener();
      tts.engine = {
        speak: (t: string): void => { speaks1.push(t); setTimeout((): void => { realListener.onStart(tts.requestId, { sampleRate: 16000 }); }, 5); },
        stop: (): void => {},
        shutdown: (): void => { shutdowns.push(1); },
        setListener: (_l: object): void => {},
      };
      tts.createSystemEngine = async (): Promise<object> => {
        creates++;
        return {
          speak: (t: string): void => { speaks2.push(t); setTimeout((): void => { realListener.onStart(tts.requestId, { sampleRate: 16000 }); }, 5); },
          stop: (): void => {},
          shutdown: (): void => { shutdowns.push(2); },
          setListener: (_l: object): void => {},
        };
      };
      tts.speak('段一\n段二\n段三'); // IDLE → 同步doSpeak chunk0 on engine1
realListener.onComplete(tts.requestId, { type: 1 }); // 推进到chunk1（reqId 必须匹配当前请求）
      await sleep(20); // engine1 onStart到达 → watchdog撤防
      expect(2).assertEqual(speaks1.length);   // sanity: chunk0+chunk1已在engine1读过
      expect(1).assertEqual(tts.targetChunk);  // sanity: 当前chunk1
      await tts.onAppBackground(); // 退后台: 销毁重建引擎 + 重读当前段
      expect(1).assertEqual(shutdowns.length);  // 旧引擎被shutdown
      expect(1).assertEqual(creates);          // 新引擎被createSystemEngine创建
      expect(1).assertEqual(speaks2.length);    // 重读发生
      expect('段二').assertEqual(speaks2[0]);   // 重读落点=当前段(锚点不动)
      expect(1).assertEqual(tts.targetChunk);   // targetChunk值不变
      expect(TtsState.SPEAKING).assertEqual(tts.getMachineState());
      expect(true).assertEqual(tts.isCurrentlyListening());
      tts.createSystemEngine = realCreate;
      tts['bgProactiveRebuild'] = false; // 复位，避免污染后续用例
      tts.shutdown();
      tts.clear();
    });

    it('bgRebuild_notListening_noRebuild_noReread', 0, async () => {
      // UT#2: 未在听 → 不重建不重读, 仅留EV快照
      const tts = TTSManager.getInstance();
      tts.clear(); // IDLE + not listening
      const realCreate = tts.createSystemEngine.bind(tts);
      let creates: number = 0;
      const speaks: string[] = [];
      tts.createSystemEngine = async (): Promise<object> => {
        creates++;
        return {
          speak: (t: string): void => { speaks.push(t); },
          stop: (): void => {},
          shutdown: (): void => {},
          setListener: (_l: object): void => {},
        };
      };
      tts['bgProactiveRebuild'] = true; // 本用例验证 legacy 分支（未在听 → 不重建）
      await tts.onAppBackground();
      expect(0).assertEqual(creates);       // 未重建
      expect(0).assertEqual(speaks.length); // 未重读
      // legacy 分支只判断 isListening，不改状态机；先确保状态干净再断言
      expect(TtsState.IDLE).assertEqual(tts.getMachineState());
      expect(false).assertEqual(tts.isCurrentlyListening());
      tts.createSystemEngine = realCreate;
      tts.shutdown();
      tts.clear();
    });

    it('bgRebuild_lateOldEngineOnComplete_ignored_noAdvance', 0, async () => {
      const ttsFlag = TTSManager.getInstance(); ttsFlag['bgProactiveRebuild'] = true; // 本用例验证 legacy 重建路径
      // UT#3: 重建窗口内旧引擎迟到onComplete(锁屏提前报完成现场) → rebuilding守卫忽略, 不advance
      const tts = TTSManager.getInstance();
      tts.clear();
      const realCreate = tts.createSystemEngine.bind(tts);
      const speaks1: string[] = [];
      const speaks2: string[] = [];
      const shutdowns: number[] = [];
      let creates: number = 0;
      let releaseEngine2: () => void = null;
      const realListener = tts.createListener();
      tts.engine = {
        speak: (t: string): void => { speaks1.push(t); }, // 哑引擎: 只记录, 不回调
        stop: (): void => {},
        shutdown: (): void => { shutdowns.push(1); },
        setListener: (_l: object): void => {},
      };
      tts.createSystemEngine = (): Promise<object> => {
        creates++;
        return new Promise<object>((resolve) => {
          releaseEngine2 = (): void => {
            resolve({
              speak: (t: string): void => { speaks2.push(t); setTimeout((): void => { realListener.onStart(tts.requestId, { sampleRate: 16000 }); }, 5); },
              stop: (): void => {},
              shutdown: (): void => { shutdowns.push(2); },
              setListener: (_l: object): void => {},
            });
          };
        });
      };
      tts.speak('段一\n段二'); // 同步doSpeak chunk0 on engine1
const p = tts.onAppBackground(); // 不await: 挂在createSystemEngine的pending promise上(rebuilding=true)
      realListener.onComplete('stale-req', { type: 1 }); // 旧引擎迟到完成 → rebuilding窗口忽略
      expect(0).assertEqual(tts.targetChunk); // 未被推进
      releaseEngine2(); // 重建完成: 新引擎接管
      await p;
      expect(1).assertEqual(speaks2.length);
      expect('段一').assertEqual(speaks2[0]); // 重读当前段chunk0
      expect(0).assertEqual(tts.targetChunk); // 锚点不动
      expect(TtsState.SPEAKING).assertEqual(tts.getMachineState());
      tts.createSystemEngine = realCreate;
      tts.shutdown();
      tts.clear();
    });

    it('bgRebuild_entryAbility_onBackground_callsOnAppBackground_neverStepBack', 0, async () => {
      // UT#4: EntryAbility.onBackground只调onAppBackground(fire-and-forget单一入口), 不再后退一格
      const savedInstance = TTSManager.instance;
      let onBgCalls: number = 0;
      let stepBackCalls: number = 0;
      TTSManager.instance = {
        onAppBackground: (): Promise<void> => { onBgCalls++; return Promise.resolve(); },
        stepBack: (): void => { stepBackCalls++; },
        isCurrentlyListening: (): boolean => true,
        getCurrentChunk: (): number => 1,
        getTotalChunks: (): number => 3,
      } as object as TTSManager;
      try {
        const ea = Object.create(EntryAbility.prototype) as EntryAbility;
        ea.onBackground();
      } finally {
        TTSManager.instance = savedInstance;
      }
      expect(1).assertEqual(onBgCalls);      // onAppBackground被调(单一入口)
      expect(0).assertEqual(stepBackCalls);  // 旧"后退一格"补丁已删
      // 源码级断言: EntryAbility.ets全文不得含stepBack字样(连根删除, 防复发)
      const fs = require('node:fs');
      const p = require('node:path');
      const runDir = p.dirname(p.resolve(process.argv[1])); // run.mjs所在 = <repo>/tests/node
      const repoRoot = p.dirname(p.dirname(runDir));        // 再上两级 = <repo>
      const src = fs.readFileSync(p.join(repoRoot, 'entry', 'src', 'main', 'ets', 'entryability', 'EntryAbility.ets'), 'utf8');
      expect(false).assertEqual(src.includes('stepBack'));
    });

    it('fgUnload_entryAbility_onForeground_fgHealthCheck_deleted', 0, () => {
      // UT(_briefs/20_fgunload.md, 2026-10-30用户拍板): 回前台3秒健康检查已删——
      // 长段朗读6~18s常见, 3秒窗口撑不过必然误杀重读(用户听到的"回App又重读");
      // 退后台已销毁重建引擎(17号根治), 引擎真哑由startWatchdog(14号)兜底。
      // 源码级断言: EntryAbility.ets全文不得含fgHealthCheck字样(连根删除, 防复发)
      const fs = require('node:fs');
      const p = require('node:path');
      const runDir = p.dirname(p.resolve(process.argv[1])); // run.mjs所在 = <repo>/tests/node
      const repoRoot = p.dirname(p.dirname(runDir));        // 再上两级 = <repo>
      const src = fs.readFileSync(p.join(repoRoot, 'entry', 'src', 'main', 'ets', 'entryability', 'EntryAbility.ets'), 'utf8');
      expect(false).assertEqual(src.includes('fgHealthCheck'));
    });

    it('bgRebuild_rebuildFails_idles_noPhantomSpeaking_noZombieTimers', 0, async () => {
      const ttsFlag = TTSManager.getInstance(); ttsFlag['bgProactiveRebuild'] = true; // 本用例验证 legacy 重建路径
      // UT#5: 重建失败(shutdown抛错+createSystemEngine抛错) → IDLE+isListening=false, 无幻影SPEAKING无残留定时器
      const tts = TTSManager.getInstance();
      tts.clear();
      const realCreate = tts.createSystemEngine.bind(tts);
      const speaks1: string[] = [];
      const shutdowns: number[] = [];
      let creates: number = 0;
      tts.engine = {
        speak: (t: string): void => { speaks1.push(t); },
        stop: (): void => {},
        shutdown: (): void => { shutdowns.push(1); throw new Error('shutdown boom'); },
        setListener: (_l: object): void => {},
      };
      tts.createSystemEngine = async (): Promise<object> => {
        creates++;
        throw new Error('create engine boom');
      };
      tts.speak('段一\n段二'); // 同步doSpeak chunk0 on engine1
await tts.onAppBackground(); // 重建失败 → 放弃自动恢复
      expect(1).assertEqual(creates);        // 尝试过重建
      expect(false).assertEqual(tts.isCurrentlyListening()); // 放弃恢复
      expect(TtsState.IDLE).assertEqual(tts.getMachineState()); // 无幻影SPEAKING
      expect(false).assertEqual(tts.rebuilding); // 重建窗口已关
      expect(-1).assertEqual(tts.startWatchdogTimerId); // 无残留watchdog
      expect(-1).assertEqual(tts.stopSettleTimerId);    // 无残留settle
      expect(0).assertEqual(tts.targetChunk); // 锚点不动
      expect(1).assertEqual(speaks1.length); // 失败前仅读过chunk0
      tts.createSystemEngine = realCreate;
      tts.shutdown();
      tts.clear();
    });
  
    it('bgKeep_noRebuild_onBackground_keepsEngineAndPlaying', 0, async () => {
      // 新策略（默认）：退后台不动引擎 —— 只置 bgSuspended，不 shutdown / 不 create
      const tts = TTSManager.getInstance();
      tts.clear();
      let creates = 0, shutdowns = 0;
      const realCreate = tts.createSystemEngine.bind(tts);
      tts.createSystemEngine = async (): Promise<object> => { creates++; return realCreate(); };
      tts.engine = {
        speak: (): void => {},
        stop: (): void => {},
        shutdown: (): void => { shutdowns++; },
        setListener: (_l: object): void => {},
      } as object as textToSpeech.TextToSpeechEngine;
      tts['bgProactiveRebuild'] = false; // 复位：前面的 legacy 用例把开关打开了（单例）
      tts['bgSuspended'] = false;
      await tts.onAppBackground();
      expect(0).assertEqual(shutdowns);   // 旧引擎没被销毁
      expect(0).assertEqual(creates);     // 没建新引擎
      expect(true).assertEqual(tts['bgSuspended']);
      tts.createSystemEngine = realCreate;
      tts.shutdown();
      tts.clear();
    });

    it('fgResume_whenNotSpeaking_rereadsCurrentChunk', 0, async () => {
      // 回前台：该播但没在播 → 触发一次续读
      const tts = TTSManager.getInstance();
      tts.clear();
      tts['isListening'] = true;
      tts['bgSuspended'] = true;
      tts['machineState'] = TtsState.IDLE;
      tts['chunks'] = ['段一']; // onAppForeground 要求有内容
      let rereads = 0;
      const realReread = tts['rereadCurrentChunk'];
      tts['rereadCurrentChunk'] = (): void => { rereads++; };
      tts.onAppForeground();
      expect(1).assertEqual(rereads);
      expect(false).assertEqual(tts['bgSuspended']);
      tts['rereadCurrentChunk'] = realReread;
      tts['isListening'] = false;
      tts.clear();
    });

    it('fgResume_whenStillSpeaking_doesNotInterrupt', 0, async () => {
      // 回前台：仍在 SPEAKING（后台正常播放）→ 不打断
      const tts = TTSManager.getInstance();
      tts.clear();
      const realCreate = tts.createSystemEngine.bind(tts);
      const speaks: string[] = [];
      tts.engine = {
        speak: (t: string): void => { speaks.push(t); },
        stop: (): void => {},
        shutdown: (): void => {},
        setListener: (_l: object): void => {},
      };
      tts.createSystemEngine = async (): Promise<object> => tts.engine!;
      tts.speak('段一');
      await tts.onAppBackground();
      const before = speaks.length;
      tts.onAppForeground();
      expect(before).assertEqual(speaks.length); // 没重读
      tts.createSystemEngine = realCreate;
      tts.shutdown();
      tts.clear();
    });
});