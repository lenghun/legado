import { textToSpeech } from '@kit.CoreSpeechKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { TTSManager } from './TTSManager';

const TAG = 'TTSManager';
const DOMAIN = 0x9902;

/**
 * TTSListener — SpeakListener factory for TTSManager.
 * Extracted from TTSManager.init() for single-responsibility files.
 * Accesses TTSManager's public playback state/methods (the v2 playType:1 flow).
 */
export function createTTSListener(mgr: TTSManager): textToSpeech.SpeakListener {
  return {
    onStart: (reqId: string, response: textToSpeech.StartResponse) => {
      const elapsed = mgr.lastStartTime > 0 ? Date.now() - mgr.lastStartTime : 0;
      hilog.info(DOMAIN, TAG, 'onStart: reqId=%s audioType=%s sampleRate=%d', reqId, response.audioType, response.sampleRate);
      mgr.lastStartTime = Date.now();
      mgr.notifyState();
    },
    onComplete: (reqId: string, response: textToSpeech.CompleteResponse) => {
      const elapsed = mgr.lastStartTime > 0 ? Date.now() - mgr.lastStartTime : 0;
      hilog.info(DOMAIN, TAG, 'onComplete: type=%d reqId=%s elapsed=%dms', response.type, reqId, elapsed);
      if (response.type === 1 && elapsed < 100) {
        hilog.warn(DOMAIN, TAG, 'onComplete(type=1) too fast (%dms) — possible engine issue', elapsed);
      }
      if (response.type !== 1) return; // type=0 合成完成，忽略
      if (reqId !== mgr.requestId) return;
      if (reqId === mgr.lastCompletedReqId) return;
      mgr.lastCompletedReqId = reqId;
      mgr.onChunkComplete();
    },
    onStop: (reqId: string, response: textToSpeech.StopResponse) => {
      hilog.info(DOMAIN, TAG, 'onStop: reqId=%s type=%d', reqId, response.type);
      // 只有系统自动停止（非 stopAndSpeak 主动触发）才重播
      // stopAndSpeak 主动 stop 时 lastCompletedReqId===reqId → 不重播
      if (mgr.isPlaying && reqId !== mgr.lastCompletedReqId && response.type === 0) {
        hilog.info(DOMAIN, TAG, 'onStop: system auto-stop detected, re-speaking chunk %d', mgr.currentChunkIndex);
        mgr.lastStopTime = Date.now();
        setTimeout(() => {
          if (mgr.isPlaying) { mgr.speakCurrentChunk(); }
        }, TTSManager.ENGINE_RECOVERY_MS);
      }
    },
    onData: (reqId: string, audioData: ArrayBuffer, response: textToSpeech.SynthesisResponse) => {
      // v2: playType:1 不回调 onData，此处保留只为兼容
    },
    onError: (reqId: string, errorCode: number, errorMessage: string) => {
      hilog.error(DOMAIN, TAG, 'TTS error: code=%d msg=%s', errorCode, errorMessage);
      if (reqId === mgr.requestId) {
        const wasPlaying = mgr.isPlaying;
        mgr.isPlaying = false;
        mgr.notifyState();
        if (wasPlaying) {
          mgr.currentChunkIndex++;
          if (mgr.currentChunkIndex < mgr.chunksLength) {
            mgr.isPlaying = true;
            mgr.speakCurrentChunk();
          } else {
            mgr.triggerChapterComplete();
          }
        }
      }
    },
  };
}
