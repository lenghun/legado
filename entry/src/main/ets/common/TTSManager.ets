import { textToSpeech } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';
import { splitTextIntoChunks, getParagraphIdx, buildSpeakParams } from './TTSChunker';
import { TTSState, TTSStateCallback, ENGINE_RECOVERY_MS, PENDING_COMPLETE_MS } from './TTSTypes';
import { VoiceSelector } from './VoiceSelector';
import { FileLogger } from './FileLogger';

export { TTSState, TTSStateCallback } from './TTSTypes';

const TAG = 'TTSManager';
const DOMAIN = 0x9902;
const MAX_CHUNK_LENGTH = 8000;
const SPEED_KEY = 'tts_speed';

/** TTSManager v2 — 事件驱动（playType:1）. 系统播放，onComplete=完成推进. 引擎/声音委托 VoiceSelector. */
export class TTSManager {
  private static instance: TTSManager | null = null;
  private engine: textToSpeech.TextToSpeechEngine | null = null;
  private chunks: string[] = [];
  private chunkParaMap: number[][] = [];
  private currentChunkIndex: number = 0;
  private isPlaying: boolean = false;
  private speed: number = 1.0;
  private stateCallback: TTSStateCallback | null = null;
  private chapterCompleteCallback: (() => void) | null = null;
  private requestId: string = '';
  private lastCompletedReqId: string = '';
  private lastStopTime: number = 0;
  private lastStartTime: number = 0;
  private lastSynthTime: number = 0;
  private lastCompleteTime: number = 0;
  private pendingCompleteTimer: number = -1;
  private pendingCompleteReqId: string = '';
  private recoveryTimerId: number = -1;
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

  notifyState(): void {
    if (this.stateCallback) { this.stateCallback({ isPlaying: this.isPlaying, currentChunk: this.currentChunkIndex, totalChunks: this.chunks.length, speed: this.speed }); }
  }

  triggerChapterComplete(): void {
    if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
  }

  async init(): Promise<void> {
    hilog.info(DOMAIN, TAG, '[init] start — engine=%s', String(this.engine !== null));
    if (this.engine) { hilog.info(DOMAIN, TAG, '[init] engine already exists, skip'); return; }
    try {
      const saved = Storage.getInstance().get(SPEED_KEY, '1.0');
      this.speed = parseFloat(saved) || 1.0;
      hilog.info(DOMAIN, TAG, '[init] speed=%s', String(this.speed));
    } catch (e) { this.speed = 1.0; }
    try {
      const person = VoiceSelector.getInstance().loadSaved();
      hilog.info(DOMAIN, TAG, '[init] person=%d → createEngine', person);
      this.engine = await VoiceSelector.getInstance().createEngine();
      this.engine.setListener(this.createListener());
      hilog.info(DOMAIN, TAG, '[init] engine created + listener set (v2 playType:1)');
      if (this.pendingText) { const t = this.pendingText; const c = this.pendingStartChunk; this.pendingText = ''; this.pendingStartChunk = 0; hilog.info(DOMAIN, TAG, '[init] pendingText → speak'); this.speak(t, c); }
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, '[init] FAILED: code=%d msg=%s', err.code, err.message);
      throw new Error(err.message);
    }
  }

  /** Recreate engine after a voice/person change. Called by VoiceSelector.setPerson. */
  async recreateEngine(): Promise<void> {
    hilog.info(DOMAIN, TAG, '[recreateEngine] start — engine=%s isPlaying=%s', String(this.engine !== null), String(this.isPlaying));
    if (this.engine) {
      try { this.engine.shutdown(); hilog.info(DOMAIN, TAG, '[recreateEngine] old engine shutdown OK'); }
      catch (e) { hilog.warn(DOMAIN, TAG, '[recreateEngine] shutdown failed: %s', (e as Error).message); }
      this.engine = null;
    }
    hilog.info(DOMAIN, TAG, '[recreateEngine] calling init()...');
    await this.init();
    hilog.info(DOMAIN, TAG, '[recreateEngine] init done — engine=%s', String(this.engine !== null));
  }

  /** Start speaking text. Long text is split into chunks. startChunk: resume from index. */
  speak(text: string, startChunk: number = 0): void {
    if (!this.engine) { hilog.info(DOMAIN, TAG, '[speak] engine not ready, queueing'); this.pendingText = text; this.pendingStartChunk = startChunk; return; }
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks; this.chunkParaMap = r.chunkParaMap;
    this.currentChunkIndex = (startChunk > 0 && startChunk < this.chunks.length) ? startChunk : 0;
    this.isPlaying = true;
    const isEngineBusy = this.lastStopTime > 0 && this.lastCompletedReqId !== this.requestId;
    hilog.info(DOMAIN, TAG, '[speak] len=%d chunk=%d/%d busy=%s', text.length, startChunk, this.chunks.length, String(isEngineBusy));
    if (isEngineBusy) { this.stopAndSpeak(() => {}, true); } else { this.speakCurrentChunk(); }
    FileLogger.getInstance().log(TAG, `[speak] len=${text.length} chunks=${this.chunks.length} start=${startChunk}`);
  }

  /** Preload next page chunks (no playback). */
  preloadNextChunks(text: string): void {
    if (!text || text.length === 0) return;
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.nextChunks = r.chunks; this.nextChunkParaMap = r.chunkParaMap;
    hilog.info(DOMAIN, TAG, '[preloadNextChunks] %d chunks', this.nextChunks.length);
  }

  /** Speak preloaded chunks directly (skips split + engine.stop recovery). Returns false if no data. */
  speakPreloaded(): boolean {
    if (this.nextChunks.length === 0) { hilog.info(DOMAIN, TAG, '[speakPreloaded] no data → fallback'); return false; }
    this.chunks = this.nextChunks; this.chunkParaMap = this.nextChunkParaMap;
    this.nextChunks = []; this.nextChunkParaMap = [];
    this.currentChunkIndex = 0; this.isPlaying = true;
    this.requestId = Date.now().toString() + '-' + this.currentChunkIndex;
    hilog.info(DOMAIN, TAG, '[speakPreloaded] %d chunks → doSpeak', this.chunks.length);
    this.doSpeak();
    FileLogger.getInstance().log(TAG, `[speakPreloaded] chunks=${this.chunks.length}`);
    return true;
  }

  /** Split text into chunks (public wrapper for tests + external callers). */
  splitText(text: string): string[] {
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks; this.chunkParaMap = r.chunkParaMap; return r.chunks;
  }

  /** Returns the paragraph index (relative to TTS text) currently being read */
  getCurrentParagraphIdx(): number { return getParagraphIdx(this.chunkParaMap, this.currentChunkIndex); }

  speakCurrentChunk(): void {
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) { this.isPlaying = false; this.notifyState(); return; }
    const timeSinceStop = Date.now() - this.lastStopTime;
    if (timeSinceStop >= ENGINE_RECOVERY_MS) { this.doSpeak(); return; }
    const delay = ENGINE_RECOVERY_MS - timeSinceStop;
    this.recoveryTimerId = setTimeout(() => { this.recoveryTimerId = -1; this.doSpeak(); }, delay) as number;
  }

  private doSpeak(): void {
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) { hilog.info(DOMAIN, TAG, '[doSpeak] no content → isPlaying=false'); this.isPlaying = false; this.notifyState(); return; }
    this.requestId = Date.now().toString() + '-' + this.currentChunkIndex;
    hilog.info(DOMAIN, TAG, '[doSpeak] reqId=%s chunkIndex=%d/%d chunkLen=%d', this.requestId, this.currentChunkIndex, this.chunks.length, this.chunks[this.currentChunkIndex].length);
    const params = buildSpeakParams(this.speed, 0.8, 1.0, this.requestId); // queueMode:0 = FLUSH
    try {
      this.engine.speak(this.chunks[this.currentChunkIndex], params);
    } catch (e) { hilog.error(DOMAIN, TAG, 'engine.speak failed: %s', String(e)); this.isPlaying = false; this.notifyState(); }
    FileLogger.getInstance().log(TAG, `[doSpeak] idx=${this.currentChunkIndex}/${this.chunks.length} reqId=${this.requestId}`);
  }

  onChunkComplete(): void {
    hilog.info(DOMAIN, TAG, '[onChunkComplete] chunkIndex=%d/%d → advance', this.currentChunkIndex, this.chunks.length);
    FileLogger.getInstance().log(TAG, `[onChunkComplete] idx=${this.currentChunkIndex}/${this.chunks.length}`); this.lastCompletedReqId = this.requestId;
    this.currentChunkIndex++;
    if (this.isPlaying && this.currentChunkIndex < this.chunks.length) { this.speakCurrentChunk(); return; }
    if (this.currentChunkIndex >= this.chunks.length) {
      this.isPlaying = false; this.notifyState();
      if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
    }
  }

  // ponytail: listener inlined here (was TTSListener.ets) — direct private-field access, no accessor bloat
  private createListener(): textToSpeech.SpeakListener {
    return {
      onStart: (reqId: string, response: textToSpeech.StartResponse) => {
        hilog.info(DOMAIN, TAG, 'onStart: reqId=%s audioType=%s sampleRate=%d', reqId, response.audioType, response.sampleRate);
        FileLogger.getInstance().log(TAG, `onStart reqId=${reqId} sr=${response.sampleRate}`);
        this.lastStartTime = Date.now(); this.notifyState();
      },
      onComplete: (reqId: string, response: textToSpeech.CompleteResponse) => {
        const elapsed = this.lastStartTime > 0 ? Date.now() - this.lastStartTime : 0;
        if (response.type === 0) { this.lastSynthTime = Date.now(); hilog.info(DOMAIN, TAG, 'onComplete: type=0 reqId=%s elapsed=%dms', reqId, elapsed); return; }
        hilog.info(DOMAIN, TAG, 'onComplete: type=1 reqId=%s elapsed=%dms', reqId, elapsed);
        FileLogger.getInstance().log(TAG, `onComplete type=1 reqId=${reqId} elapsed=${elapsed}ms`);
        this.lastCompleteTime = Date.now();
        // 标记当前 chunk 已完成，但不立即推进 — 等 200ms 内如果没有 onStop 就推进
        // 锁屏时 onComplete 和 onStop 几乎同时触发，onStop 会取消这个延迟推进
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
        hilog.info(DOMAIN, TAG, 'onStop: reqId=%s type=%d playing=%s', reqId, response.type, String(this.isPlaying));
        FileLogger.getInstance().log(TAG, `onStop reqId=${reqId} type=${response.type} playing=${this.isPlaying}`);
        // 如果有 pending complete，取消它 — 这是锁屏冻结，不是真正播完
        if (this.pendingCompleteTimer !== -1) { clearTimeout(this.pendingCompleteTimer); this.pendingCompleteTimer = -1; this.pendingCompleteReqId = ''; hilog.warn(DOMAIN, TAG, 'onStop: cancelled pending complete — freeze detected'); }
        // 锁屏/后台停止 — 恢复重播当前 chunk（不推进）
        // speakCurrentChunk 内部已有 ENGINE_RECOVERY_MS 延迟，不再外层包 setTimeout
        if (this.isPlaying && reqId !== this.lastCompletedReqId) {
          this.lastStopTime = Date.now(); this.lastCompletedReqId = reqId;
          this.speakCurrentChunk();
        }
      },
      onData: (reqId: string, audioData: ArrayBuffer, response: textToSpeech.SynthesisResponse) => {},
      onError: (reqId: string, errorCode: number, errorMessage: string) => {
        hilog.error(DOMAIN, TAG, 'TTS error: code=%d msg=%s', errorCode, errorMessage);
        FileLogger.getInstance().log(TAG, `onError code=${errorCode} msg=${errorMessage} reqId=${reqId}`);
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
    if (!this.engine) return;
    if (this.pendingCompleteTimer !== -1) { clearTimeout(this.pendingCompleteTimer); this.pendingCompleteTimer = -1; this.pendingCompleteReqId = ''; }
    this.isPlaying = false; this.lastCompletedReqId = this.requestId;
    this.lastStopTime = Date.now(); this.engine.stop(); this.notifyState();
    FileLogger.getInstance().log(TAG, 'pause');
  }

  resume(): void {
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
    hilog.info(DOMAIN, TAG, '[stopAndSpeak] recoveryDelay=%dms speak=%s', Date.now() - this.lastStopTime < ENGINE_RECOVERY_MS ? ENGINE_RECOVERY_MS - (Date.now() - this.lastStopTime) : 0, String(shouldSpeak));
    this.lastCompletedReqId = this.requestId; this.lastStopTime = Date.now();
    if (this.engine) this.engine.stop();
    afterStop();
    if (shouldSpeak) { this.speakCurrentChunk(); } else { this.notifyState(); }
  }

  getSpeed(): number { return this.speed; }
  getCurrentChunk(): number { return this.currentChunkIndex; }
  isEngineReady(): boolean { return this.engine !== null; }
  hasContent(): boolean { return this.chunks.length > 0; }
  isCurrentlyPlaying(): boolean { return this.isPlaying; }
  getPerson(): number { return VoiceSelector.getInstance().getPerson(); }
  /** Timestamp of last TTS onComplete(type=1) — playback finished. 0 if none. Used by AVSessionManager stop debounce. */
  getLastCompleteTime(): number { return this.lastCompleteTime; }

  clear(): void {
    hilog.info(DOMAIN, TAG, '[clear] chunks=%d idx=%d playing=%s', this.chunks.length, this.currentChunkIndex, String(this.isPlaying));
    FileLogger.getInstance().log(TAG, `clear chunks=${this.chunks.length} idx=${this.currentChunkIndex}`);
    if (this.pendingCompleteTimer !== -1) { clearTimeout(this.pendingCompleteTimer); this.pendingCompleteTimer = -1; this.pendingCompleteReqId = ''; }
    this.chunks = []; this.chunkParaMap = []; this.nextChunks = []; this.nextChunkParaMap = [];
    this.currentChunkIndex = 0; this.isPlaying = false;
    this.requestId = ''; this.lastCompletedReqId = '';
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
  }

  shutdown(): void {
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
    if (this.engine) { try { this.engine.shutdown(); } catch (e) { hilog.error(DOMAIN, TAG, 'shutdown failed: %s', String(e)); } this.engine = null; }
    this.isPlaying = false; this.chunks = [];
  }
}
