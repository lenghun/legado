/**
 * TtsOnlineBridge.ets — 在线语音通道的装配与开关
 *
 * TTSManager 只保留「什么时候该用在线通道」这一个判断，其余（读配置、建引擎、回调转发、
 * 模式切换时的重建）都在这里，避免编排类继续膨胀（orchestrator 预算 600 行）。
 *
 * 模式语义：enabled=false 时全部方法退化为空操作，TTSManager 走系统引擎与 PCM 通道。
 */
import { Storage } from '@audiobook/shared-infra';
import { FileLogger } from '@audiobook/shared-infra';
import {
  OnlineTtsConfig, DEFAULT_ONLINE_TTS_CONFIG, normalizeOnlineConfig, serializeOnlineConfig,
  deserializeOnlineConfig, clampSpeed, ONLINE_MAX_CHUNK_CHARS, onlineStartWatchdogMs,
} from '@audiobook/playback-core';
import { OnlineTtsEngine, OnlineTtsHost } from './OnlineTtsEngine';

const TAG = 'TTSManager';
/** 在线语音配置键（与系统 TTS 配置并存，互不覆盖）。 */
const ONLINE_CFG_KEY = 'online_tts_config_v1';

/** 桥需要编排层提供的能力，避免它反向摸 TTSManager 的私有字段。 */
export interface OnlineBridgeHost {
  currentRequestId(): string;
  filesDir(): string;
  /** 音频即将出声：停掉 start 看门狗。 */
  onSegmentStarted(): void;
  onSegmentFinished(reqId: string): void;
  onSegmentError(reqId: string, code: number, reason: string): void;
  /** AVPlayer 被系统抢焦点进 paused：转给编排层的中断恢复入口。 */
  onSystemInterruptStop(): void;
  pause(): void;
  rebuildSystemEngine(): Promise<void>;
}

/** 用具名类承载在线引擎回调（ArkTS 禁无类型对象字面量）。 */
class OnlineHostBridge implements OnlineTtsHost {
  fStarted: (reqId: string) => void = (_r: string): void => {};
  fFinished: (reqId: string) => void = (_r: string): void => {};
  fError: (reqId: string, code: number, reason: string) => void = (_r: string, _c: number, _m: string): void => {};
  fPaused: (reqId: string) => void = (_r: string): void => {};
  onStarted(reqId: string): void { this.fStarted(reqId); }
  onFinished(reqId: string): void { this.fFinished(reqId); }
  onError(reqId: string, code: number, reason: string): void { this.fError(reqId, code, reason); }
  onSystemPaused(reqId: string): void { this.fPaused(reqId); }
}

export class TtsOnlineBridge {
  private engine: OnlineTtsEngine | null = null;
  private cfg: OnlineTtsConfig = DEFAULT_ONLINE_TTS_CONFIG;
  private host: OnlineBridgeHost | null = null;

  attach(host: OnlineBridgeHost): void { this.host = host; }

  isActive(): boolean { return this.engine !== null; }

  /** 当前段 HTTP 是否仍在途：起播看门狗据此把重试让给 HTTP 层，避免重复请求打架。 */
  isFetching(reqId: string): boolean { return this.engine !== null && this.engine.isFetching(reqId); }

  /** 在等 HTTP 时把哑死看门狗按这一段自己的合成预算顺延；不返回 -1 = 不必顺延。 */
  startExtensionMs(reqId: string, chars: number): number {
    return this.isFetching(reqId) ? onlineStartWatchdogMs(chars) : -1;
  }

  /** 切网/断网：掐掉在途合成，由 TtsNetworkWait 用新网络重发同一段。 */
  cancelInflight(reason: string): void {
    if (!this.engine) { return; }
    this.engine.cancelInflight(reason);
    // 等网重发必经此路：每次都换到另一端再试（主备地址/密码各自独立），不等 3 次阈值。
    if (reason === 'netRetry') { this.engine.flipEndpointForRetry('netRetry'); }
  }

  getConfig(): OnlineTtsConfig { return this.cfg; }

  /** 遗留整页切段路径的字数上限（阅读主路径已改为「一个自然段 = 一次请求」，不走这里）。 */
  chunkLimit(fallback: number): number { return this.isActive() ? ONLINE_MAX_CHUNK_CHARS : fallback; }

  /** 读配置并（按需）建引擎；返回是否已切到在线通道。 */
  load(): boolean {
    this.cfg = this.readConfig();
    if (!this.cfg.enabled) {
      FileLogger.getInstance().log(TAG, '[online] disabled in config → system tts');
      return false;
    }
    // 已有引擎就复用（续读全量重置只重置播放态，缓存/在途请求要留下来），不重建。
    if (this.engine !== null) {
      this.engine.setConfig(this.cfg);
      return true;
    }
    this.build();
    return this.engine !== null;
  }

  private readConfig(): OnlineTtsConfig {
    try {
      return deserializeOnlineConfig(Storage.getInstance().get(ONLINE_CFG_KEY, ''));
    } catch (e) {
      return normalizeOnlineConfig(DEFAULT_ONLINE_TTS_CONFIG);
    }
  }

  private build(): void {
    if (!this.host) {
      FileLogger.getInstance().logCritical(TAG, '[online] build failed: host not attached');
      return;
    }
    const bridge = new OnlineHostBridge();
    bridge.fStarted = (reqId: string): void => {
      if (!this.host || reqId !== this.host.currentRequestId()) { return; }
      this.host.onSegmentStarted();
    };
    bridge.fFinished = (reqId: string): void => {
      if (!this.host || reqId !== this.host.currentRequestId()) { return; }
      this.host.onSegmentFinished(reqId);
    };
    bridge.fError = (reqId: string, code: number, reason: string): void => {
      if (!this.host || reqId !== this.host.currentRequestId()) { return; }
      FileLogger.getInstance().logCritical(TAG, `[online] error reqId=${reqId} code=${code} ${reason}`);
      this.host.onSegmentError(reqId, code, reason);
    };
    bridge.fPaused = (reqId: string): void => {
      if (!this.host || reqId !== this.host.currentRequestId()) { return; }
      FileLogger.getInstance().logCritical(TAG,
        `[online] AVPlayer paused by system reqId=${reqId} → auto resume`);
      this.host.onSystemInterruptStop();
    };
    this.engine = new OnlineTtsEngine(this.cfg, this.host.filesDir(), bridge);
    FileLogger.getInstance().log(TAG,
      `[online] engine ready voice=${this.cfg.voice} speed=${this.cfg.speed} prefetch=${this.cfg.prefetch}`);
  }

  /** 读一段：text 取 chunks[index]，following 是后面几段（页内剩余 + 下一页首段）。 */
  speak(chunks: string[], index: number, following: string[], reqId: string): void {
    if (!this.engine || index < 0 || index >= chunks.length) { return; }
    const text: string = chunks[index];
    this.engine.speak(text, following, reqId);
    FileLogger.getInstance().log(TAG,
      `[online] speak chunk=${index}/${chunks.length} chars=${text.length} prefetch=${following.length} reqId=${reqId}`);
  }

  /** 预取深度（0 = 关）：编排层据此组装 following 队列，避免两边各算一套。 */
  prefetchDepth(): number { return this.cfg.prefetch; }

  /** 预热指定文本的音频：不消费、不推进，章末提前备下一章首页用。 */
  warm(texts: string[]): void {
    if (this.engine) { this.engine.warmTexts(texts); }
  }

  /** 阅读页调语速时同步：在线段必须用新语速重新合成，旧缓存由 setConfig 清掉。 */
  setSpeed(speed: number): void {
    const next: number = clampSpeed(speed);
    if (next === this.cfg.speed) { return; }
    this.cfg = normalizeOnlineConfig({
      enabled: this.cfg.enabled, baseUrl: this.cfg.baseUrl, backupUrl: this.cfg.backupUrl,
      password: this.cfg.password, backupPassword: this.cfg.backupPassword,
      voice: this.cfg.voice, speed: next,
      pitch: this.cfg.pitch, style: this.cfg.style, volume: this.cfg.volume, prefetch: this.cfg.prefetch,
      timeoutSec: this.cfg.timeoutSec,
    });
    if (this.engine) { this.engine.setConfig(this.cfg); }
  }

  stop(): void {
    if (this.engine) { this.engine.stop(); }
  }

  /**
   * 续读前的全量重置：停播、丢预备播放器、作废本代回调；引擎与已合成音频留在原地。
   * 返回是否在线通道接管（false = 没启用在线，调用方走系统引擎那条路）。
   */
  resetForResume(): boolean {
    if (this.engine === null) { return false; }
    this.engine.resetPlaybackState();
    FileLogger.getInstance().logCritical(TAG, '[online] full reset (synthesized audio kept)');
    return true;
  }

  dispose(): void {
    if (this.engine) {
      // 先掐在途 HTTP：引擎对象马上被丢掉，不掐的话这些请求会占着连接跑满读超时，
      // 后续请求跟着一起排队超时（真机表现为「点播放一直没声」）。
      this.engine.cancelInflight('dispose');
      this.engine.stop();
      this.engine.clearCache();
      this.engine = null;
    }
  }

  /**
   * 应用新配置：同模式只更新参数；模式切换则停播、拆旧通道、按需重建另一条通道。
   * 返回是否已切到在线通道（调用方据此决定要不要再用系统引擎）。
   */
  async apply(cfg: OnlineTtsConfig): Promise<boolean> {
    const next: OnlineTtsConfig = normalizeOnlineConfig(cfg);
    const keepOnline: boolean = next.enabled && this.engine !== null;
    this.cfg = next;
    Storage.getInstance().put(ONLINE_CFG_KEY, serializeOnlineConfig(next));
    if (keepOnline) {
      if (this.engine) { this.engine.setConfig(next); }
      FileLogger.getInstance().log(TAG, `[online] config updated in place voice=${next.voice} speed=${next.speed}`);
      return true;
    }
    if (this.host) { this.host.pause(); }
    this.dispose();
    if (next.enabled) {
      this.build();
      return this.engine !== null;
    }
    if (this.host) { await this.host.rebuildSystemEngine(); }
    return false;
  }
}

/** 可绑定回调的宿主适配器：让编排层用闭包注入，避免为 6 个方法写一个具名类。 */
export class OnlineHostAdapter implements OnlineBridgeHost {
  fReqId: () => string = (): string => '';
  fFilesDir: () => string = (): string => '';
  fStarted: () => void = (): void => {};
  fFinished: (reqId: string) => void = (_r: string): void => {};
  fError: (reqId: string, code: number, reason: string) => void = (_r: string, _c: number, _m: string): void => {};
  fPaused: (reqId: string) => void = (_r: string): void => {};
  fStop: () => void = (): void => {};
  fPause: () => void = (): void => {};
  fRebuild: () => Promise<void> = async (): Promise<void> => {};
  currentRequestId(): string { return this.fReqId(); }
  filesDir(): string { return this.fFilesDir(); }
  onSegmentStarted(): void { this.fStarted(); }
  onSegmentFinished(reqId: string): void { this.fFinished(reqId); }
  onSegmentError(reqId: string, code: number, reason: string): void { this.fError(reqId, code, reason); }
  onSystemInterruptStop(): void { this.fStop(); }
  pause(): void { this.fPause(); }
  rebuildSystemEngine(): Promise<void> { return this.fRebuild(); }
}
