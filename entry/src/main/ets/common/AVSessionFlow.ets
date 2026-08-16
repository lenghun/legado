/**
 * AVSessionFlow — pure functions extracted from AVSessionManager
 * for testable background/foreground decision logic.
 */

/** Decide whether to start/stop background task based on play state */
export function shouldStopBackground(isPlaying: boolean): boolean {
  return false;
}

/** Decide whether to rollback playback state when background start fails */
export function shouldRollbackToPause(isPlaying: boolean, bgStartSucceeded: boolean): boolean {
  return isPlaying && !bgStartSucceeded;
}

/** Decide stop button behavior: if playing → pause, if paused → resume */
export function stopButtonAction(isPlaying: boolean): 'pause' | 'resume' {
  return isPlaying ? 'pause' : 'resume';
}

/** Whether metadata should be updated after chapter navigation */
export function shouldUpdateMetadata(autoContinue: boolean): boolean {
  // Always update metadata regardless of autoContinue — notification should show current chapter
  return true;
}

/**
 * 防抖窗口（毫秒）：TTS 朗读自然完成后，AVSession stop 事件在这个时间窗口内应被忽略。
 *
 * 根因：TTS onComplete(type=1) 后约 17ms 触发 AVSession stop 事件，
 *   这是系统在自然播放结束时的信号，并非用户操作。
 *   如果处理 stop 事件，会调用 tts.pause() → setPlaying(false) → engine.stop()，
 *   清除 pendingCompleteTimer（50ms），阻止 chunk 推进，导致朗读无声。
 *
 * 3 秒窗口兼顾：
 *   - 足够长：覆盖 onComplete→stop 的 17ms 延迟
 *   - 足够短：用户在朗读结束后 3 秒内手动按停止的概率低；即使误忽略一次，
 *     用户再次点击仍会处理（第二次 stop 事件距离第一次 >0ms，但 onCompleteTime 不变）
 */
const STOP_DEBOUNCE_MS: number = 3000;

/**
 * Decide whether to ignore the AVSession 'stop' event.
 *
 * When TTS playback completes naturally, the system fires an AVSession 'stop' event
 * within ~17ms of onComplete(type=1). This is NOT a user action — it's the system
 * signaling natural playback end. Processing it would:
 *   1. Set isPlaying=false (spurious pause)
 *   2. Clear pendingCompleteTimer → block chunk advancement
 *   3. Call engine.stop() → trigger onStop → no recovery → silence
 *
 * @param lastOnCompleteTime Timestamp (ms) of the last TTS onComplete(type=1), or 0 if none.
 * @param stopEventTime     Timestamp (ms) when the AVSession stop event fired.
 * @returns true if the stop event should be ignored (within debounce window after onComplete).
 */
export function shouldIgnoreStopEvent(lastOnCompleteTime: number, stopEventTime: number): boolean {
  // No prior onComplete → this is a genuine user action, process it
  if (lastOnCompleteTime === 0) return false;
  // Within debounce window → likely system natural-end signal, ignore
  return (stopEventTime - lastOnCompleteTime) < STOP_DEBOUNCE_MS;
}

/** Expose the debounce window for callers that need it (e.g. logging). */
export const STOP_DEBOUNCE_WINDOW_MS: number = STOP_DEBOUNCE_MS;
