import { textToSpeech } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';
import { splitTextIntoChunks, getParagraphIdx, buildSpeakParams } from './TTSChunker';
import { TTSState, TTSStateCallback, ENGINE_RECOVERY_MS, PENDING_COMPLETE_MS } from './TTSTypes';
import { FileLogger } from './FileLogger';
import { TtsEngineType, parseEngineType } from './TtsEngineType';
import { MultiTtsEngine } from './MultiTtsEngine';

export { TTSState, TTSStateCallback } from './TTSTypes';
export { TtsEngineType, engineTypeName, parseEngineType } from './TtsEngineType';

const TAG = 'TTSManager';
const DOMAIN = 0x9902;
const MAX_CHUNK_LENGTH = 8000;
const SPEED_KEY = 'tts_speed';
const ENGINE_KEY = 'tts_engine';

export class TTSManager {
  private static instance: TTSManager | null = null;
  private engine: textToSpeech.TextToSpeechEngine | null = null;
  private engineType: TtsEngineType = TtsEngineType.SYSTEM;
  private multiTts: MultiTtsEngine = MultiTtsEngine.getInstance();
  private chunks: string[] = [];
  private chunkParaMap: number[][] = [];
  private currentChunkIndex: number = 0;
  private isPlaying: boolean = false;
  private speed: number = 1.0;
  private stateCallback: TTSStateCallback | null = null;
  private chapterCompleteCallback: (() => void) | null = null;
  /** MultiTTS连续失败切回系统TTS时触发的回调（UI层注册显示提示） */
  private engineFailCallback: (() => void) | null = null;
  private requestId: string = '';
  private lastCompletedReqId: string = '';
  private lastStopTime: number = 0;
  private lastStartTime: number = 0;
  private lastSynthTime: number = 0;
  private lastCompleteTime: number = 0;
  private pendingCompleteTimer: number = -1;
  private pendingCompleteReqId: string = '';
  private recoveryTimerId: number = -1;
  private isSpeakingLock: boolean = false;
  private pendingText: string = '';
  private pendingStartChunk: number = 0;
  private nextChunks: string[] = [];
  private nextChunkParaMap: number[][] = [];

  private constructor() {}

  static getInstance(): TTSManager {
    if (!TTSManager.instance) { TTSManager.instance = new TTSManager(); }
    return TTSManager.instance;
  }

  onStateChange(callback: TTSStateCallback): void { this.stateCallback = callback; }
  onChapterComplete(callback: () => void): void { this.chapterCompleteCallback = callback; }
  /** 注册MultiTTS连续失败切回回调（UI层调用，切回时显示提示） */
  onEngineFail(callback: () => void): void { this.engineFailCallback = callback; }

  notifyState(): void {
    if (this.stateCallback) { this.stateCallback({ isPlaying: this.isPlaying, currentChunk: this.currentChunkIndex, totalChunks: this.chunks.length, speed: this.speed }); }
  }

  triggerChapterComplete(): void {
    if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
  }

  /**
   * 获取当前引擎类型。
   */
  getEngineType(): TtsEngineType { return this.engineType; }

  /**
   * 设置引擎类型（供SettingsView调用）。
   * 如果引擎类型变化，需要recreate。
   */
  setEngineType(type: TtsEngineType): void {
    if (this.engineType !== type) {
      this.engineType = type;
      Storage.getInstance().put(ENGINE_KEY, type === TtsEngineType.MULTITTS ? '1' : '0');
    }
  }

  /** 用户手动选择MultiTTS时重置失败计数器 */
  resetMultiTtsFailures(): void {
    this.multiTts.resetFailureCount();
  }

  /**
   * MultiTTS连续失败后自动切回系统TTS引擎。
   * 由MultiTtsEngine的失败回调触发。
   */
  private fallbackToSystemEngine(): void {
    FileLogger.getInstance().logCritical(TAG,
      '[fallbackToSystemEngine] MultiTTS连续失败，自动切回系统TTS引擎');
    // 停止当前MultiTTS播放
    this.multiTts.stop();
    // 切换引擎类型并持久化
    this.engineType = TtsEngineType.SYSTEM;
    Storage.getInstance().put(ENGINE_KEY, '0');
    // 通知UI层显示提示
    if (this.engineFailCallback) {
      const cb = this.engineFailCallback;
      this.engineFailCallback = null;
      cb();
    }
    this.notifyState();
    // 异步创建系统引擎
    this.init().then(() => {
      FileLogger.getInstance().log(TAG,
        '[fallbackToSystemEngine] 系统TTS引擎已创建，切换完成');
    }).catch((e: Error) => {
      FileLogger.getInstance().logCritical(TAG,
        `[fallbackToSystemEngine] 系统TTS引擎创建失败: ${e.message}`);
    });
  }

  async init(): Promise<void> {
    // 读取引擎类型
    const savedEngine = Storage.getInstance().get(ENGINE_KEY, '0');
    this.engineType = parseEngineType(savedEngine);

    // 读取语速
    try { this.speed = parseFloat(Storage.getInstance().get(SPEED_KEY, '1.0')) || 1.0; } catch (e) { this.speed = 1.0; }

    // 注册MultiTTS失败回调 — 连续失败达上限后自动切回系统TTS
    this.multiTts.setEngineFailureCallback(() => { this.fallbackToSystemEngine(); });

    if (this.engineType === TtsEngineType.MULTITTS) {
      // MultiTTS引擎 — 不需要createEngine，直接初始化参数
      this.multiTts.setParams('', this.speed, 1.0, 1.0);
      FileLogger.getInstance().log(TAG, '[init] MultiTTS engine ready');
      if (this.pendingText) { const t = this.pendingText; const c = this.pendingStartChunk; this.pendingText = ''; this.pendingStartChunk = 0; this.speak(t, c); }
      return;
    }

    // 系统TTS引擎
    if (this.engine) { return; }
    try {
      this.engine = await this.createSystemEngine();
      this.engine.setListener(this.createListener());
      FileLogger.getInstance().log(TAG, '[init] system engine created (v2 playType:1)');
      if (this.pendingText) { const t = this.pendingText; const c = this.pendingStartChunk; this.pendingText = ''; this.pendingStartChunk = 0; this.speak(t, c); }
    } catch (e) { const err = e as BusinessError; hilog.error(DOMAIN, TAG, '[init] FAILED: %s', err.message); throw new Error(err.message); }
  }

  /**
   * 创建系统TTS引擎（原VoiceSelector逻辑，person=0默认）。
   */
  private async createSystemEngine(): Promise<textToSpeech.TextToSpeechEngine> {
    hilog.info(DOMAIN, TAG, '[createSystemEngine] language=zh-CN person=0');
    const initParams: textToSpeech.CreateEngineParams = {
      language: 'zh-CN', person: 0, online: 1,
      extraParams: { 'style': 'interaction-broadcast', 'locate': 'CN', 'name': 'EngineName' } as Record<string, Object>,
    };
    try {
      const engine = await textToSpeech.createEngine(initParams);
      hilog.info(DOMAIN, TAG, '[createSystemEngine] OK');
      return engine;
    } catch (e) {
      hilog.error(DOMAIN, TAG, '[createSystemEngine] FAILED: %s', String(e));
      FileLogger.getInstance().logCritical(TAG, `[createSystemEngine] FAILED: ${String(e)}`);
      throw new Error(String(e));
    }
  }

  async recreateEngine(): Promise<void> {
    if (this.engineType === TtsEngineType.MULTITTS) {
      this.multiTts.shutdown();
      this.multiTts.setParams('', this.speed, 1.0, 1.0);
      FileLogger.getInstance().log(TAG, '[recreateEngine] MultiTTS reset');
      return;
    }
    if (this.engine) { try { this.engine.shutdown(); } catch (e) { hilog.warn(DOMAIN, TAG, '[recreateEngine] shutdown: %s', (e as Error).message); } this.engine = null; }
    FileLogger.getInstance().log(TAG, '[recreateEngine] old engine shut down, re-initializing');
    await this.init();
  }

  speak(text: string, startChunk: number = 0): void {
    if (this.engineType === TtsEngineType.SYSTEM && !this.engine) {
      this.pendingText = text; this.pendingStartChunk = startChunk; return;
    }
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks; this.chunkParaMap = r.chunkParaMap;
    this.currentChunkIndex = (startChunk > 0 && startChunk < this.chunks.length) ? startChunk : 0;
    this.isPlaying = true;
    if (this.engineType === TtsEngineType.MULTITTS) {
      this.speakCurrentChunkMultiTts();
    } else {
      const isEngineBusy = this.lastStopTime > 0 && this.lastCompletedReqId !== this.requestId;
      if (isEngineBusy) { this.stopAndSpeak(() => {}, true); } else { this.speakCurrentChunk(); }
    }
    FileLogger.getInstance().log(TAG, `[speak] engine=${this.engineType === TtsEngineType.MULTITTS ? 'MultiTTS' : 'SYSTEM'} len=${text.length} chunks=${this.chunks.length}`);
  }

  preloadNextChunks(text: string): void {
    if (!text || text.length === 0) return;
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.nextChunks = r.chunks; this.nextChunkParaMap = r.chunkParaMap;
  }

  speakPreloaded(): boolean {
    if (this.nextChunks.length === 0) { return false; }
    this.chunks = this.nextChunks; this.chunkParaMap = this.nextChunkParaMap;
    this.nextChunks = []; this.nextChunkParaMap = [];
    this.currentChunkIndex = 0; this.isPlaying = true;
    if (this.engineType === TtsEngineType.MULTITTS) {
      this.speakCurrentChunkMultiTts();
    } else {
      this.requestId = Date.now().toString() + '-' + this.currentChunkIndex;
      this.doSpeak();
    }
    FileLogger.getInstance().log(TAG, `[speakPreloaded] chunks=${this.chunks.length}`);
    return true;
  }

  splitText(text: string): string[] {
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks; this.chunkParaMap = r.chunkParaMap; return r.chunks;
  }

  getCurrentParagraphIdx(): number { return getParagraphIdx(this.chunkParaMap, this.currentChunkIndex); }

  // ─── 系统TTS路径 ───

  speakCurrentChunk(): void {
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) { this.isPlaying = false; this.notifyState(); return; }
    const timeSinceStop = Date.now() - this.lastStopTime;
    if (timeSinceStop >= ENGINE_RECOVERY_MS) { this.doSpeak(); return; }
    const delay = ENGINE_RECOVERY_MS - timeSinceStop;
    this.recoveryTimerId = setTimeout(() => { this.recoveryTimerId = -1; this.doSpeak(); }, delay) as number;
  }

  private doSpeak(): void {
    if (this.isSpeakingLock) { FileLogger.getInstance().logCritical(TAG, '[doSpeak] SKIP concurrent lock'); return; }
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) { this.isPlaying = false; this.notifyState(); return; }
    this.isSpeakingLock = true;
    this.requestId = Date.now().toString() + '-' + this.currentChunkIndex;
    const params = buildSpeakParams(this.speed, 0.8, 1.0, this.requestId);
    try {
      this.engine.speak(this.chunks[this.currentChunkIndex], params);
    } catch (e) { hilog.error(DOMAIN, TAG, 'engine.speak failed: %s', String(e)); this.isPlaying = false; this.notifyState(); }
    FileLogger.getInstance().log(TAG, `[doSpeak] idx=${this.currentChunkIndex}/${this.chunks.length} reqId=${this.requestId}`);
  }

  // ─── MultiTTS路径 ───

  private speakCurrentChunkMultiTts(): void {
    if (this.currentChunkIndex >= this.chunks.length) {
      this.isPlaying = false; this.notifyState();
      if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
      return;
    }
    this.isSpeakingLock = true;
    this.multiTts.setParams('', this.speed, 1.0, 1.0);
    this.multiTts.speakChunk(
      this.chunks[this.currentChunkIndex],
      this.speed,
      () => {
        // onComplete
        FileLogger.getInstance().log(TAG, `[multiTts onComplete] idx=${this.currentChunkIndex}/${this.chunks.length}`);
        this.isSpeakingLock = false;
        if (!this.isPlaying) { return; }
        this.currentChunkIndex++;
        if (this.currentChunkIndex < this.chunks.length) {
          this.speakCurrentChunkMultiTts();
        } else {
          this.isPlaying = false; this.notifyState();
          if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
        }
      },
      (code: number, msg: string) => {
        // onError
        FileLogger.getInstance().logCritical(TAG, `[multiTts onError] code=${code} msg=${msg}`);
        this.isSpeakingLock = false;
        const wasPlaying = this.isPlaying;
        this.isPlaying = false; this.notifyState();
        if (!wasPlaying) return;
        this.currentChunkIndex++;
        if (this.currentChunkIndex < this.chunks.length) {
          this.isPlaying = true;
          this.speakCurrentChunkMultiTts();
        } else {
          this.triggerChapterComplete();
        }
      },
    );
    this.notifyState();
  }

  onChunkComplete(): void {
    FileLogger.getInstance().log(TAG, `[onChunkComplete] idx=${this.currentChunkIndex}/${this.chunks.length}`);
    this.lastCompletedReqId = this.requestId;
    this.currentChunkIndex++;
    if (this.isPlaying && this.currentChunkIndex < this.chunks.length) { this.speakCurrentChunk(); return; }
    if (this.currentChunkIndex >= this.chunks.length) {
      this.isPlaying = false; this.notifyState();
      if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
    }
  }

  private createListener(): textToSpeech.SpeakListener {
    return {
      onStart: (reqId: string, response: textToSpeech.StartResponse) => {
        FileLogger.getInstance().log(TAG, `onStart reqId=${reqId} sr=${response.sampleRate}`);
        this.lastStartTime = Date.now();
        if (!this.isSpeakingLock) { this.isSpeakingLock = true; }
        this.notifyState();
      },
      onComplete: (reqId: string, response: textToSpeech.CompleteResponse) => {
        const elapsed = this.lastStartTime > 0 ? Date.now() - this.lastStartTime : 0;
        if (response.type === 0) { this.lastSynthTime = Date.now(); return; }
        FileLogger.getInstance().log(TAG, `onComplete type=1 reqId=${reqId} elapsed=${elapsed}ms`);
        this.lastCompleteTime = Date.now();
        this.isSpeakingLock = false;
        if (reqId !== this.requestId || reqId === this.lastCompletedReqId) return;
        this.pendingCompleteReqId = reqId;
        this.pendingCompleteTimer = setTimeout(() => {
          this.pendingCompleteTimer = -1;
          if (this.pendingCompleteReqId === reqId) {
            this.pendingCompleteReqId = '';
            this.lastCompletedReqId = reqId;
            this.onChunkComplete();
          }
        }, PENDING_COMPLETE_MS) as number;
      },
      onStop: (reqId: string, response: textToSpeech.StopResponse) => {
        FileLogger.getInstance().logCritical(TAG, `onStop reqId=${reqId} type=${response.type} playing=${this.isPlaying}`);
        this.isSpeakingLock = false;
        if (this.pendingCompleteTimer !== -1) { clearTimeout(this.pendingCompleteTimer); this.pendingCompleteTimer = -1; this.pendingCompleteReqId = ''; }
        if (this.isPlaying && reqId !== this.lastCompletedReqId) {
          this.lastStopTime = Date.now(); this.lastCompletedReqId = reqId;
          this.speakCurrentChunk();
        }
      },
      onData: (_reqId: string, _audioData: ArrayBuffer, _response: textToSpeech.SynthesisResponse) => {},
      onError: (reqId: string, errorCode: number, errorMessage: string) => {
        FileLogger.getInstance().logCritical(TAG, `onError code=${errorCode} msg=${errorMessage} reqId=${reqId}`);
        this.isSpeakingLock = false;
        if (reqId !== this.requestId) return;
        const wasPlaying = this.isPlaying;
        this.isPlaying = false; this.notifyState();
        if (!wasPlaying) return;
        this.currentChunkIndex++;
        if (this.currentChunkIndex < this.chunks.length) { this.isPlaying = true; this.speakCurrentChunk(); } else { this.triggerChapterComplete(); }
      },
    };
  }

  pause(): void {
    if (this.pendingCompleteTimer !== -1) { clearTimeout(this.pendingCompleteTimer); this.pendingCompleteTimer = -1; this.pendingCompleteReqId = ''; }
    this.isSpeakingLock = false;
    this.isPlaying = false; this.lastCompletedReqId = this.requestId;
    this.lastStopTime = Date.now();
    if (this.engineType === TtsEngineType.MULTITTS) {
      this.multiTts.stop();
    } else if (this.engine) {
      this.engine.stop();
    }
    this.notifyState();
    FileLogger.getInstance().log(TAG, 'pause');
  }

  resume(): void {
    if (this.engineType === TtsEngineType.MULTITTS) {
      if (this.currentChunkIndex >= this.chunks.length) return;
      this.isPlaying = true;
      this.speakCurrentChunkMultiTts();
      FileLogger.getInstance().log(TAG, `[resume] MultiTTS idx=${this.currentChunkIndex}`);
      return;
    }
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) return;
    this.isPlaying = true; this.speakCurrentChunk();
    FileLogger.getInstance().log(TAG, `resume idx=${this.currentChunkIndex}`);
  }

  next(): void { if (this.currentChunkIndex < this.chunks.length - 1) { this.stopAndSpeak(() => { this.currentChunkIndex++; }, this.isPlaying); } }
  previous(): void { if (this.currentChunkIndex > 0) { this.stopAndSpeak(() => { this.currentChunkIndex--; }, this.isPlaying); } }

  setSpeed(speed: number): void {
    this.speed = Math.max(0.5, Math.min(2.0, isNaN(speed) ? 1.0 : speed));
    Storage.getInstance().put(SPEED_KEY, String(this.speed));
    if (this.isPlaying && this.chunks.length > 0 && this.currentChunkIndex < this.chunks.length) { this.stopAndSpeak(() => {}, true); } else { this.notifyState(); }
  }

  private stopAndSpeak(afterStop: () => void, shouldSpeak: boolean): void {
    if (this.pendingCompleteTimer !== -1) { clearTimeout(this.pendingCompleteTimer); this.pendingCompleteTimer = -1; this.pendingCompleteReqId = ''; }
    this.isSpeakingLock = false;
    this.lastCompletedReqId = this.requestId; this.lastStopTime = Date.now();
    if (this.engineType === TtsEngineType.MULTITTS) {
      this.multiTts.stop();
    } else if (this.engine) {
      this.engine.stop();
    }
    afterStop();
    if (shouldSpeak) {
      if (this.engineType === TtsEngineType.MULTITTS) { this.speakCurrentChunkMultiTts(); } else { this.speakCurrentChunk(); }
    } else { this.notifyState(); }
  }

  getSpeed(): number { return this.speed; }
  getCurrentChunk(): number { return this.currentChunkIndex; }
  isEngineReady(): boolean {
    if (this.engineType === TtsEngineType.MULTITTS) { return true; }
    return this.engine !== null;
  }
  hasContent(): boolean { return this.chunks.length > 0; }
  isCurrentlyPlaying(): boolean { return this.isPlaying; }
  isSpeakingLocked(): boolean { return this.isSpeakingLock; }
  getRecoveryTimerId(): number { return this.recoveryTimerId; }
  getLastCompleteTime(): number { return this.lastCompleteTime; }

  clear(): void { if (this.chunks.length === 0 && this.currentChunkIndex === 0 && !this.isPlaying && this.requestId === "") return;
    FileLogger.getInstance().log(TAG, `clear chunks=${this.chunks.length} idx=${this.currentChunkIndex}`);
    if (this.pendingCompleteTimer !== -1) { clearTimeout(this.pendingCompleteTimer); this.pendingCompleteTimer = -1; this.pendingCompleteReqId = ''; }
    this.isSpeakingLock = false;
    this.chunks = []; this.chunkParaMap = []; this.nextChunks = []; this.nextChunkParaMap = [];
    this.currentChunkIndex = 0; this.isPlaying = false;
    this.requestId = ''; this.lastCompletedReqId = '';
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
  }

  shutdown(): void {
    FileLogger.getInstance().logCritical(TAG, 'shutdown: engine shutting down');
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
    if (this.engineType === TtsEngineType.MULTITTS) {
      this.multiTts.shutdown();
      FileLogger.getInstance().log(TAG, 'shutdown: MultiTTS engine shut down');
    } else if (this.engine) {
      try { this.engine.shutdown(); } catch (e) { hilog.error(DOMAIN, TAG, 'shutdown failed: %s', String(e)); }
      this.engine = null;
      FileLogger.getInstance().log(TAG, 'shutdown: system engine shut down');
    }
    this.isPlaying = false; this.chunks = []; this.isSpeakingLock = false;
  }
}
