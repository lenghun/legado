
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

/** 连续空章最多自动跳过几章（真机实测：旧行为跳到 63 章才落地，界面 5.6 秒连闪 63 次） */
export const MAX_EMPTY_SKIP: number = 5;

export type EmptyChapterAction = 'read' | 'skip' | 'stop';

/**
 * 自动连播遇到空章时的判定（纯函数）：
 * - 有正文 → 'read'（归零计数）
 * - 在自动连播 + 空正文 + 未超限 → 'skip'（静默跳到下一章，不置 errorMsg、不渲染空页）
 * - 超限 → 'stop'（停下来提示换源，不再无限跳）
 */
export function decideEmptyChapterAction(hasText: boolean, autoContinue: boolean, emptyCount: number): EmptyChapterAction {
  if (hasText) return 'read';
  if (!autoContinue) return 'stop';
  return emptyCount <= MAX_EMPTY_SKIP ? 'skip' : 'stop';
}
