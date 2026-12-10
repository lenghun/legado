/**
 * 系统音频中断后的自动恢复决策（纯逻辑，无 ohos 依赖）。
 *
 * HarmonyOS 对 AUDIOBOOK 流被来电/语音播报打断通常发 INTERRUPT_HINT_STOP：
 * 系统直接停流且不再补 RESUME，所以「等 RESUME 回调」永远不会来。
 * 这里在中断时记下「想续读」，之后由外部反复探测焦点，一旦拿到焦点就全量重置再播。
 */

export enum InterruptHintKind {
  PAUSE,
  RESUME,
  STOP,
  DUCK,
  UNDUCK,
  OTHER,
}

export enum InterruptActionKind {
  IGNORE,
  PAUSE_WATCH,
  PAUSE_ONLY,
  RESUME_NOW,
  RETRY_WATCH,
  GIVE_UP,
}

export interface InterruptAction {
  kind: InterruptActionKind;
  delayMs: number;
  reason: string;
}

/** 探测间隔：前几次密集（电话挂断后 1.5s 内接上），后面逐渐放宽省电。 */
export const AUTO_RESUME_DELAYS_MS: number[] = [1500, 2500, 4000, 7000, 10000, 15000];
/** 最长等待：15 分钟后彻底放弃，避免后台长期空转。 */
export const AUTO_RESUME_MAX_DURATION_MS: number = 15 * 60 * 1000;

export function interruptRetryDelayMs(attempt: number): number {
  if (attempt <= 0) { return AUTO_RESUME_DELAYS_MS[0]; }
  const idx: number = Math.min(attempt, AUTO_RESUME_DELAYS_MS.length - 1);
  return AUTO_RESUME_DELAYS_MS[idx];
}

function action(kind: InterruptActionKind, delayMs: number, reason: string): InterruptAction {
  const r: InterruptAction = { kind: kind, delayMs: delayMs, reason: reason };
  return r;
}

export class AudioInterruptFlow {
  private watching: boolean = false;
  private attempts: number = 0;
  private startedAt: number = 0;

  /** 收到系统中断提示。wasPlaying 必须在暂停之前采样。 */
  onSystemHint(hint: InterruptHintKind, wasPlaying: boolean, now: number): InterruptAction {
    if (hint === InterruptHintKind.PAUSE || hint === InterruptHintKind.STOP) {
      if (this.watching) {
        return action(InterruptActionKind.IGNORE, 0, 'already watching');
      }
      if (!wasPlaying) {
        return action(InterruptActionKind.PAUSE_ONLY, 0, 'was not playing');
      }
      this.watching = true;
      this.attempts = 0;
      this.startedAt = now;
      return action(InterruptActionKind.PAUSE_WATCH, interruptRetryDelayMs(0), `hint=${hint} pause and watch`);
    }
    if (hint === InterruptHintKind.RESUME) {
      if (this.watching) {
        this.cancel();
        return action(InterruptActionKind.RESUME_NOW, 0, 'focus resume hint');
      }
      return action(InterruptActionKind.IGNORE, 0, 'no pending interruption');
    }
    // DUCK/UNDUCK 只影响音量，不改变播放/暂停状态。
    return action(InterruptActionKind.IGNORE, 0, `hint=${hint} ignored`);
  }

  /** 焦点探测结果：拿到焦点立刻续读，没拿到按退避重试，超时收手。 */
  onProbeResult(granted: boolean, now: number): InterruptAction {
    if (!this.watching) {
      return action(InterruptActionKind.IGNORE, 0, 'watch already cancelled');
    }
    if (granted) {
      this.cancel();
      return action(InterruptActionKind.RESUME_NOW, 0, 'focus acquired');
    }
    if (now - this.startedAt >= AUTO_RESUME_MAX_DURATION_MS) {
      this.cancel();
      return action(InterruptActionKind.GIVE_UP, 0, 'auto resume timeout');
    }
    this.attempts++;
    return action(InterruptActionKind.RETRY_WATCH, interruptRetryDelayMs(this.attempts),
      `focus busy, retry #${this.attempts}`);
  }

  /** 用户暂停/翻页/清场：永久取消自动恢复。 */
  cancel(): void {
    this.watching = false;
    this.attempts = 0;
    this.startedAt = 0;
  }

  isWatching(): boolean { return this.watching; }

  describe(): string {
    return this.watching ? `watching attempts=${this.attempts}` : 'idle';
  }
}
