// 由 entry 与 ohosTest 的实际 import 生成；新增使用点时同步补充，避免整包 export *。
export { shouldStopBackground, shouldRollbackToPause, stopButtonAction, shouldUpdateMetadata, shouldIgnoreStopEvent, shouldReuseFocusRenderer, shouldReleaseBackgroundTask, BG_RELEASE_IDLE_MS } from './src/main/ets/AVSessionFlow';
export { InterruptHintKind, InterruptActionKind, AUTO_RESUME_DELAYS_MS, AUTO_RESUME_MAX_DURATION_MS, interruptRetryDelayMs, AudioInterruptFlow } from './src/main/ets/AudioInterruptFlow';
export { shouldExecuteFlip, FLIP_LOCK_DURATION_MS, getFlipTarget } from './src/main/ets/FlipDebounce';
export { getFlipTtsAction, getTogglePlayAction } from './src/main/ets/FlipTtsAction';
export { MAX_CHUNK_LENGTH, MIN_CHUNK_CHARS, MIN_MERGE_TEXT_CHARS, START_WATCHDOG_MS, STOP_SETTLE_MS, PCM_FADE_MS, PCM_STOP_FADE_TIMEOUT_MS, KEEPALIVE_VOLUME, PCM_REUSE_STREAM } from './src/main/ets/AudioTunables';
export { sleepTimerNextState } from './src/main/ets/SleepTimerFlow';
export { SPEED_MIN, SPEED_MAX, SPEED_STEP, SPEED_DEFAULT, SLEEP_AFTER_SECTION, SLEEP_MAX_MINUTES, SLEEP_STEP_MINUTES, clampSpeedStep, stepSpeed, speedText, clampSleepMinutes, stepSleepMinutes, sleepTimerActive, stepNumber } from './src/main/ets/ReaderAdjustFlow';
export { splitTextIntoChunks, hardSplit, getParagraphIdx, estimatePcmDurationMs, buildSpeakParams, mergeMinForText } from './src/main/ets/TTSChunker';
export { PcmPlaybackBuffer, pcmBytesPerMs, playedMs } from './src/main/ets/TtsPcmPlaybackFlow';
export { PreloadTake, TTSPreloadBuffer } from './src/main/ets/TTSPreloadBuffer';
export { SpeechUnitPlan, buildPageSpeechUnits, collectCarryBefore, isParagraphStart, splitPageLines, stripLeadingIndent, emptySpeechUnitPlan, planFromText, isReadableGlyph, isSpeakableUnit } from './src/main/ets/SpeechUnits';
export { progressBudgetMs, ProgressReport, describeProgress } from './src/main/ets/TTSProgressFlow';
export { TtsState, dispatchCallback, shouldEnterStopping, TtsMachine } from './src/main/ets/TTSStateMachineFlow';
export { TTSState, TTSStateCallback } from './src/main/ets/TTSTypes';
export { VoiceOption, StyleOption, OnlineTtsConfig, OnlineValidation, ONLINE_DEFAULT_BASE_URL, ONLINE_SPEECH_PATH, ONLINE_DEFAULT_VOICE, ONLINE_DEFAULT_STYLE, ONLINE_MAX_CHUNK_CHARS, ONLINE_PREFETCH_MAX, ONLINE_VOICES, ONLINE_STYLES, DEFAULT_ONLINE_TTS_CONFIG, normalizeBaseUrl, speechUrl, clampSpeed, clampPitch, clampVolume, clampPrefetch, voiceLabel, styleLabel, onlineSummaryText, normalizeOnlineConfig, buildSpeechBody, validateOnlineConfig, serializeOnlineConfig, deserializeOnlineConfig, describeOnlineError, isMp3Bytes, onlineCacheKey, prefetchTexts, onlineStartWatchdogMs, ONLINE_START_BASE_MS, ONLINE_START_PER_CHAR_MS, ONLINE_START_MAX_MS, isNetworkErrorCode, nextNetworkRetryDelayMs, NET_WAIT_MAX_MS, NET_RETRY_FIRST_MS, isEndpointFailureCode, ENDPOINT_FAILOVER_THRESHOLD, hostOf, hasBackupUrl, endpointBaseUrl, EndpointFailover,
  ONLINE_PASSWORD_MAX_CHARS, normalizePassword, buildAuthHeader, buildEndpointAuthHeader, hasHeaderBreak, isAuthErrorCode,
  ONLINE_TIMEOUT_DEFAULT_SEC, ONLINE_TIMEOUT_MIN_SEC, ONLINE_TIMEOUT_MAX_SEC, clampTimeoutSec } from './src/main/ets/OnlineTtsFlow';
export { TtsRequestEntry, TtsRequestTrace, onlineRequestTrace, traceClock, formatCost, describeRequestEntry, requestTraceSummary, REQUEST_TRACE_CAPACITY } from './src/main/ets/OnlineRequestTrace';
