import { FileLogger } from '@audiobook/shared-infra';
import { TtsState } from '@audiobook/playback-core';

const TAG = 'TTSManager';

/** TTSManager 提供给恢复编排的宿主能力；只暴露状态读写与动作，不把恢复规则塞回 Manager。 */
export interface TtsRecoveryHost {
  getRequestIdValue(): string;
  setRequestIdValue(v: string): void;
  getCurrentChunk(): number;
  getTotalChunks(): number;
  isCurrentlyListening(): boolean;
  setListening(v: boolean): void;
  isRebuildingNow(): boolean;
  setRebuilding(v: boolean): void;
  isWatchdogRereadNow(): boolean;
  setWatchdogReread(v: boolean): void;
  getRebuildSettleMs(): number;
  getBgProactiveRebuild(): boolean;
  getBgSuspended(): boolean;
  setBgSuspended(v: boolean): void;
  /** 段已装填但始终没有 onStarted：后台网络挂住时状态仍是 SPEAKING，必须能识别。 */
  isAwaitingStart(): boolean;
  getMachineState(): TtsState;
  recreateEngine(): Promise<void>;
  speakTargetChunk(): void;
  rereadCurrentChunk(): void;
  markIdle(): void;
  notifyState(): void;
  pause(): void;
  abort(reason: string): void;
}

/** 引擎重建、退后台/回前台、哑死与推进看门狗的恢复编排。 */
export class TtsRecovery {
  private host: TtsRecoveryHost;

  constructor(host: TtsRecoveryHost) { this.host = host; }

  async rebuildThenReread(reason: string, keepWatchdogReread: boolean): Promise<string> {
    const reqIdBefore: string = this.host.getRequestIdValue();
    this.host.setRebuilding(true);
    this.host.setRequestIdValue(''); // 旧回调的 ID 自此全部失效
    try {
      await this.host.recreateEngine();
    } catch (e) {
      this.host.setRebuilding(false);
      FileLogger.getInstance().logCritical(TAG, `[${reason}] recreateEngine FAILED: ${String(e)}`);
      return 'failed';
    }
    this.host.setRebuilding(false);

    if (!this.host.isCurrentlyListening()) {
      this.host.markIdle();
      this.host.notifyState();
      FileLogger.getInstance().log(TAG, `[${reason}] user stopped during rebuild — stay IDLE`);
      return 'aborted';
    }
    const reqNow: string = this.host.getRequestIdValue();
    if (reqNow !== '' && reqNow !== reqIdBefore) {
      FileLogger.getInstance().log(TAG, `[${reason}] new speak consumed during rebuild — skip reread`);
      return 'aborted';
    }

    const token: number = this.host.getCurrentChunk();
    await this.delay(this.host.getRebuildSettleMs());
    if (!this.host.isCurrentlyListening()) {
      FileLogger.getInstance().log(TAG, `[${reason}] user stopped during settle — skip reread`);
      return 'aborted';
    }
    if (this.host.getCurrentChunk() !== token) {
      FileLogger.getInstance().log(TAG, `[${reason}] chunk changed during settle (${token}→${this.host.getCurrentChunk()}) — skip reread`);
      return 'aborted';
    }
    this.host.setWatchdogReread(keepWatchdogReread);
    try { this.host.speakTargetChunk(); } finally { this.host.setWatchdogReread(false); }
    return 'reread';
  }

  /**
   * 暂停后的继续播放：复用重建链路，但重建动作在宿主侧做「全量重置」
   * （引擎/缓存/预备播放器/定时器/状态机全部归零），只保留章节与当前段位置。
   */
  async freshStart(reason: string): Promise<string> {
    FileLogger.getInstance().logCritical(TAG, `[${reason}] full reset before resume`);
    return this.rebuildThenReread(reason, false);
  }

  async onAppBackground(): Promise<void> {
    const tStart: number = Date.now();
    if (!this.host.getBgProactiveRebuild()) {
      this.host.setBgSuspended(true);
      FileLogger.getInstance().logCritical(TAG,
        `[onAppBackground] keep engine (no rebuild) listening=${this.host.isCurrentlyListening()} chunk=${this.host.getCurrentChunk()}/${this.host.getTotalChunks()} state=${this.host.getMachineState()}`);
      return;
    }
    if (!this.host.isCurrentlyListening()) {
      FileLogger.getInstance().logCritical(TAG, `[onAppBackground] not listening — skip rebuild`);
      FileLogger.getInstance().logEvent('EV', 'onBackground_snapshot', '', 'LIFECYCLE', 'onBackground',
        `isListening=false chunk=${this.host.getCurrentChunk()}/${this.host.getTotalChunks()}`);
      return;
    }
    const chunkBefore: number = this.host.getCurrentChunk();
    FileLogger.getInstance().logCritical(TAG, `[onAppBackground] listening — destroy & rebuild engine, reread chunk=${chunkBefore}`);
    FileLogger.getInstance().logEvent('EV', 'onBackground_snapshot', '', 'LIFECYCLE', 'onBackground',
      `isListening=true chunk=${this.host.getCurrentChunk()}/${this.host.getTotalChunks()}`);
    const tRebuild0: number = Date.now();
    const r: string = await this.rebuildThenReread('onAppBackground', false);
    FileLogger.getInstance().logCritical(TAG,
      `[bgTiming] rebuild+reread=${Date.now() - tRebuild0}ms total=${Date.now() - tStart}ms result=${r}`);
    if (r === 'failed') {
      FileLogger.getInstance().logCritical(TAG, `[onAppBackground] rebuild FAILED — give up auto recovery`);
      this.host.setListening(false);
      this.host.markIdle();
      this.host.notifyState();
      return;
    }
    if (r === 'aborted') { return; }
    FileLogger.getInstance().logCritical(TAG, `[onAppBackground] rebuild done — reread chunk ${chunkBefore} → ${this.host.getCurrentChunk()}`);
    FileLogger.getInstance().logEvent('EV', 'onBackground_rebuild', '', 'LIFECYCLE', 'onBackground',
      `chunkBefore=${chunkBefore} chunkAfter=${this.host.getCurrentChunk()}`);
  }

  onAppForeground(): void {
    const wasBg: boolean = this.host.getBgSuspended();
    this.host.setBgSuspended(false);
    FileLogger.getInstance().log(TAG,
      `[onAppForeground] wasBg=${wasBg} listening=${this.host.isCurrentlyListening()} state=${this.host.getMachineState()} chunk=${this.host.getCurrentChunk()}/${this.host.getTotalChunks()}`);
    if (!wasBg) { return; }
    if (!this.host.isCurrentlyListening() || this.host.getTotalChunks() === 0) { return; }
    // 2026-12-06：后台期间网络请求挂住、看门狗已撤，回前台时状态仍是 SPEAKING。
    // 只看状态就 return 会永远停在「显示朗读中但没声音」，直到用户手动暂停。
    if (this.host.getMachineState() === TtsState.SPEAKING && !this.host.isAwaitingStart()) { return; }
    FileLogger.getInstance().logCritical(TAG,
      `[onAppForeground] reread: state=${this.host.getMachineState()} awaitingStart=${this.host.isAwaitingStart()} chunk=${this.host.getCurrentChunk()}`);
    this.host.rereadCurrentChunk();
  }

  async recreateForStall(): Promise<void> {
    if (this.host.isRebuildingNow()) { return; }
    const r: string = await this.rebuildThenReread('progressWatchdog', false);
    if (r === 'failed') {
      this.host.pause();
      this.host.abort('引擎重建失败');
    }
  }

  onStartTimeout(): void {
    this.rebuildThenReread('startWatchdog', true).then((r: string): void => {
      if (r === 'failed') {
        FileLogger.getInstance().logCritical(TAG, `[startWatchdog] recreateEngine FAILED → give up`);
        this.host.setListening(false);
        this.host.markIdle();
        this.host.notifyState();
      }
    });
  }

  onStartGiveUp(): void {
    this.host.setListening(false);
    this.host.markIdle();
    this.host.notifyState();
  }

  onProgressStall(escalation: number): void {
    if (escalation === 1) { this.host.rereadCurrentChunk(); return; }
    this.recreateForStall();
  }

  onProgressGiveUp(): void {
    this.host.pause();
    this.host.abort('朗读超时已放弃推进');
  }

  private delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => { setTimeout((): void => { resolve(); }, ms); });
  }
}
