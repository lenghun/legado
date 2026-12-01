
export function shouldStopBackground(isPlaying: boolean): boolean {
  return false;
}

export function shouldRollbackToPause(isPlaying: boolean, bgStartSucceeded: boolean): boolean {
  return isPlaying && !bgStartSucceeded;
}

export function stopButtonAction(isPlaying: boolean): 'pause' | 'resume' {
  return isPlaying ? 'pause' : 'resume';
}

export function shouldUpdateMetadata(autoContinue: boolean): boolean {
  return true;
}

const STOP_DEBOUNCE_MS: number = 3000;

export function shouldIgnoreStopEvent(lastOnCompleteTime: number, stopEventTime: number): boolean {
  if (lastOnCompleteTime === 0) return false;
  return (stopEventTime - lastOnCompleteTime) < STOP_DEBOUNCE_MS;
}

export const STOP_DEBOUNCE_WINDOW_MS: number = STOP_DEBOUNCE_MS;

/** holdFocus(true) 重复调用时只 re-assert 音量，不重复注册 writeData（连续听书会累积回调）。 */
export function shouldReuseFocusRenderer(hold: boolean, hasRenderer: boolean, hasWriter: boolean): boolean {
  return hold && hasRenderer && hasWriter;
}

/** 暂停后释放长时任务配额的空闲阈值。 */
export const BG_RELEASE_IDLE_MS: number = 10 * 60 * 1000;

/** 暂停态是否已超过空闲阈值、该释放后台任务了。 */
export function shouldReleaseBackgroundTask(pausedMs: number, thresholdMs: number): boolean {
  if (thresholdMs <= 0) { return false; }
  return pausedMs >= thresholdMs;
}
