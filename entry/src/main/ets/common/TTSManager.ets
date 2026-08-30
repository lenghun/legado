import { textToSpeech } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';
import { splitTextIntoChunks, getParagraphIdx, buildSpeakParams } from './TTSChunker';
import { TTSState, TTSStateCallback, ENGINE_RECOVERY_MS } from './TTSTypes';
import { FileLogger } from './FileLogger';
import { shouldSkipOnComplete, shouldReplayOnStop } from './TTSStateMachineFlow';

export { TTSState, TTSStateCallback } from './TTSTypes';

const TAG = 'TTSManager';
const DOMAIN = 0x9902;
const MAX_CHUNK_LENGTH = 8000;
const SPEED_KEY = 'tts_speed';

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
  private recoveryTimerId: number = -1;
  private isSpeakingLock: boolean = false;
  private wasInterrupted: boolean = false;
  private isUserPaused: boolean = false;
  private needSkipNextOnStop: boolean = false;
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
    // 读取语速
    try { this.speed = parseFloat(Storage.getInstance().get(SPEED_KEY, '1.0')) || 1.0; } catch (e) { this.speed = 1.0; }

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
   * 创建系统TTS引擎，person=0默认。
   */
  private async createSystemEngine(): Promise<textToSpeech.TextToSpeechEngine> {
    hilog.info(DOMAIN, TAG, '[createSystemEngine] language=zh-CN person=0');
    const initParams: textToSpeech.CreateEngineParams = {
      language: 'zh-CN', person: 0, online: 1,
      extraParams: { 'style': 'interaction-broadcast', 'locate': 'CN' } as Record<string, Object>,
    };
    try {
      const engine = await textToSpeech.createEngine(initParams);
      FileLogger.getInstance().log(TAG, `[createSystemEngine] engine created, extraParams=${JSON.stringify(initParams.extraParams)}`);
      hilog.info(DOMAIN, TAG, '[createSystemEngine] OK');
      return engine;
    } catch (e) {
      hilog.error(DOMAIN, TAG, '[createSystemEngine] FAILED: %s', String(e));
      FileLogger.getInstance().logCritical(TAG, `[createSystemEngine] FAILED: ${String(e)}`);
      throw new Error(String(e));
    }
  }

  async recreateEngine(): Promise<void> {
    if (this.engine) { try { this.engine.shutdown(); } catch (e) { hilog.warn(DOMAIN, TAG, '[recreateEngine] shutdown: %s', (e as Error).message); } this.engine = null; }
    FileLogger.getInstance().log(TAG, '[recreateEngine] old engine shut down, re-initializing');
    await this.init();
  }

  speak(text: string, startChunk: number = 0): void {
    // 正在播放时不重复调用
    if (this.isPlaying) { return; }
    if (!this.engine) {
      this.pendingText = text; this.pendingStartChunk = startChunk; return;
    }
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks; this.chunkParaMap = r.chunkParaMap;
    this.currentChunkIndex = (startChunk > 0 && startChunk < this.chunks.length) ? startChunk : 0;
    this.isPlaying = true;
    this.wasInterrupted = false;
    this.isUserPaused = false;
    this.needSkipNextOnStop = false;
    const isEngineBusy = this.lastStopTime > 0 && this.lastCompletedReqId !== this.requestId;
    if (isEngineBusy) { this.stopAndSpeak(() => {}, true); } else { this.speakCurrentChunk(); }
    FileLogger.getInstance().log(TAG, `[speak] engine=SYSTEM len=${text.length} chunks=${this.chunks.length}`);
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
    this.wasInterrupted = false; this.isUserPaused = false;
    this.needSkipNextOnStop = false;
    this.requestId = Date.now().toString() + '-' + this.currentChunkIndex;
    this.doSpeak();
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
              this.wasInterrupted = false;  // 新request开始播放，清除中断标记
              this.needSkipNextOnStop = false;  // 新speak开始，清除pause延迟标记
              if (!this.isSpeakingLock) { this.isSpeakingLock = true; }
              this.notifyState();
            },
      onComplete: (reqId: string, response: textToSpeech.CompleteResponse) => {
        const elapsed = this.lastStartTime > 0 ? Date.now() - this.lastStartTime : 0;
        if (response.type === 0) { this.lastSynthTime = Date.now(); return; }
        FileLogger.getInstance().logCritical(TAG, `onComplete type=1 reqId=${reqId} elapsed=${elapsed}ms curIdx=${this.currentChunkIndex} wasInterrupted=${this.wasInterrupted}`);
        this.lastCompleteTime = Date.now();
        this.isSpeakingLock = false;
        const reqIdMatches = reqId === this.requestId;
        const alreadyCompleted = reqId === this.lastCompletedReqId;
        const decision = shouldSkipOnComplete(this.wasInterrupted, reqIdMatches, alreadyCompleted);
        if (decision.skip) {
          FileLogger.getInstance().logCritical(TAG, `onComplete → SKIPPED (${decision.reason})`);
          return;
        }
        this.lastCompletedReqId = reqId;
        this.onChunkComplete();
      },
      onStop: (reqId: string, response: textToSpeech.StopResponse) => {
        FileLogger.getInstance().logCritical(TAG, `onStop reqId=${reqId} type=${response.type} playing=${this.isPlaying} curIdx=${this.currentChunkIndex} wasInterrupted=${this.wasInterrupted} isUserPaused=${this.isUserPaused} currentReqId=${this.requestId}`);
        this.isSpeakingLock = false;
        // 如果是旧request的stop回调（pause/stopAndSpeak的延迟onStop），不重播
        if (reqId !== this.requestId) {
          FileLogger.getInstance().logCritical(TAG, `onStop → SKIPPED (stale reqId, current=${this.requestId})`);
          return;
        }
        // pause的延迟onStop（reqId已被新speak覆盖时不会走到这里；clear清空requestId后speak设新reqId）
        if (this.needSkipNextOnStop) {
          this.needSkipNextOnStop = false;
          FileLogger.getInstance().logCritical(TAG, 'onStop → SKIPPED (pause delay)');
          return;
        }
        const stopDecision = shouldReplayOnStop(this.isPlaying, this.isUserPaused);
        if (stopDecision.shouldReplay) {
          // 系统中断（锁屏/音频抢占）——标记中断，重播当前chunk
          this.wasInterrupted = true;
          FileLogger.getInstance().logCritical(TAG, `onStop → INTERRUPTED, replaying chunk ${this.currentChunkIndex}`);
          this.lastStopTime = Date.now();
          this.lastCompletedReqId = '';
          this.speakCurrentChunk();
        } else {
          FileLogger.getInstance().logCritical(TAG, `onStop → SKIPPED (${stopDecision.reason})`);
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
    const stack = new Error().stack || '';
    const caller = stack.split('\n').slice(1, 4).map((s: string) => s.trim()).join(' | ');
    FileLogger.getInstance().logCritical(TAG, `pause CALLED FROM: ${caller}`);
    this.isSpeakingLock = false;
    this.isUserPaused = true;
    this.needSkipNextOnStop = true;  // 标记下一次onStop是pause的延迟stop，应跳过
    this.isPlaying = false; this.lastCompletedReqId = this.requestId;
    this.lastStopTime = Date.now();
    if (this.engine) {
      this.engine.stop();
    }
    this.notifyState();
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
    this.isSpeakingLock = false;
    this.lastCompletedReqId = this.requestId; this.lastStopTime = Date.now();
    if (this.engine) {
      this.engine.stop();
    }
    afterStop();
    if (shouldSpeak) {
      this.speakCurrentChunk();
    } else { this.notifyState(); }
  }

  getSpeed(): number { return this.speed; }
  getCurrentChunk(): number { return this.currentChunkIndex; }
  isEngineReady(): boolean {
    return this.engine !== null;
  }
  hasContent(): boolean { return this.chunks.length > 0; }
  isCurrentlyPlaying(): boolean { return this.isPlaying; }
  isSpeakingLocked(): boolean { return this.isSpeakingLock; }
  markInterrupted(): void { this.wasInterrupted = true; FileLogger.getInstance().logCritical(TAG, 'markInterrupted: wasInterrupted=true'); }
  getRecoveryTimerId(): number { return this.recoveryTimerId; }
  getLastCompleteTime(): number { return this.lastCompleteTime; }

  clear(): void { if (this.chunks.length === 0 && this.currentChunkIndex === 0 && !this.isPlaying && this.requestId === "") return;
    FileLogger.getInstance().log(TAG, `clear chunks=${this.chunks.length} idx=${this.currentChunkIndex}`);
    this.isSpeakingLock = false;
    this.chunks = []; this.chunkParaMap = []; this.nextChunks = []; this.nextChunkParaMap = [];
    this.currentChunkIndex = 0; this.isPlaying = false;
    this.requestId = ''; this.lastCompletedReqId = '';
    this.needSkipNextOnStop = false;
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
  }

  shutdown(): void {
    FileLogger.getInstance().logCritical(TAG, 'shutdown: engine shutting down');
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
    if (this.engine) {
      try { this.engine.shutdown(); } catch (e) { hilog.error(DOMAIN, TAG, 'shutdown failed: %s', String(e)); }
      this.engine = null;
      FileLogger.getInstance().log(TAG, 'shutdown: system engine shut down');
    }
    this.isPlaying = false; this.chunks = []; this.isSpeakingLock = false;
  }
}
