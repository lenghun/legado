import { audio } from '@kit.AudioKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PcmPlaybackBuffer, pcmBytesPerMs, playedMs } from './TtsPcmPlaybackFlow';

const TAG = 'PcmAudioRenderer';
const DOMAIN = 0x9902;

/**
 * 用 AudioRenderer 播放 onData 送来的 PCM。
 * 「合成完成」和「播放完成」在这里被分开：只有队列被取空且合成完成，才回调 onPlaybackFinished。
 */
export class PcmAudioRenderer {
  private renderer: audio.AudioRenderer | null = null;
  private buffer: PcmPlaybackBuffer = new PcmPlaybackBuffer();
  private bytesPerMs: number;
  private finishedNotified: boolean = false;
  private stopped: boolean = false;
  private onFinished: () => void;

  constructor(sampleRate: number, channels: number, bytesPerSample: number, onFinished: () => void) {
    this.bytesPerMs = pcmBytesPerMs(sampleRate, channels, bytesPerSample);
    this.onFinished = onFinished;
  }

  async start(): Promise<void> {
    if (this.renderer) return;
    const r = await audio.createAudioRenderer({
      streamInfo: {
        samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
        channels: audio.AudioChannel.CHANNEL_1,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
        encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW,
      },
      rendererInfo: { usage: audio.StreamUsage.STREAM_USAGE_AUDIOBOOK, rendererFlags: 0 },
    });
    this.renderer = r;
    r.on('writeData', (data: ArrayBuffer): void => {
      if (this.stopped) return;
      const out = this.buffer.take(data.byteLength);
      if (out.length > 0) {
        new Uint8Array(data).set(out);
        // 剩余部分必须补零，否则上一段尾部会被当成这一段的尾巴继续播
        if (out.length < data.byteLength) { new Uint8Array(data).fill(0, out.length); }
      } else {
        new Uint8Array(data).fill(0);
      }
      // 没数据可给时也要检查：可能是最后一块已被取走后的收尾回调
      this.maybeFinish();
    });
    await r.start();
  }

  push(data: ArrayBuffer): void {
    if (this.stopped) return;
    this.buffer.push(data);
  }

  markSynthesisComplete(): void {
    this.buffer.markSynthesisComplete();
    this.maybeFinish();
  }

  private maybeFinish(): void {
    if (this.finishedNotified || this.stopped) return;
    if (!this.buffer.checkFinished()) return;
    this.finishedNotified = true;
    // 收尾必须 drain：数据已交给 renderer 不代表硬件已经播完，直接 stop 会削掉最后一段尾音
    this.drainInternal();
    this.onFinished();
  }

  private drainInternal(): void {
    if (!this.renderer) return;
    const r = this.renderer;
    this.renderer = null;
    r.drain().then((): Promise<void> => r.stop()).then((): Promise<void> => r.release())
      .catch((e: Error): void => {
        hilog.error(DOMAIN, TAG, 'renderer drain failed, fallback stop: %s', String(e));
        r.stop().then((): Promise<void> => r.release()).catch((): void => {});
      });
  }

  private stopInternal(): void {
    if (this.renderer) {
      const r = this.renderer;
      this.renderer = null;
      r.stop().then((): Promise<void> => r.release()).catch((e: Error): void => {
        hilog.error(DOMAIN, TAG, 'renderer stop/release failed: %s', String(e));
      });
    }
  }

  /** 停止播放并丢弃未播数据（打断/换段用） */
  stop(): void {
    this.stopped = true;
    this.buffer.reset();
    this.stopInternal();
  }

  getPlayedMs(): number { return playedMs(this.buffer.getPlayedBytes(), this.bytesPerMs); }
  getQueuedBytes(): number { return this.buffer.getQueuedBytes(); }
  isFinished(): boolean { return this.buffer.isFinished(); }
}
