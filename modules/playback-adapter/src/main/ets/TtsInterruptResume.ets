import { AudioInterruptFlow, InterruptActionKind, InterruptHintKind } from '@audiobook/playback-core';
import { FileLogger, TimerRegistry } from '@audiobook/shared-infra';
import { AudioFocusProbe, FocusProbe } from './AudioFocusProbe';

const TAG = 'TTSManager';

/** TTSManager 提供给中断恢复的宿主能力：不反向依赖 Manager 类型，避免环。 */
export interface TtsInterruptHost {
  isCurrentlyListening(): boolean;
  pauseBySystem(): void;
  resume(): void;
  markNeedsFreshStart(): void;
  notifyPlaybackState(playing: boolean): void;
}

/**
 * 系统中断后的续读编排：来电/播报发 STOP 后不会补 RESUME，
 * 所以暂停后按退避反复试探焦点，拿到焦点再让宿主做全量重置续读。
 */
export class TtsInterruptResume {
  private host: TtsInterruptHost;
  private flow: AudioInterruptFlow = new AudioInterruptFlow();
  private probe: FocusProbe = new AudioFocusProbe();
  private timers: TimerRegistry = new TimerRegistry();

  constructor(host: TtsInterruptHost) { this.host = host; }

  handle(hint: InterruptHintKind): void {
    const wasListening: boolean = this.host.isCurrentlyListening();
    const decision = this.flow.onSystemHint(hint, wasListening, Date.now());
    FileLogger.getInstance().logCritical(TAG,
      `[systemInterrupt] hint=${hint} wasListening=${wasListening} → ${decision.kind} (${decision.reason})`);
    if (decision.kind === InterruptActionKind.PAUSE_WATCH) {
      this.host.pauseBySystem();
      this.host.notifyPlaybackState(false);
      this.arm(decision.delayMs);
      return;
    }
    if (decision.kind === InterruptActionKind.PAUSE_ONLY) {
      this.host.pauseBySystem();
      this.host.notifyPlaybackState(false);
      return;
    }
    if (decision.kind === InterruptActionKind.RESUME_NOW) {
      FileLogger.getInstance().logCritical(TAG, '[autoResume] focus available → full reset + resume');
      this.host.resume();
      this.host.notifyPlaybackState(true);
    }
  }

  /** 用户暂停/翻页/清场：永久撤销自动恢复。 */
  cancel(): void {
    this.flow.cancel();
    this.timers.cancel('autoResume');
  }

  private arm(delayMs: number): void {
    this.timers.after('autoResume', delayMs, (): void => { void this.runProbe(); });
  }

  private async runProbe(): Promise<void> {
    if (!this.flow.isWatching()) { return; }
    let granted: boolean = false;
    try {
      granted = await this.probe.probe();
    } catch (e) {
      FileLogger.getInstance().log(TAG, `[autoResume] probe error: ${String(e)}`);
    }
    // 试探期间用户可能已经手动暂停/翻页，别再把它拉起来。
    if (!this.flow.isWatching()) { return; }
    const decision = this.flow.onProbeResult(granted, Date.now());
    FileLogger.getInstance().logCritical(TAG,
      `[autoResume] granted=${granted} → ${decision.kind} (${decision.reason}) ${this.flow.describe()}`);
    if (decision.kind === InterruptActionKind.RESUME_NOW) {
      this.host.resume();
      this.host.notifyPlaybackState(true);
    } else if (decision.kind === InterruptActionKind.RETRY_WATCH) {
      this.arm(decision.delayMs);
    } else if (decision.kind === InterruptActionKind.GIVE_UP) {
      this.host.markNeedsFreshStart();
      this.host.notifyPlaybackState(false);
      FileLogger.getInstance().logCritical(TAG, '[autoResume] give up — stay paused until user acts');
    }
  }
}
