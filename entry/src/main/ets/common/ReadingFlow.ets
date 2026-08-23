
export type ReadingAction = 'nextPage' | 'nextChapter' | 'finished';

export interface OnCompleteResult {
  advance: boolean;
  isSynthesis: boolean;
}

export function sleepTimerNextState(prev: number): number {
  if (prev === 0) return 30;
  if (prev === 30) return 60;
  if (prev === 60) return 90;
  if (prev === 90) return 120;
  if (prev === 120) return -1;
  return 0; // prev === -1 或其他 → 关
}

export function getNextReadingTarget(
  currentPage: number, totalPages: number,
  currentIdx: number, totalChapters: number
): ReadingAction {
  if (currentPage < totalPages - 1) return 'nextPage';
  if (currentIdx < totalChapters - 1) return 'nextChapter';
  return 'finished';
}

export function shouldAdvanceOnComplete(
  reqId: string,
  currentReqId: string,
  lastCompletedReqId: string,
  synthesisDone: boolean
): OnCompleteResult {
  if (reqId !== currentReqId) return { advance: false, isSynthesis: false };
  if (reqId === lastCompletedReqId) return { advance: false, isSynthesis: false };
  if (!synthesisDone) return { advance: false, isSynthesis: true };
  return { advance: true, isSynthesis: false };
}

export function clampChapterIndex(idx: number, totalChapters: number): number {
  return Math.max(0, Math.min(idx, Math.max(0, totalChapters - 1)));
}
