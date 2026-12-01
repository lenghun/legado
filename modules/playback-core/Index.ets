// 由 entry 与 ohosTest 的实际 import 生成；新增使用点时同步补充，避免整包 export *。
export { shouldStopBackground, shouldRollbackToPause, stopButtonAction, shouldUpdateMetadata, shouldIgnoreStopEvent, shouldReuseFocusRenderer, shouldReleaseBackgroundTask, BG_RELEASE_IDLE_MS } from './src/main/ets/AVSessionFlow';
export { shouldExecuteFlip, FLIP_LOCK_DURATION_MS, getFlipTarget } from './src/main/ets/FlipDebounce';
export { getFlipTtsAction, getTogglePlayAction } from './src/main/ets/FlipTtsAction';
export { MAX_CHUNK_LENGTH, MIN_CHUNK_CHARS, MIN_MERGE_TEXT_CHARS, START_WATCHDOG_MS, STOP_SETTLE_MS, PCM_FADE_MS, PCM_STOP_FADE_TIMEOUT_MS, KEEPALIVE_VOLUME, PCM_REUSE_STREAM } from './src/main/ets/AudioTunables';
export { sleepTimerNextState } from './src/main/ets/SleepTimerFlow';
export { splitTextIntoChunks, hardSplit, getParagraphIdx, estimatePcmDurationMs, buildSpeakParams } from './src/main/ets/TTSChunker';
export { PcmPlaybackBuffer, pcmBytesPerMs, playedMs } from './src/main/ets/TtsPcmPlaybackFlow';
export { PreloadTake, TTSPreloadBuffer } from './src/main/ets/TTSPreloadBuffer';
export { progressBudgetMs, ProgressReport, describeProgress } from './src/main/ets/TTSProgressFlow';
export { TtsState, dispatchCallback, shouldEnterStopping, TtsMachine } from './src/main/ets/TTSStateMachineFlow';
export { TTSState, TTSStateCallback } from './src/main/ets/TTSTypes';
