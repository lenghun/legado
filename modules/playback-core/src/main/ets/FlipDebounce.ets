
export function shouldExecuteFlip(isSwipping: boolean): boolean {
  return !isSwipping;
}

export const FLIP_LOCK_DURATION_MS: number = 500;

export function getFlipTarget(currentPage: number, totalPages: number, direction: number): number {
  if (totalPages <= 0) return 0;
  const target = currentPage + direction;
  return Math.max(0, Math.min(target, totalPages - 1));
}
