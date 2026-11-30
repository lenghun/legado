import { FileLogger } from '@audiobook/shared-infra';
import { PcmAudioRenderer, PcmInterruptPort } from './PcmAudioRenderer';

const TAG = 'TTSManager';

/** PCM 播放器的宿主回调：当前请求是否仍有效、播完如何推进、失败如何重试/放弃。 */
export interface TtsPcmHost {
  isCurrentRequest(reqId: string): boolean;
  onPlaybackFinished(reqId: string): void;
  onRendererRetry(): void;
  onRendererGiveUp(): void;
}

/**
 * 自渲染播放器生命周期：**整次听书复用一条流**，段边界只 beginChunk()。
 * 旧实现每段 new/stop/release，实测段间 ~100ms 空洞 + 每 4~5 秒一次起停瞬态；
 * 现在只有暂停/打断/换章/采样率变化才重建。
 */
export class TtsPcmController {
  private player: PcmAudioRenderer | null = null;
  private interrupts: PcmInterruptPort | null = null;
  private rendererRetryCount: number = 0;
  private currentReqId: string = '';
  private currentRate: number = 0;
  private host: TtsPcmHost;

  constructor(host: TtsPcmHost) { this.host = host; }

  setInterruptPort(port: PcmInterruptPort): void { this.interrupts = port; }

  resetRetries(): void { this.rendererRetryCount = 0; }

  private makePlayer(sampleRate: number): PcmAudioRenderer {
    return new PcmAudioRenderer(sampleRate, 1, 2, (): void => {
      if (!this.host.isCurrentRequest(this.currentReqId)) {
        FileLogger.getInstance().logCritical(TAG, `[pcm] finish ignored (stale reqId=${this.currentReqId})`);
        return;
      }
      this.rendererRetryCount = 0;
      FileLogger.getInstance().logCritical(TAG, `[pcm] chunk drained → advance`);
      this.host.onPlaybackFinished(this.currentReqId);
    }, undefined, this.interrupts ?? undefined);
  }

  /** 每段开始：首段建流，之后只重置段状态；流被停过则重建 */
  start(reqId: string): void {
    this.currentReqId = reqId;
    if (!this.player || !this.player.canReuse()) {
      if (this.player) { this.player.stop(); }
      this.player = this.makePlayer(16000);
      this.currentRate = 0;
      return;
    }
    this.player.beginChunk();
  }

  /** onStart 到达：用引擎返回的真实采样率起流；采样率变化时重建 */
  startRenderer(sampleRate: number): void {
    if (!this.player) return;
    if (this.currentRate > 0 && sampleRate !== this.currentRate) {
      FileLogger.getInstance().logCritical(TAG, `[pcm] sampleRate changed ${this.currentRate}→${sampleRate}, rebuild stream`);
      this.player.stop();
      this.player = this.makePlayer(sampleRate);
    }
    this.currentRate = sampleRate;
    const player = this.player;
    player.start(sampleRate).catch((e: Error): void => {
      FileLogger.getInstance().logCritical(TAG, `[pcm] renderer start FAILED: ${String(e)}`);
      this.player = null;
      this.currentRate = 0;
      if (this.rendererRetryCount >= 1) {
        FileLogger.getInstance().logCritical(TAG, '[pcm] renderer retry exhausted → stop listening');
        this.host.onRendererGiveUp();
        return;
      }
      this.rendererRetryCount++;
      this.host.onRendererRetry();
    });
  }

  stop(drainFirst: boolean = false): void {
    if (this.player) {
      this.player.stop(drainFirst);
      this.player = null;
    }
    this.currentRate = 0;
  }

  pushData(data: ArrayBuffer): void {
    if (this.player) { this.player.push(data); }
  }

  markSynthesisComplete(): void {
    if (this.player) { this.player.markSynthesisComplete(); }
  }
}
