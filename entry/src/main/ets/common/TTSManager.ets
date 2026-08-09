import { textToSpeech } from '@kit.CoreSpeechKit';
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';
import { splitTextIntoChunks, getParagraphIdx, buildSpeakParams } from './TTSChunker';
import { createAudiobookRenderer } from './TTSAudioHelper';
import { AVSessionManager } from './AVSessionManager';

const TAG = 'TTSManager';
const DOMAIN = 0x9902;
const MAX_CHUNK_LENGTH = 8000;
const SPEED_KEY = 'tts_speed';

export interface TTSState {
  isPlaying: boolean;
  currentChunk: number;
  totalChunks: number;
  speed: number;
}
export type TTSStateCallback = (state: TTSState) => void;

/**
 * TTSManager v2 — 事件驱动架构（playType:1）
 * 系统自己播放，onComplete = 播放完成，直接推进。
 * 不使用 AudioRenderer，不估算时间，不需要定时器。
 */
export class TTSManager {
  private static instance: TTSManager | null = null;
  private engine: textToSpeech.TextToSpeechEngine | null = null;
  private chunks: string[] = [];
  private chunkParaMap: number[][] = [];
  private currentChunkIndex: number = 0;
  private speed: number = 1.0;
  private person: number = 0;
  private isPlaying: boolean = false;
  private stateCallback: TTSStateCallback | null = null;
  private chapterCompleteCallback: (() => void) | null = null;
  private requestId: string = '';
  private lastCompletedReqId: string = '';
  private lastStopTime: number = 0;
  private lastStartTime: number = 0;
  private recoveryTimerId: number = -1;
  private pendingText: string = '';
  private pendingStartChunk: number = 0;
  private static readonly ENGINE_RECOVERY_MS: number = 200;

  private constructor() {}

  static getInstance(): TTSManager {
    if (!TTSManager.instance) { TTSManager.instance = new TTSManager(); }
    return TTSManager.instance;
  }

  onStateChange(callback: TTSStateCallback): void { this.stateCallback = callback; }
  onChapterComplete(callback: () => void): void { this.chapterCompleteCallback = callback; }

  private notifyState(): void {
    if (this.stateCallback) {
      this.stateCallback({ isPlaying: this.isPlaying, currentChunk: this.currentChunkIndex, totalChunks: this.chunks.length, speed: this.speed });
    }
  }

  async init(): Promise<void> {
    if (this.engine) return;
    try {
      const saved = Storage.getInstance().get(SPEED_KEY, '1.0');
      this.speed = parseFloat(saved) || 1.0;
      const savedPerson = Storage.getInstance().get('tts_person', '0');
      this.person = parseInt(savedPerson) || 0;
    } catch (e) { this.speed = 1.0; this.person = 0; }

    const initParams: textToSpeech.CreateEngineParams = {
      language: 'zh-CN', person: this.person, online: 1,
      extraParams: { 'style': 'interaction-broadcast', 'locate': 'CN', 'name': 'EngineName' } as Record<string, Object>,
    };
    try {
      this.engine = await textToSpeech.createEngine(initParams);
      this.engine.setListener({
        onStart: (reqId: string, response: textToSpeech.StartResponse) => {
          const elapsed = this.lastStartTime > 0 ? Date.now() - this.lastStartTime : 0;
          hilog.info(DOMAIN, TAG, 'onStart: reqId=%s audioType=%s sampleRate=%d', reqId, response.audioType, response.sampleRate);
          this.lastStartTime = Date.now();
          this.notifyState();
        },
        onComplete: (reqId: string, response: textToSpeech.CompleteResponse) => {
          const elapsed = this.lastStartTime > 0 ? Date.now() - this.lastStartTime : 0;
          hilog.info(DOMAIN, TAG, 'onComplete: type=%d reqId=%s elapsed=%dms', response.type, reqId, elapsed);
          if (response.type === 1 && elapsed < 100) {
            hilog.warn(DOMAIN, TAG, 'onComplete(type=1) too fast (%dms) — possible engine issue', elapsed);
          }
          if (response.type !== 1) return; // type=0 合成完成，忽略
          if (reqId !== this.requestId) return;
          if (reqId === this.lastCompletedReqId) return;
          this.lastCompletedReqId = reqId;
          this.onChunkComplete();
        },
        onStop: (reqId: string, response: textToSpeech.StopResponse) => {
          hilog.info(DOMAIN, TAG, 'onStop: reqId=%s type=%d', reqId, response.type);
          // 只有系统自动停止（非 stopAndSpeak 主动触发）才重播
          // stopAndSpeak 主动 stop 时 lastCompletedReqId===reqId → 不重播
          if (this.isPlaying && reqId !== this.lastCompletedReqId && response.type === 0) {
            hilog.info(DOMAIN, TAG, 'onStop: system auto-stop detected, re-speaking chunk %d', this.currentChunkIndex);
            this.lastStopTime = Date.now();
            setTimeout(() => {
              if (this.isPlaying) { this.speakCurrentChunk(); }
            }, TTSManager.ENGINE_RECOVERY_MS);
          }
        },
        onData: (reqId: string, audioData: ArrayBuffer, response: textToSpeech.SynthesisResponse) => {
          // v2: playType:1 不回调 onData，此处保留只为兼容
        },
        onError: (reqId: string, errorCode: number, errorMessage: string) => {
          hilog.error(DOMAIN, TAG, 'TTS error: code=%d msg=%s', errorCode, errorMessage);
          if (reqId === this.requestId) {
            const wasPlaying = this.isPlaying;
            this.isPlaying = false;
            this.notifyState();
            if (wasPlaying) {
              this.currentChunkIndex++;
              if (this.currentChunkIndex < this.chunks.length) {
                this.isPlaying = true;
                this.speakCurrentChunk();
              } else if (this.chapterCompleteCallback) {
                this.chapterCompleteCallback();
              }
            }
          }
        },
      });
      hilog.info(DOMAIN, TAG, 'TTS engine created (v2 playType:1)');
      if (this.pendingText) { const t = this.pendingText; const c = this.pendingStartChunk; this.pendingText = ''; this.pendingStartChunk = 0; this.speak(t, c); }
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'TTS init failed: code=%d msg=%s', err.code, err.message);
      throw new Error(err.message);
    }
  }

  /** Start speaking text. Long text is split into chunks. startChunk: resume from index. */
  speak(text: string, startChunk: number = 0): void {
    hilog.info(DOMAIN, TAG, '[speak] textLen=%d startChunk=%d engineReady=%s', text.length, startChunk, String(this.engine !== null));
    if (!this.engine) {
      hilog.info(DOMAIN, TAG, '[speak] engine not ready → queueing text');
      this.pendingText = text;
      this.pendingStartChunk = startChunk;
      return;
    }
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks;
    this.chunkParaMap = r.chunkParaMap;
    this.currentChunkIndex = (startChunk > 0 && startChunk < this.chunks.length) ? startChunk : 0;
    this.isPlaying = true;
    // 翻页场景：引擎可能正在播放上一页 → 先 stop 再 speak（错题#1: stop→speak 时序）
    // 判断：当前 chunk 是否还在播放（reqId 未完成）
    const isEngineBusy = this.lastStopTime > 0 && this.lastCompletedReqId !== this.requestId;
    hilog.info(DOMAIN, TAG, '[speak] isEngineBusy=%s lastStopTime=%d lastCompletedReqId=%s requestId=%s',
      String(isEngineBusy), this.lastStopTime, this.lastCompletedReqId, this.requestId);
    if (isEngineBusy) {
      // 引擎正在播放 → stopAndSpeak 处理 ENGINE_RECOVERY_MS 延迟
      this.stopAndSpeak(() => {}, true);
    } else {
      this.speakCurrentChunk();
    }
  }

  /** Split text into chunks (public wrapper for tests + external callers). */
  splitText(text: string): string[] {
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks;
    this.chunkParaMap = r.chunkParaMap;
    return r.chunks;
  }

  /** Returns the paragraph index (relative to TTS text) currently being read */
  getCurrentParagraphIdx(): number {
    return getParagraphIdx(this.chunkParaMap, this.currentChunkIndex);
  }

  private speakCurrentChunk(): void {
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) {
      this.isPlaying = false; this.notifyState(); return;
    }
    const timeSinceStop = Date.now() - this.lastStopTime;
    if (timeSinceStop < TTSManager.ENGINE_RECOVERY_MS) {
      const delay = TTSManager.ENGINE_RECOVERY_MS - timeSinceStop;
      this.recoveryTimerId = setTimeout(() => { this.recoveryTimerId = -1; this.doSpeak(); }, delay) as number;
    } else {
      this.doSpeak();
    }
  }

  private doSpeak(): void {
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) {
      hilog.info(DOMAIN, TAG, '[doSpeak] no content → isPlaying=false');
      this.isPlaying = false; this.notifyState(); return;
    }
    this.requestId = Date.now().toString() + '-' + this.currentChunkIndex;
    hilog.info(DOMAIN, TAG, '[doSpeak] reqId=%s chunkIndex=%d/%d chunkLen=%d', this.requestId, this.currentChunkIndex, this.chunks.length, this.chunks[this.currentChunkIndex].length);
    const params = buildSpeakParams(this.speed, 0.8, 1.0, this.requestId); // queueMode:0 = FLUSH
    try {
      this.engine.speak(this.chunks[this.currentChunkIndex], params);
      // 不在此预提交 — 在 onStart 回调中预提交（确保当前段已开始播放）
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'engine.speak failed: %s', String(e));
      this.isPlaying = false; this.notifyState();
    }
  }

  private onChunkComplete(): void {
    hilog.info(DOMAIN, TAG, '[onChunkComplete] chunkIndex=%d/%d → advance', this.currentChunkIndex, this.chunks.length);
    this.lastCompletedReqId = this.requestId;
    this.currentChunkIndex++;
    if (this.isPlaying && this.currentChunkIndex < this.chunks.length) {
      this.speakCurrentChunk();
    } else if (this.currentChunkIndex >= this.chunks.length) {
      this.isPlaying = false;
      this.notifyState();
      if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
    }
  }

  /** 预热：用 queueMode:1 提交下一段到系统内部缓冲（实验性，当前 TTS 引擎不可靠，未启用） */
  private preloadNextChunk(): void {
    const next = this.currentChunkIndex + 1;
    if (!this.engine || next >= this.chunks.length) return;
    const preReqId = Date.now().toString() + '-' + next + '-pre';
    const params = buildSpeakParams(this.speed, 0.8, 1.0, preReqId, 1);
    try {
      this.engine.speak(this.chunks[next], params);
      hilog.info(DOMAIN, TAG, 'preloadNextChunk: chunk %d queued (queueMode:1)', next);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'preloadNextChunk failed: %s', String(e));
    }
  }

  /** v2: 暂停 = engine.stop()，不再需要 AudioRenderer */
  pause(): void {
    if (this.engine) {
      this.isPlaying = false;
      this.lastCompletedReqId = this.requestId;
      this.lastStopTime = Date.now();
      this.engine.stop();
      this.notifyState();
    }
  }

  /** v2: 恢复 = 重新 speak 当前 chunk */
  resume(): void {
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) return;
    this.isPlaying = true;
    this.speakCurrentChunk();
  }

  /** Skip to next chunk */
  next(): void {
    if (this.currentChunkIndex < this.chunks.length - 1) {
      this.stopAndSpeak(() => { this.currentChunkIndex++; }, this.isPlaying);
    }
  }

  /** Go back to previous chunk */
  previous(): void {
    if (this.currentChunkIndex > 0) {
      this.stopAndSpeak(() => { this.currentChunkIndex--; }, this.isPlaying);
    }
  }

  setSpeed(speed: number): void {
    const s = isNaN(speed) ? 1.0 : speed;
    this.speed = Math.max(0.5, Math.min(2.0, s));
    Storage.getInstance().put(SPEED_KEY, String(this.speed));
    if (this.isPlaying && this.chunks.length > 0 && this.currentChunkIndex < this.chunks.length) {
      this.stopAndSpeak(() => {}, true);
    } else { this.notifyState(); }
  }

  private stopAndSpeak(afterStop: () => void, shouldSpeak: boolean): void {
    const timeSinceStop = Date.now() - this.lastStopTime;
    hilog.info(DOMAIN, TAG, '[stopAndSpeak] engine.stop → recoveryDelay=%dms shouldSpeak=%s', timeSinceStop < TTSManager.ENGINE_RECOVERY_MS ? TTSManager.ENGINE_RECOVERY_MS - timeSinceStop : 0, String(shouldSpeak));
    // 先使旧 reqId 失效，防止 onStop 回调时 reqId===this.requestId 触发重播
    this.lastCompletedReqId = this.requestId;
    this.lastStopTime = Date.now();
    if (this.engine) this.engine.stop();
    afterStop();
    if (shouldSpeak) { this.speakCurrentChunk(); } else { this.notifyState(); }
  }

  getSpeed(): number { return this.speed; }
  getCurrentChunk(): number { return this.currentChunkIndex; }
  isEngineReady(): boolean { return this.engine !== null; }
  hasContent(): boolean { return this.chunks.length > 0; }
  isCurrentlyPlaying(): boolean { return this.isPlaying; }

  /** 查询系统可用的 TTS 声音列表 */
  async listVoices(): Promise<textToSpeech.VoiceInfo[]> {
    if (!this.engine) return [];
    try {
      const query: textToSpeech.VoiceQuery = { requestId: 'voice-query-' + Date.now(), online: 1 };
      return await this.engine.listVoices(query);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'listVoices failed: %s', String(e));
      return [];
    }
  }

  /** 切换 TTS 声音 — 需要重新创建引擎 */
  async setPerson(personId: number, description: string): Promise<void> {
    this.person = personId;
    Storage.getInstance().put('tts_person', String(personId));
    Storage.getInstance().put('tts_person_desc', description);
    hilog.info(DOMAIN, TAG, 'setPerson: person=%d desc=%s — will recreate engine on next speak', personId, description);
    // 停止当前播放
    if (this.isPlaying) { this.pause(); }
    // 重新创建引擎
    if (this.engine) {
      try { this.engine.shutdown(); } catch (e) { hilog.warn(DOMAIN, TAG, 'setPerson: engine.shutdown failed: %s', (e as Error).message); }
      this.engine = null;
    }
    await this.init();
  }

  getPerson(): number { return this.person; }

  clear(): void {
    this.chunks = []; this.chunkParaMap = []; this.currentChunkIndex = 0; this.isPlaying = false;
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
  }

  shutdown(): void {
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
    if (this.engine) {
      try { this.engine.shutdown(); } catch (e) { hilog.error(DOMAIN, TAG, 'engine shutdown failed: %s', String(e)); }
      this.engine = null;
    }
    this.isPlaying = false; this.chunks = [];
  }
}
