
import { sleepTimerNextState } from './ReadingFlow';

export interface SleepTimerCallbacks {
  onTick: (remaining: number) => void;
  onExpire: () => void;
}

export class SleepTimerHelper {
  private timerId: number = -1;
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
    return this.timerId !== -1;
  }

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

    stop(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
    this.minutes = 0;
    this.remaining = 0;
  }
}
