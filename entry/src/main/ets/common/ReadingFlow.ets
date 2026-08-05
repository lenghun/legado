/**
 * ReadingFlow — pure functions extracted from ReaderPage/TTSManager
 * for testable end-to-end flow verification.
 */

export type ReadingAction = 'nextPage' | 'nextChapter' | 'finished';

/** Result of shouldAdvanceOnComplete — whether to advance and whether this was the synthesis callback */
export interface OnCompleteResult {
  advance: boolean;
  isSynthesis: boolean;
}

/**
 * 睡眠定时循环下一状态。
 * 循环：0(关) → 30 → 60 → 90 → 120 → -1(本节后) → 0(关)
 * 提取为纯函数：J02 曾因 stopSleepTimer 先重置导致 if-chain 永远走第一分支的 bug，
 * 独立后可在不依赖 UI 状态的情况下验证循环正确性。
 */
export function sleepTimerNextState(prev: number): number {
  if (prev === 0) return 30;
  if (prev === 30) return 60;
  if (prev === 60) return 90;
  if (prev === 90) return 120;
  if (prev === 120) return -1;
  return 0; // prev === -1 或其他 → 关
}

/**
 * Decide what to do when the current page's TTS finishes.
 * Extracted from ReaderPage.handlePageComplete (was private, untestable).
 */
export function getNextReadingTarget(
  currentPage: number, totalPages: number,
  currentIdx: number, totalChapters: number
): ReadingAction {
  if (currentPage < totalPages - 1) return 'nextPage';
  if (currentIdx < totalChapters - 1) return 'nextChapter';
  return 'finished';
}

/**
 * Decide whether to advance to the next TTS chunk on onComplete callback.
 * Extracted from TTSManager onComplete handler (was inline, untestable).
 *
 * HarmonyOS TTS fires onComplete twice:
 *   1st = synthesis complete (don't advance, wait for playback)
 *   2nd = playback complete (advance to next chunk)
 *
 * @returns { advance: true if should call onChunkComplete, isSynthesis: true if first call }
 */
export function shouldAdvanceOnComplete(
  reqId: string,
  currentReqId: string,
  lastCompletedReqId: string,
  synthesisDone: boolean
): OnCompleteResult {
  // Stale callback — wrong request, ignore
  if (reqId !== currentReqId) return { advance: false, isSynthesis: false };
  // Already handled — duplicate, ignore
  if (reqId === lastCompletedReqId) return { advance: false, isSynthesis: false };
  // First onComplete = synthesis done, NOT playback done
  if (!synthesisDone) return { advance: false, isSynthesis: true };
  // Second onComplete = playback actually finished, advance
  return { advance: true, isSynthesis: false };
}

export type FlipLeftAction = 'decrementPage' | 'prevChapter' | 'noop';

/**
 * Decide flipLeft action from current position.
 * Extracted from ReaderPage.flipLeft (private, untestable).
 * Boundary: (0,0) → 'noop' — first page of first chapter, no overflow.
 * ponytail: 3-branch decision, extracted per test约束 rule 5 (private→pure fn).
 */
export function computeFlipLeftAction(currentPage: number, currentIdx: number): FlipLeftAction {
  if (currentPage > 0) return 'decrementPage';
  if (currentIdx > 0) return 'prevChapter';
  return 'noop';
}
