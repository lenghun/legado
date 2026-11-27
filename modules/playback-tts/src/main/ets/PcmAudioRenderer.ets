import { audio } from '@kit.AudioKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PcmPlaybackBuffer, pcmBytesPerMs, playedMs } from '@audiobook/playback-core';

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

export type PcmRendererFactory = (sampleRate: number) => Promise<PcmRendererLike>;

/** 音频中断端口：生产走 AudioInterruptHandler；UT 可断言 attach/detach 成对 */
export interface PcmInterruptPort {
  attach(renderer: PcmRendererLike): void;
  detach(): void;
}

/** 默认不直接挂 AudioInterruptHandler：那会形成 TTSManager→PcmAudioRenderer→AudioInterruptHandler→TTSManager 的环。
 *  真正的端口由 AVSessionManager 注入（它已持有中断处理器）；未注入时由现有 holdFocus 流兜底。 */
class NoopPcmInterruptPort implements PcmInterruptPort {
  attach(_renderer: PcmRendererLike): void {}
  detach(): void {}
}

const defaultInterrupts: PcmInterruptPort = new NoopPcmInterruptPort();

function samplingRateOf(sampleRate: number): audio.AudioSamplingRate {
  switch (sampleRate) {
    case 8000: return audio.AudioSamplingRate.SAMPLE_RATE_8000;
    case 11025: return audio.AudioSamplingRate.SAMPLE_RATE_11025;
    case 12000: return audio.AudioSamplingRate.SAMPLE_RATE_12000;
    case 22050: return audio.AudioSamplingRate.SAMPLE_RATE_22050;
    case 24000: return audio.AudioSamplingRate.SAMPLE_RATE_24000;
    case 32000: return audio.AudioSamplingRate.SAMPLE_RATE_32000;
    case 44100: return audio.AudioSamplingRate.SAMPLE_RATE_44100;
    case 48000: return audio.AudioSamplingRate.SAMPLE_RATE_48000;
    default: return audio.AudioSamplingRate.SAMPLE_RATE_16000;
  }
}

async function createSystemRenderer(sampleRate: number): Promise<PcmRendererLike> {
  const r = await audio.createAudioRenderer({
    streamInfo: {
      samplingRate: samplingRateOf(sampleRate),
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
  private interrupts: PcmInterruptPort;

  constructor(sampleRate: number, channels: number, bytesPerSample: number, onFinished: () => void,
    factory: PcmRendererFactory = createSystemRenderer, interrupts: PcmInterruptPort = defaultInterrupts) {
    this.bytesPerMs = pcmBytesPerMs(sampleRate, channels, bytesPerSample);
    this.onFinished = onFinished;
    this.factory = factory;
    this.interrupts = interrupts;
  }

  async start(sampleRate: number = 16000): Promise<void> {
    if (this.renderer || this.stopped) return;
    const r = await this.factory(sampleRate);
    // createAudioRenderer 期间可能被 stop（翻页/暂停）：恢复后必须立刻释放，不能留下野流
    if (this.stopped) {
      await r.release();
      return;
    }
    this.bytesPerMs = pcmBytesPerMs(sampleRate, 1, 2); // 实际采样率以 onStart 为准，不沿用硬编码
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
      this.interrupts.attach(r);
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
      // 数据交给 renderer 不代表硬件播完；只有 drain 结束后才通知推进，避免尾音与新段首音重叠
      this.drainThenFinish();
    }, 0);
  }

  private drainThenFinish(): void {
    if (!this.renderer) {
      this.onFinished();
      return;
    }
    const r = this.renderer;
    this.renderer = null;
    this.interrupts.detach();
    r.drain()
      .then((): Promise<void> => r.stop())
      .then((): Promise<void> => r.release())
      .then((): void => { this.onFinished(); })
      .catch((e: Error): void => {
        hilog.error(DOMAIN, TAG, 'renderer drain failed, fallback stop: %s', String(e));
        r.stop().then((): Promise<void> => r.release())
          .then((): void => { this.onFinished(); })
          .catch((): void => {});
      });
  }

  private stopInternal(): void {
    if (this.renderer) {
      const r = this.renderer;
      this.renderer = null;
      this.interrupts.detach();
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
