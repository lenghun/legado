
import { sleepTimerNextState } from '@audiobook/playback-core';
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

    toggle(): void {
    const prev = this.minutes;
    this.stop();
    this.minutes = sleepTimerNextState(prev);
    if (this.minutes > 0) {
      this.remaining = this.minutes;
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
