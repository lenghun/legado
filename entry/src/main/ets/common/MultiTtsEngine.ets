/**
 * MultiTtsEngine — MultiTTS转发器HTTP引擎
 *
 * 通过HTTP请求 http://localhost:8774/forward 获取TTS音频。
 * MultiTTS返回的是完整音频流（WAV/MP3），不是流式PCM回调。
 *
 * 流程：
 * 1. HTTP请求获取完整音频数据（ArrayBuffer）
 * 2. 用AudioRenderer播放（通过writeData回调推送PCM数据）
 * 3. 播放完成后请求下一段
 *
 * 支持stop()停止播放、isBusy()查询。
 */

import { http } from '@kit.NetworkKit';
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { FileLogger } from './FileLogger';

const TAG = 'MultiTtsEngine';
const DOMAIN = 0x9902;

/** MultiTTS API地址 */
export const MULTITTS_BASE_URL: string = 'http://localhost:8774/forward';
/** MultiTTS请求超时（ms） — TTS合成可能较慢 */
const REQUEST_TIMEOUT_MS: number = 30000;
/** 默认voice（发音人ID，空字符串表示使用服务端默认） */
const DEFAULT_VOICE: string = '';
/** 默认音量 */
const DEFAULT_VOLUME: number = 1.0;
/** 默认音调 */
const DEFAULT_PITCH: number = 1.0;
/** 轮询间隔（ms） */
const POLL_INTERVAL_MS: number = 100;
/** 最大轮询次数（60秒） */
const MAX_POLLS: number = 600;
/** 连续失败次数上限，达到后停止请求并通知TTSManager切回系统TTS */
const MAX_CONSECUTIVE_FAILURES: number = 3;
/** MultiTTS失败回调类型（由TTSManager注册） */
export type MultiTtsFailureCallback = () => void;

/**
 * 构建MultiTTS请求URL。
 * 纯函数，可被UT直接测试。
 *
 * @param text 朗读文本（必填）
 * @param voice 发音人ID（默认空）
 * @param speed 语速 0.5-2.0
 * @param pitch 音调 0.5-1.5
 * @param volume 音量 默认1.0
 * @return 完整的GET请求URL
 */
export function buildMultiTtsUrl(
  text: string,
  voice: string,
  speed: number,
  pitch: number,
  volume: number,
): string {
  const safeSpeed = Math.max(0.5, Math.min(2.0, isNaN(speed) ? 1.0 : speed));
  const safePitch = Math.max(0.5, Math.min(1.5, isNaN(pitch) ? 1.0 : pitch));
  const safeVolume = Math.max(0.0, Math.min(1.0, isNaN(volume) ? 1.0 : volume));
  const params: string[] = [];
  params.push('text=' + encodeURIComponent(text));
  if (voice && voice.length > 0) {
    params.push('voice=' + encodeURIComponent(voice));
  }
  params.push('speed=' + safeSpeed.toString());
  params.push('pitch=' + safePitch.toString());
  params.push('volume=' + safeVolume.toString());
  // 请求WAV格式（避免MP3解码）
  params.push('format=wav');
  return MULTITTS_BASE_URL + '?' + params.join('&');
}

/**
 * 剥离WAV头（44字节标准WAV头），返回纯PCM数据。
 * 如果不是WAV格式（数据太短），原样返回。
 */
function stripWavHeader(data: ArrayBuffer): ArrayBuffer {
  if (data.byteLength < 44) { return data; }
  const view = new Uint8Array(data);
  // 检查WAV头: "RIFF"...."WAVE"
  if (view[0] === 0x52 && view[1] === 0x49 && view[2] === 0x46 && view[3] === 0x46 &&
      view[8] === 0x57 && view[9] === 0x41 && view[10] === 0x56 && view[11] === 0x45) {
    return data.slice(44);
  }
  return data;
}

/**
 * MultiTTS引擎 — 负责HTTP请求+AudioRenderer播放。
 *
 * 设计：
 * - 单例（与TTSManager配合）
 * - speakChunk(text, speed) 请求一段文本的音频并播放，播放完成后回调
 * - stop() 停止当前播放和请求
 * - isBusy() 查询是否正在播放或请求中
 */
export class MultiTtsEngine {
  private static instance: MultiTtsEngine | null = null;
  private renderer: audio.AudioRenderer | null = null;
  private httpRequest: http.HttpRequest | null = null;
  private busy: boolean = false;
  private stopped: boolean = false;
  private speed: number = 1.0;
  private voice: string = DEFAULT_VOICE;
  private volume: number = DEFAULT_VOLUME;
  private pitch: number = DEFAULT_PITCH;
  private onCompleteCallback: (() => void) | null = null;
  private onErrorCallback: ((code: number, msg: string) => void) | null = null;
  private pcmData: ArrayBuffer | null = null;
  private pcmOffset: number = 0;
  private writeDataCb: ((buffer: ArrayBuffer) => void) | null = null;
  private pollTimerId: number = -1;
  /** 连续失败计数器 */
  private consecutiveFailures: number = 0;
  /** MultiTTS失败回调（由TTSManager注册，连续失败达上限时通知） */
  private onEngineFailure: MultiTtsFailureCallback | null = null;

  private constructor() {}

  static getInstance(): MultiTtsEngine {
    if (!MultiTtsEngine.instance) {
      MultiTtsEngine.instance = new MultiTtsEngine();
    }
    return MultiTtsEngine.instance;
  }

  /**
   * 注册失败回调（由TTSManager调用）。
   * 连续失败达上限后触发，TTSManager收到通知后应切回系统TTS。
   */
  setEngineFailureCallback(cb: MultiTtsFailureCallback): void {
    this.onEngineFailure = cb;
  }

  /**
   * 重置连续失败计数器（成功后或切回系统TTS后调用）。
   */
  resetFailureCount(): void {
    this.consecutiveFailures = 0;
  }

  /**
   * 获取当前连续失败次数（供测试/诊断）。
   */
  getConsecutiveFailures(): number {
    return this.consecutiveFailures;
  }

  /** 检查是否已达失败上限，已满则停止请求并通知TTSManager */
  private checkAndNotifyFailure(): boolean {
    if (this.consecutiveFailures >= MAX_CONSECUTIVE_FAILURES) {
      FileLogger.getInstance().logCritical(TAG,
        `[checkAndNotifyFailure] 连续失败${this.consecutiveFailures}次，停止MultiTTS，切回系统TTS`);
      if (this.onEngineFailure) {
        const cb = this.onEngineFailure;
        this.onEngineFailure = null;
        cb();
      }
      return true;
    }
    return false;
  }

  /**
   * 设置参数（由TTSManager调用）。
   */
  setParams(voice: string, speed: number, pitch: number, volume: number): void {
    this.voice = voice;
    this.speed = Math.max(0.5, Math.min(2.0, isNaN(speed) ? 1.0 : speed));
    this.pitch = Math.max(0.5, Math.min(1.5, isNaN(pitch) ? 1.0 : pitch));
    this.volume = Math.max(0.0, Math.min(1.0, isNaN(volume) ? 1.0 : volume));
  }

  /**
   * 播放一段文本：HTTP请求→AudioRenderer播放→完成回调。
   *
   * @param text 朗读文本
   * @param speed 语速
   * @param onComplete 播放完成回调
   * @param onError 错误回调
   */
  async speakChunk(
    text: string,
    speed: number,
    onComplete: () => void,
    onError: (code: number, msg: string) => void,
  ): Promise<void> {
    if (this.busy) {
      FileLogger.getInstance().logCritical(TAG, '[speakChunk] SKIP — engine busy');
      onError(-1, 'engine busy');
      return;
    }
    // 连续失败达上限，拒绝请求
    if (this.consecutiveFailures >= MAX_CONSECUTIVE_FAILURES) {
      FileLogger.getInstance().logCritical(TAG,
        `[speakChunk] SKIP — consecutiveFailures=${this.consecutiveFailures} >= ${MAX_CONSECUTIVE_FAILURES}`);
      onError(-4, 'MultiTTS disabled: too many failures');
      return;
    }
    if (text.length === 0) {
      onComplete();
      return;
    }

    this.busy = true;
    this.stopped = false;
    this.speed = Math.max(0.5, Math.min(2.0, isNaN(speed) ? 1.0 : speed));
    this.onCompleteCallback = onComplete;
    this.onErrorCallback = onError;

    const url = buildMultiTtsUrl(text, this.voice, this.speed, this.pitch, this.volume);
    FileLogger.getInstance().log(TAG, `[speakChunk] url=${url.substring(0, 80)}... textLen=${text.length}`);

    try {
      const audioData = await this.fetchAudio(url);
      // HTTP请求成功，重置连续失败计数
      this.consecutiveFailures = 0;
      if (this.stopped) {
        FileLogger.getInstance().log(TAG, '[speakChunk] stopped after fetch');
        return;
      }
      if (audioData.byteLength === 0) {
        FileLogger.getInstance().logCritical(TAG, '[speakChunk] empty audio response');
        this.busy = false;
        onError(-2, 'empty audio response');
        return;
      }
      await this.playAudio(audioData);
    } catch (e) {
      if (this.stopped) {
        FileLogger.getInstance().log(TAG, '[speakChunk] stopped (in catch)');
        return;
      }
      const err = e as BusinessError;
      this.consecutiveFailures++;
      FileLogger.getInstance().logCritical(TAG,
        `[speakChunk] ERROR code=${err.code} msg=${err.message} consecutiveFailures=${this.consecutiveFailures}/${MAX_CONSECUTIVE_FAILURES}`);
      this.busy = false;
      // 连续失败达上限，停止重试并通知TTSManager切回系统TTS
      this.checkAndNotifyFailure();
      onError(err.code, err.message);
    }
  }

  /**
   * HTTP请求获取音频数据。
   */
  private async fetchAudio(url: string): Promise<ArrayBuffer> {
    this.httpRequest = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: { 'Accept': 'audio/wav' } as Record<string, string>,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        usingCache: false,
        priority: 0,
        connectTimeout: REQUEST_TIMEOUT_MS,
        readTimeout: REQUEST_TIMEOUT_MS,
      };
      const response = await this.httpRequest.request(url, options);
      const result = response.result as ArrayBuffer;
      FileLogger.getInstance().log(TAG, `[fetchAudio] OK bytes=${result.byteLength}`);
      return result;
    } finally {
      if (this.httpRequest) {
        try { this.httpRequest.destroy(); } catch (e) { /* ignore */ }
        this.httpRequest = null;
      }
    }
  }

  /**
   * 用AudioRenderer播放音频数据。
   * WAV格式：16-bit PCM, 16kHz, 单声道。
   *
   * 使用writeData回调模式：系统请求更多数据时触发回调，
   * 我们在回调中从pcmData按需推送PCM数据。
   */
  private async playAudio(audioData: ArrayBuffer): Promise<void> {
    // 剥离WAV头，获取纯PCM数据
    this.pcmData = stripWavHeader(audioData);
    this.pcmOffset = 0;

    // 创建AudioRenderer — 16kHz 16-bit mono PCM
    const audioStreamInfo: audio.AudioStreamInfo = {
      samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
      channels: audio.AudioChannel.CHANNEL_1,
      sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
      encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW,
    };
    const audioRendererInfo: audio.AudioRendererInfo = {
      usage: audio.StreamUsage.STREAM_USAGE_AUDIOBOOK,
      rendererFlags: 0,
    };
    const audioRendererOptions: audio.AudioRendererOptions = {
      streamInfo: audioStreamInfo,
      rendererInfo: audioRendererInfo,
    };

    this.renderer = await audio.createAudioRenderer(audioRendererOptions);
    const renderer = this.renderer;

    // writeData回调 — 系统请求更多PCM数据时触发
    this.writeDataCb = (buffer: ArrayBuffer) => {
      if (this.stopped || !this.pcmData) {
        // 写入静音
        const view = new Uint8Array(buffer);
        view.fill(0);
        return;
      }
      const srcView = new Uint8Array(this.pcmData);
      const dstView = new Uint8Array(buffer);
      const remaining = srcView.length - this.pcmOffset;
      if (remaining <= 0) {
        // 数据已全部写入，填充静音
        dstView.fill(0);
        return;
      }
      const toWrite = Math.min(dstView.length, remaining);
      for (let i = 0; i < toWrite; i++) {
        dstView[i] = srcView[this.pcmOffset + i];
      }
      this.pcmOffset += toWrite;
      // 如果buffer没填满，剩余部分填充静音
      for (let i = toWrite; i < dstView.length; i++) {
        dstView[i] = 0;
      }
    };

    renderer.on('writeData', this.writeDataCb);

    try {
      await renderer.start();
      if (this.stopped) {
        await this.cleanupRenderer();
        return;
      }
      // 开始轮询检查播放是否完成
      this.pollPlaybackProgress(renderer);
    } catch (e) {
      FileLogger.getInstance().logCritical(TAG, `[playAudio] start failed: ${String(e)}`);
      await this.cleanupRenderer();
      this.busy = false;
      if (this.onErrorCallback && !this.stopped) {
        const cb = this.onErrorCallback;
        this.onErrorCallback = null;
        cb(-3, String(e));
      }
    }
  }

  /**
   * 轮询检查PCM数据是否已全部消费完毕。
   * 当pcmOffset >= pcmData.length时，播放完成。
   */
  private pollPlaybackProgress(renderer: audio.AudioRenderer): void {
    let pollCount: number = 0;
    this.pollTimerId = setInterval(() => {
      pollCount++;
      if (this.stopped) {
        this.clearPollTimer();
        this.cleanupRenderer();
        this.busy = false;
        return;
      }
      if (pollCount >= MAX_POLLS) {
        FileLogger.getInstance().logCritical(TAG, '[pollPlaybackProgress] timeout');
        this.clearPollTimer();
        this.cleanupRenderer();
        this.busy = false;
        this.fireComplete();
        return;
      }
      // 检查是否所有PCM数据都已写入AudioRenderer
      if (this.pcmData && this.pcmOffset >= this.pcmData.byteLength) {
        // 给一些额外时间让renderer消费完缓冲区中的数据
        // 简单策略：再等几个轮询周期后结束
        if (pollCount % 5 === 0) { // 每500ms检查一次
          this.clearPollTimer();
          this.cleanupRenderer();
          this.busy = false;
          this.fireComplete();
        }
      }
    }, POLL_INTERVAL_MS) as number;
  }

  /**
   * 触发完成回调。
   */
  private fireComplete(): void {
    if (this.onCompleteCallback && !this.stopped) {
      const cb = this.onCompleteCallback;
      this.onCompleteCallback = null;
      cb();
    }
  }

  /**
   * 清除轮询定时器。
   */
  private clearPollTimer(): void {
    if (this.pollTimerId !== -1) {
      clearInterval(this.pollTimerId);
      this.pollTimerId = -1;
    }
  }

  /**
   * 清理AudioRenderer资源。
   */
  private async cleanupRenderer(): Promise<void> {
    this.clearPollTimer();
    if (this.renderer) {
      if (this.writeDataCb) {
        try { this.renderer.off('writeData', this.writeDataCb); } catch (e) { /* ignore */ }
        this.writeDataCb = null;
      }
      try { await this.renderer.stop(); } catch (e) { /* may already be stopped */ }
      try { await this.renderer.release(); } catch (e) { /* ignore */ }
      this.renderer = null;
    }
    this.pcmData = null;
    this.pcmOffset = 0;
  }

  /**
   * 停止当前播放和HTTP请求。
   */
  stop(): void {
    FileLogger.getInstance().log(TAG, '[stop]');
    this.stopped = true;
    if (this.httpRequest) {
      try { this.httpRequest.destroy(); } catch (e) { /* ignore */ }
      this.httpRequest = null;
    }
    this.cleanupRenderer();
    this.busy = false;
    this.onCompleteCallback = null;
    this.onErrorCallback = null;
  }

  /**
   * 查询是否正在播放/请求中。
   */
  isBusy(): boolean {
    return this.busy;
  }

  /**
   * 关闭引擎，释放所有资源。
   */
  shutdown(): void {
    this.stop();
  }
}
