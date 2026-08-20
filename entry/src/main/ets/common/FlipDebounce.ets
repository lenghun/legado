/**
 * FlipDebounce — 翻页防抖纯函数（提取自 ReaderPage.ets）。
 *
 * ReaderPage 的 SwipeGesture.onAction 中通过 isSwipping 标志 + setTimeout(500)
 * 实现防抖。提取为纯函数后可在 UT 中验证快速连续翻页时后续点击被忽略。
 */

/**
 * 判断翻页操作是否应被执行（未被防抖拦截）。
 * @param isSwipping 当前是否处于翻页锁定状态
 * @returns true=执行翻页, false=忽略本次翻页
 */
export function shouldExecuteFlip(isSwipping: boolean): boolean {
  return !isSwipping;
}

/**
 * 翻页锁定时长（ms）。在此期间后续翻页被忽略。
 */
export const FLIP_LOCK_DURATION_MS: number = 500;

/**
 * 计算翻页目标页。
 * @param currentPage 当前页
 * @param totalPages 总页数
 * @param direction -1=前翻, 1=后翻
 * @returns 目标页（clamp 到 [0, totalPages-1]）
 */
export function getFlipTarget(currentPage: number, totalPages: number, direction: number): number {
  if (totalPages <= 0) return 0;
  const target = currentPage + direction;
  return Math.max(0, Math.min(target, totalPages - 1));
}
