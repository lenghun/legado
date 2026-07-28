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
