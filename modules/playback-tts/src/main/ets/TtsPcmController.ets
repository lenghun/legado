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

/** 自渲染播放器生命周期：创建、按 onStart 采样率启动、停止、有限重试。 */
export class TtsPcmController {
  private player: PcmAudioRenderer | null = null;
  private interrupts: PcmInterruptPort | null = null;
  private rendererRetryCount: number = 0;
  private host: TtsPcmHost;

  constructor(host: TtsPcmHost) { this.host = host; }

  setInterruptPort(port: PcmInterruptPort): void { this.interrupts = port; }

  resetRetries(): void { this.rendererRetryCount = 0; }

  start(reqId: string): void {
    this.stop();
    const player = new PcmAudioRenderer(16000, 1, 2, (): void => {
      if (!this.host.isCurrentRequest(reqId)) {
        FileLogger.getInstance().logCritical(TAG, `[pcm] finish ignored (stale reqId=${reqId})`);
        return;
      }
      this.rendererRetryCount = 0;
      FileLogger.getInstance().logCritical(TAG, `[pcm] playback drained → advance`);
      this.host.onPlaybackFinished(reqId);
    }, undefined, this.interrupts ?? undefined);
    this.player = player;
    // 不在这里 start：等 onStart 的真实采样率；onData 先到则先排队
  }

  startRenderer(sampleRate: number): void {
    const player = this.player;
    if (!player) return;
    player.start(sampleRate).catch((e: Error): void => {
      FileLogger.getInstance().logCritical(TAG, `[pcm] renderer start FAILED: ${String(e)}`);
      this.player = null;
      if (this.rendererRetryCount >= 1) {
        FileLogger.getInstance().logCritical(TAG, '[pcm] renderer retry exhausted → stop listening');
        this.host.onRendererGiveUp();
        return;
      }
      this.rendererRetryCount++;
      this.host.onRendererRetry();
    });
  }

  stop(): void {
    if (this.player) {
      this.player.stop();
      this.player = null;
    }
  }

  pushData(data: ArrayBuffer): void {
    if (this.player) { this.player.push(data); }
  }

  markSynthesisComplete(): void {
    if (this.player) { this.player.markSynthesisComplete(); }
  }
}
