import { audio } from '@kit.AudioKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PcmPlaybackBuffer, pcmBytesPerMs, playedMs, PCM_FADE_MS, PCM_STOP_FADE_TIMEOUT_MS } from '@audiobook/playback-core';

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
  detach(renderer?: PcmRendererLike): void;
}

/** 默认不直接挂 AudioInterruptHandler：那会形成 TTSManager→PcmAudioRenderer→AudioInterruptHandler→TTSManager 的环。
 *  真正的端口由 AVSessionManager 注入（它已持有中断处理器）；未注入时由现有 holdFocus 流兜底。 */
class NoopPcmInterruptPort implements PcmInterruptPort {
  attach(_renderer: PcmRendererLike): void {}
  detach(_renderer?: PcmRendererLike): void {}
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
 *
 * 生命周期（v2.3.22 起）：**整次听书只建一条流**，段边界只做 `beginChunk()` 不重建。
 * 旧实现每段 create→drain→stop→release，实测段间固定 ~100ms 空洞、每 4~5 秒一次起停瞬态，
 * 是对白密集文本「咔哒/断续」的主因。现在队列空即推进下一段，流持续运行（无数据时补零）。
 *
 * 收尾只在两种时机发生：
 *   - `stop(false)`：暂停/打断，5ms 淡出后立刻停（不留尾音）；
 *   - `stop(true)`：整章读完，先 drain 再停（不削最后 ~400ms 尾音）。
 */
export class PcmAudioRenderer {
  private renderer: PcmRendererLike | null = null;
  private buffer: PcmPlaybackBuffer = new PcmPlaybackBuffer();
  private bytesPerMs: number;
  private chunkDone: boolean = false;
  /** 本段合成跟不上播放而补零的字节数（诊断用；>0 说明有 underrun） */
  private underrunBytes: number = 0;
  private stopping: boolean = false;
  private stopped: boolean = false;
  private fadeInRemaining: number = 0;
  private fadeOutRemaining: number = 0;
  private fadeSamples: number;
  private hardStopTimer: number = -1;
  private onFinished: () => void;
  private factory: PcmRendererFactory;
  private interrupts: PcmInterruptPort;

  constructor(sampleRate: number, channels: number, bytesPerSample: number, onFinished: () => void,
    factory: PcmRendererFactory = createSystemRenderer, interrupts: PcmInterruptPort = defaultInterrupts) {
    this.bytesPerMs = pcmBytesPerMs(sampleRate, channels, bytesPerSample);
    this.fadeSamples = Math.max(1, Math.round(sampleRate * PCM_FADE_MS / 1000));
    this.onFinished = onFinished;
    this.factory = factory;
    this.interrupts = interrupts;
  }

  async start(sampleRate: number = 16000): Promise<void> {
    if (this.renderer || this.stopped || this.stopping) return;
    const r = await this.factory(sampleRate);
    // createAudioRenderer 期间可能被 stop（翻页/暂停）：恢复后必须立刻释放，不能留下野流
    if (this.stopped || this.stopping) {
      await r.release();
      return;
    }
    this.bytesPerMs = pcmBytesPerMs(sampleRate, 1, 2); // 实际采样率以 onStart 为准，不沿用硬编码
    this.fadeSamples = Math.max(1, Math.round(sampleRate * PCM_FADE_MS / 1000));
    this.fadeInRemaining = this.fadeSamples;
    this.renderer = r;
    r.on('writeData', (data: ArrayBuffer): void => { this.onWriteData(data); });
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

  private onWriteData(data: ArrayBuffer): void {
    const u8 = new Uint8Array(data);
    if (this.stopping) { this.writeFadeOut(u8); return; }
    if (this.stopped) { u8.fill(0); return; }
    const out = this.buffer.take(data.byteLength);
    if (out.length < data.byteLength) { this.underrunBytes += data.byteLength - out.length; }
    if (out.length > 0) {
      u8.set(out);
      if (this.fadeInRemaining > 0) { this.applyFadeIn(u8, out.length); }
      if (out.length < data.byteLength) { u8.fill(0, out.length); }
    } else {
      u8.fill(0);
    }
    this.scheduleChunkDone();
  }

  /** 流首 5ms 淡入：避免起流瞬间的阶跃爆点 */
  private applyFadeIn(u8: Uint8Array, bytes: number): void {
    const samples = Math.min(this.fadeInRemaining, Math.floor(bytes / 2));
    const view = new Int16Array(u8.buffer, u8.byteOffset, Math.floor(bytes / 2));
    for (let i = 0; i < samples; i++) {
      const gain = 1 - (this.fadeInRemaining - i) / this.fadeSamples;
      view[i] = Math.round(view[i] * gain);
    }
    this.fadeInRemaining = Math.max(0, this.fadeInRemaining - samples);
  }

  /** 停下前的 5ms 淡出：把最后一段波形拉到零，消除 stop 的爆点 */
  private writeFadeOut(u8: Uint8Array): void {
    const out = this.buffer.take(u8.byteLength);
    if (out.length > 0) { u8.set(out); } else { u8.fill(0); }
    const total = Math.floor(out.length / 2);
    const ramp = Math.min(this.fadeOutRemaining, total);
    if (ramp > 0) {
      const view = new Int16Array(u8.buffer, u8.byteOffset, total);
      for (let i = 0; i < ramp; i++) {
        const gain = Math.max(0, (this.fadeOutRemaining - i) / this.fadeSamples);
        view[i] = Math.round(view[i] * gain);
      }
      if (ramp < total) { view.fill(0, ramp); }
      this.fadeOutRemaining = Math.max(0, this.fadeOutRemaining - ramp);
    }
  }

  push(data: ArrayBuffer): void {
    if (this.stopping || this.stopped) return;
    this.buffer.push(data);
  }

  markSynthesisComplete(): void {
    this.buffer.markSynthesisComplete();
    this.scheduleChunkDone();
  }

  /** 下一段开始：保留流，只重置本段的完成状态；上一段尾音还在队列里也不会被丢掉 */
  beginChunk(): void {
    if (this.stopped || this.stopping) return;
    this.buffer.beginChunk();
    this.underrunBytes = 0;
    this.chunkDone = false;
  }

  /** writeData 回调只许写数据：推进/下一段 speak/notifyState 一律挪到回调外执行 */
  private scheduleChunkDone(): void {
    if (this.chunkDone || this.stopped || this.stopping) return;
    if (!this.buffer.checkFinished()) return;
    setTimeout((): void => {
      if (this.chunkDone || this.stopped || this.stopping) return;
      this.chunkDone = true;
      // 队列已空：剩余 PCM 都在 renderer 内部缓冲里，下一段直接续写即可，不再 drain/重建
      this.onFinished();
    }, 0);
  }

  private hardStop(): void {
    if (this.stopped) return;
    if (this.hardStopTimer >= 0) { clearTimeout(this.hardStopTimer); this.hardStopTimer = -1; }
    this.stopped = true;
    this.stopping = false;
    this.stopInternal();
  }

  private stopInternal(): void {
    if (this.renderer) {
      const r = this.renderer;
      this.renderer = null;
      // 只摘这条流自己的中断监听：保活流/其它 PCM 流还要继续收系统提示。
      this.interrupts.detach(r);
      r.stop().then((): Promise<void> => r.release()).catch((e: Error): void => {
        hilog.error(DOMAIN, TAG, 'renderer stop/release failed: %s', String(e));
      });
    }
  }

  /**
   * 停止播放并丢弃未播数据。
   * @param drainFirst 整章收尾传 true：先把 renderer 内部缓冲播完再停，避免削掉尾部几百毫秒；
   *                   暂停/打断传 false：5ms 淡出后立即停，避免暂停后还有尾音。
   */
  stop(drainFirst: boolean = false): void {
    if (this.stopped || this.stopping) return;
    this.stopping = true;
    const r = this.renderer;
    if (!r) {
      this.stopped = true;
      this.stopping = false;
      return;
    }
    if (drainFirst) {
      r.drain()
        .then((): void => { this.hardStop(); })
        .catch((e: Error): void => {
          hilog.error(DOMAIN, TAG, 'renderer drain failed, fallback stop: %s', String(e));
          this.hardStop();
        });
      return;
    }
    this.fadeOutRemaining = this.fadeSamples;
    // 保留队列，让最后 5ms 真实波形做淡出；两次 writeData 足够跑完，兜底 40ms 强制停
    this.hardStopTimer = setTimeout((): void => { this.hardStop(); }, PCM_STOP_FADE_TIMEOUT_MS);
  }

  /** 本段 underrun 字节数（诊断用） */
  getUnderrunBytes(): number { return this.underrunBytes; }

  /** 流还能不能复用：暂停/收尾过程中不能，必须重建 */
  canReuse(): boolean { return !this.stopped && !this.stopping; }

  getPlayedMs(): number { return playedMs(this.buffer.getPlayedBytes(), this.bytesPerMs); }
  getQueuedBytes(): number { return this.buffer.getQueuedBytes(); }
  isFinished(): boolean { return this.buffer.isFinished(); }
}
