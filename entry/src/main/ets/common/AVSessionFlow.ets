/**
 * AVSessionFlow — pure functions extracted from AVSessionManager
 * for testable background/foreground decision logic.
 */

/** Decide whether to start/stop background task based on play state */
export function shouldStopBackground(isPlaying: boolean): boolean {
  // ponytail: don't stop on pause — keep notification alive like music apps
  // Only stop on explicit deactivate() call, not on pause
  return false;
}

/** Decide whether to rollback playback state when background start fails */
export function shouldRollbackToPause(isPlaying: boolean, bgStartSucceeded: boolean): boolean {
  return isPlaying && !bgStartSucceeded;
}
