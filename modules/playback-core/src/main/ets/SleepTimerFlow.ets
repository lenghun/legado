/** 睡眠定时档位循环：0=关闭，-1=本章结束后停止。 */
export function sleepTimerNextState(prev: number): number {
  if (prev === 0) return 30;
  if (prev === 30) return 60;
  if (prev === 60) return 90;
  if (prev === 90) return 120;
  if (prev === 120) return -1;
  return 0;
}
