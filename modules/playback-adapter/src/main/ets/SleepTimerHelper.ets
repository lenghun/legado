import { sleepTimerNextState, clampSleepMinutes } from '@audiobook/playback-core';
import { TimerRegistry } from '@audiobook/shared-infra';

export interface SleepTimerCallbacks {
  onTick: (remaining: number) => void;
  onExpire: () => void;
}

export class SleepTimerHelper {
  private timers: TimerRegistry = new TimerRegistry();
  private minutes: number = 0;
  private remaining: number = 0;
  private callbacks: SleepTimerCallbacks;

  constructor(callbacks: SleepTimerCallbacks) {
    this.callbacks = callbacks;
  }

  getMinutes(): number {
    return this.minutes;
  }

  getRemaining(): number {
    return this.remaining;
  }

  isRunning(): boolean {
    return this.timers.has('sleep');
  }

  /** 档位循环（旧入口）：0→30→60→90→120→本节后→0。滑杆 UI 走 setMinutes。 */
  toggle(): void {
    this.setMinutes(sleepTimerNextState(this.minutes));
  }

  /**
   * 直接设定：-1 = 本节后（章节播完即停，不走倒计时），0 = 关闭，>0 = 倒计时分钟数。
   * 每次先撤旧倒计时再起新的 —— 拖动滑杆会连续触发，不撤就会多个 interval 叠加倒扣。
   */
  setMinutes(minutes: number): void {
    const next: number = clampSleepMinutes(minutes);
    this.stop();
    this.minutes = next;
    if (next > 0) {
      this.remaining = next;
      this.timers.every('sleep', 60000, (): void => {
        this.remaining--;
        this.callbacks.onTick(this.remaining);
        if (this.remaining <= 0) {
          this.stop();
          this.callbacks.onExpire();
        }
      });
    }
  }

  stop(): void {
    this.timers.cancel('sleep');
    this.minutes = 0;
    this.remaining = 0;
  }
}
