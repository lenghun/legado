import { FileLogger } from '@audiobook/shared-infra';
import { TtsState } from '@audiobook/playback-core';
import { progressBudgetMs } from '@audiobook/playback-core';
import { TimerRegistry } from '@audiobook/shared-infra';

const TAG = 'TTSManager';

export interface TTSWatchdogHost {
  isCurrentlyListening(): boolean;
  getMachineState(): TtsState;
  getCurrentChunk(): number;
  getTotalChunks(): number;
  getSpeed(): number;
  isRebuildingNow(): boolean;
  onStartTimeout(): void;
  onStartGiveUp(): void;
  onProgressStall(escalation: number): void;
  onProgressGiveUp(): void;
}

/** startWatchdog + 进度看门狗：只负责计时、预算判断和上调，恢复动作由 TTSManager 注入。 */
export class TTSWatchdog {
  private timers: TimerRegistry = new TimerRegistry();
  private host: TTSWatchdogHost;
  private lastChunkStartTs: number = 0;
  private lastChunkChars: number = 0;
  private progressEscalation: number = 0;
  private rebuildCount: number = 0;

  constructor(host: TTSWatchdogHost) { this.host = host; }

  armStart(ms: number): void {
    this.timers.after('start', ms, (): void => { this.onStartFired(); });
  }

  disarmStart(): void {
    this.timers.cancel('start');
  }

  isStartArmed(): boolean {
    return this.timers.has('start');
  }

  markStart(): void {
    this.disarmStart();
    this.lastChunkStartTs = Date.now();
  }

  markChunk(chars: number): void {
    this.lastChunkChars = chars;
    this.lastChunkStartTs = 0;
  }

  onAdvance(): void {
    this.progressEscalation = 0;
  }

  resetRebuildBudget(): void {
    this.rebuildCount = 0;
  }

  elapsedMs(): number {
    return this.lastChunkStartTs > 0 ? Date.now() - this.lastChunkStartTs : -1;
  }

  armProgress(checkMs: number): void {
    if (this.timers.has('progress')) { return; }
    this.timers.every('progress', checkMs, (): void => { this.checkProgress(); });
  }

  disarmProgress(): void {
    this.timers.cancel('progress');
  }

  reset(): void {
    this.timers.cancelAll();
    this.lastChunkStartTs = 0;
    this.lastChunkChars = 0;
    this.progressEscalation = 0;
    this.rebuildCount = 0;
  }

  private onStartFired(): void {
    if (!this.host.isCurrentlyListening() || this.host.getMachineState() !== TtsState.SPEAKING) {
      FileLogger.getInstance().log(TAG,
        `[startWatchdog] fired but state=${this.host.getMachineState()} isListening=${this.host.isCurrentlyListening()} → ignore`);
      return;
    }
    if (this.rebuildCount >= 1) {
      FileLogger.getInstance().logCritical(TAG,
        `[startWatchdog] no onStart after rebuild → give up auto recovery (chunk=${this.host.getCurrentChunk()})`);
      this.host.onStartGiveUp();
      return;
    }
    this.rebuildCount++;
    FileLogger.getInstance().logCritical(TAG,
      `[startWatchdog] no onStart in time → engine is mute → recreateEngine (chunk=${this.host.getCurrentChunk()})`);
    this.host.onStartTimeout();
  }

  checkNow(): void {
    this.checkProgress();
  }

  private checkProgress(): void {
    if (this.host.isRebuildingNow() || !this.host.isCurrentlyListening() || this.host.getMachineState() !== TtsState.SPEAKING) { return; }
    if (this.lastChunkStartTs <= 0) { return; }
    const elapsed: number = Date.now() - this.lastChunkStartTs;
    const budget: number = progressBudgetMs(this.lastChunkChars, this.host.getSpeed());
    if (elapsed <= budget) { return; }
    this.progressEscalation++;
    FileLogger.getInstance().logCritical(TAG,
      `[progressWatchdog] no advance in ${elapsed}ms (budget=${Math.round(budget)}ms) chunk=${this.host.getCurrentChunk()}/${this.host.getTotalChunks()} esc=${this.progressEscalation}`);
    if (this.progressEscalation <= 2) {
      this.lastChunkStartTs = 0;
      this.host.onProgressStall(this.progressEscalation);
      return;
    }
    FileLogger.getInstance().logCritical(TAG,
      `[progressWatchdog] give up auto recovery chunk=${this.host.getCurrentChunk()}/${this.host.getTotalChunks()}`);
    this.host.onProgressGiveUp();
  }
}
