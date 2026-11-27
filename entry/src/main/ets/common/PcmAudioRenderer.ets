import { audio } from '@kit.AudioKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PcmPlaybackBuffer, pcmBytesPerMs, playedMs } from './TtsPcmPlaybackFlow';

const TAG = 'PcmAudioRenderer';
const DOMAIN = 0x9902;

/** 可注入的音频端口：UT 用 fake renderer 覆盖生命周期，避免依赖设备音频服务 */
export interface PcmRendererLike {
  on(event: string, callback: (data: ArrayBuffer) => void): void;
  start(): Promise<void>;
  stop(): Promise<void>;
  release(): Promise<void>;
  drain(): Promise<void>;
}

export type PcmRendererFactory = () => Promise<PcmRendererLike>;

async function createSystemRenderer(): Promise<PcmRendererLike> {
  const r = await audio.createAudioRenderer({
    streamInfo: {
      samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
      channels: audio.AudioChannel.CHANNEL_1,
      sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
      encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW,
    },
    rendererInfo: { usage: audio.StreamUsage.STREAM_USAGE_AUDIOBOOK, rendererFlags: 0 },
  });
  return r as PcmRendererLike;
}

/**
 * 用 AudioRenderer 播放 onData 送来的 PCM。
 * 「合成完成」和「播放完成」在这里被分开：只有队列被取空且合成完成，才回调 onPlaybackFinished。
 */
export class PcmAudioRenderer {
  private renderer: PcmRendererLike | null = null;
  private buffer: PcmPlaybackBuffer = new PcmPlaybackBuffer();
  private bytesPerMs: number;
  private finishedNotified: boolean = false;
  private stopped: boolean = false;
  private onFinished: () => void;
  private factory: PcmRendererFactory;

  constructor(sampleRate: number, channels: number, bytesPerSample: number, onFinished: () => void,
    factory: PcmRendererFactory = createSystemRenderer) {
    this.bytesPerMs = pcmBytesPerMs(sampleRate, channels, bytesPerSample);
    this.onFinished = onFinished;
    this.factory = factory;
  }

  async start(): Promise<void> {
    if (this.renderer || this.stopped) return;
    const r = await this.factory();
    // createAudioRenderer 期间可能被 stop（翻页/暂停）：恢复后必须立刻释放，不能留下野流
    if (this.stopped) {
      await r.release();
      return;
    }
    this.renderer = r;
    r.on('writeData', (data: ArrayBuffer): void => {
      if (this.stopped) {
        new Uint8Array(data).fill(0);
        return;
      }
      const out = this.buffer.take(data.byteLength);
      if (out.length > 0) {
        new Uint8Array(data).set(out);
        if (out.length < data.byteLength) { new Uint8Array(data).fill(0, out.length); }
      } else {
        new Uint8Array(data).fill(0);
      }
      this.scheduleFinish();
    });
    try {
      await r.start();
    } catch (e) {
      // start 失败也必须 release，否则 renderer 资源泄漏
      this.renderer = null;
      await r.release().catch((): void => {});
      throw new Error(String(e));
    }
  }

  push(data: ArrayBuffer): void {
    if (this.stopped) return;
    this.buffer.push(data);
  }

  markSynthesisComplete(): void {
    this.buffer.markSynthesisComplete();
    this.scheduleFinish();
  }

  /** writeData 回调只许写数据：drain/下一段 speak/notifyState 一律挪到回调外执行 */
  private scheduleFinish(): void {
    if (this.finishedNotified || this.stopped) return;
    if (!this.buffer.checkFinished()) return;
    setTimeout((): void => {
      if (this.finishedNotified || this.stopped) return;
      this.finishedNotified = true;
      // 数据交给 renderer 不代表硬件播完；收尾必须 drain，直接 stop 会削掉尾音
      this.drainInternal();
      this.onFinished();
    }, 0);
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
