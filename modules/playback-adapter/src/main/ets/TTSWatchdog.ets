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
  /** 应用是否在后台：后台冻结会挂起 setTimeout，解冻后补触发的看门狗必然迟到。 */
  isBgSuspended(): boolean;
  onStartTimeout(): void;
  onStartGiveUp(): void;
  onProgressStall(escalation: number): void;
  onProgressGiveUp(): void;
}

/** startWatchdog + 进度看门狗：只负责计时、预算判断和上调，恢复动作由 TTSManager 注入。 */
export class TTSWatchdog {
  private timers: TimerRegistry = new TimerRegistry();
  private host: TTSWatchdogHost;
  /**
   * 哑死判定的顺延来源：当前段还在等 HTTP（切网/弱网）时返回这一段的正常合成预算，
   * 返回 -1 表示不必顺延。没有它，一次切网就会把「还在下载」误判成引擎哑死。
   */
  private startExtensionMs: () => number;
  private lastChunkStartTs: number = 0;
  private lastChunkChars: number = 0;
  private progressEscalation: number = 0;
  private rebuildCount: number = 0;

  constructor(host: TTSWatchdogHost, startExtensionMs: () => number) {
    this.host = host;
    this.startExtensionMs = startExtensionMs;
  }

  armStart(ms: number): void {
    // 后台冻结时 setTimeout 被系统挂起，解冻后补触发的事件必然迟到：
    // 拿它判「哑死」会误伤正常段（2026-12-05：后台 9 分钟真空，解冻即重试重读）。
    // 后台不武装；回前台由 onAppForeground 对「该播没播」补一次续读。
    if (this.host.isBgSuspended()) { return; }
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
    // 还在等 HTTP（切网/弱网/长段合成）或网络本身还没回来，就不算哑死：顺延，且不消耗
    // 「只重建一次」的预算。等网期间没有在途请求，所以顺延来源不止 isFetching（见 TTSManager）。
    const extend: number = this.startExtensionMs();
    if (extend > 0) {
      FileLogger.getInstance().logCritical(TAG,
        `[startWatchdog] still pending → defer ${extend}ms (chunk=${this.host.getCurrentChunk()})`);
      this.armStart(extend);
      return;
    }
    if (this.rebuildCount >= 1) {
      FileLogger.getInstance().logCritical(TAG,
        `[startWatchdog] no onStart after rebuild → give up auto recovery (chunk=${this.host.getCurrentChunk()})`);
      this.host.onStartGiveUp();
      return;
    }
    this.rebuildCount++;
    // 不写「引擎哑死 → 重建引擎」：在线通道没有本地引擎，这里的动作只是重发当前段
    // （网络类错误会转「等网」），原来那句话会让真机排查看错方向（2026-12-10）。
    FileLogger.getInstance().logCritical(TAG,
      `[startWatchdog] no onStart in time → retry current chunk (chunk=${this.host.getCurrentChunk()})`);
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
