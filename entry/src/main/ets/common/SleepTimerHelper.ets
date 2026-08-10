/**
 * SleepTimerHelper — 睡眠定时器辅助逻辑。
 * 提取自 ReaderPage.toggleSleepTimer / stopSleepTimer，
 * 将状态机循环与回调封装为可复用的纯逻辑类。
 *
 * ArkTS 严格模式兼容：无 any/unknown/解构/as any/@ts-ignore。
 */

import { sleepTimerNextState } from './ReadingFlow';

/**
 * 睡眠定时器回调接口。
 * onTick: 每分钟触发，传入剩余分钟数。
 * onExpire: 定时结束触发。
 */
export interface SleepTimerCallbacks {
  onTick: (remaining: number) => void;
  onExpire: () => void;
}

/**
 * 睡眠定时器状态封装。
 *
 * 状态循环（与原 ReaderPage 完全一致）：
 *   0(关) → 30 → 60 → 90 → 120 → -1(本节后) → 0(关)
 *
 * 行为：
 *   - minutes > 0：启动 60s 间隔定时器，每分钟递减，到 0 时触发 onExpire
 *   - minutes === -1：不启动倒计时，仅标记"本节后停止"（由调用方在章节结束时检查）
 *   - minutes === 0：停止定时器
 */
export class SleepTimerHelper {
  private timerId: number = -1;
  private minutes: number = 0;
  private remaining: number = 0;
  private callbacks: SleepTimerCallbacks;

  constructor(callbacks: SleepTimerCallbacks) {
    this.callbacks = callbacks;
  }

  /** 当前状态：0=关，>0=剩余分钟，-1=本节后 */
  getMinutes(): number {
    return this.minutes;
  }

  /** 剩余分钟（仅 minutes > 0 时有意义） */
  getRemaining(): number {
    return this.remaining;
  }

  /** 定时器是否正在运行 */
  isRunning(): boolean {
    return this.timerId !== -1;
  }

  /**
   * 切换到下一状态（循环）。
   * 等价于原 ReaderPage.toggleSleepTimer。
   */
  toggle(): void {
    const prev = this.minutes;
    this.stop();
    this.minutes = sleepTimerNextState(prev);
    if (this.minutes > 0) {
      this.remaining = this.minutes;
      this.timerId = setInterval((): void => {
        this.remaining--;
        this.callbacks.onTick(this.remaining);
        if (this.remaining <= 0) {
          this.stop();
          this.callbacks.onExpire();
        }
      }, 60000) as number;
    }
  }

  /**
   * 停止定时器并重置状态。
   * 等价于原 ReaderPage.stopSleepTimer。
   */
  stop(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
    this.minutes = 0;
    this.remaining = 0;
  }
}
