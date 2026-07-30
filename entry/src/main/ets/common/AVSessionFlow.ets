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
