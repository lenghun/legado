import { textToSpeech } from '@kit.CoreSpeechKit';
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';
import { splitTextIntoChunks, getParagraphIdx, buildSpeakParams, estimatePcmDurationMs } from './TTSChunker';
import { createAudiobookRenderer } from './TTSAudioHelper';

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
 * TTSManager — singleton wrapping HarmonyOS Core Speech Kit.
 * Handles text chunking, sequential playback, and state management.
 * Chunking/params/duration logic extracted to TTSChunker.ets (pure, tested).
 * AudioRenderer setup extracted to TTSAudioHelper.ets.
 */
export class TTSManager {
  private static instance: TTSManager | null = null;
  private engine: textToSpeech.TextToSpeechEngine | null = null;
  private audioRenderer: audio.AudioRenderer | null = null;
  private chunks: string[] = [];
  private chunkParaMap: number[][] = [];
  private currentChunkIndex: number = 0;
  private speed: number = 1.0;
  private pitch: number = 1.0;
  private volume: number = 0.8;
  private isPlaying: boolean = false;
  private stateCallback: TTSStateCallback | null = null;
  private chapterCompleteCallback: (() => void) | null = null;
  private requestId: string = '';
  private lastCompletedReqId: string = '';
  private synthesisDone: boolean = false;
  private pcmBytesWritten: number = 0;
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
    } catch (e) { this.speed = 1.0; }

    const initParams: textToSpeech.CreateEngineParams = {
      language: 'zh-CN', person: 0, online: 1,
      extraParams: { 'style': 'interaction-broadcast', 'locate': 'CN', 'name': 'EngineName' } as Record<string, Object>,
    };
    try {
      this.engine = await textToSpeech.createEngine(initParams);
      this.engine.setListener({
        onStart: (reqId: string, response: textToSpeech.StartResponse) => {
          hilog.info(DOMAIN, TAG, 'TTS onStart: %s', reqId);
          this.lastStartTime = Date.now();
          this.notifyState();
        },
        onComplete: (reqId: string, response: textToSpeech.CompleteResponse) => {
          // playType:0 → onComplete fires once when synthesis done (all PCM delivered via onData)
          hilog.info(DOMAIN, TAG, 'TTS onComplete (synthesis done): %s, PCM bytes: %d', reqId, this.pcmBytesWritten);
          if (reqId !== this.requestId) return;
          if (reqId === this.lastCompletedReqId) return;
          this.synthesisDone = true;
          this.lastCompletedReqId = reqId;
          const durationMs = estimatePcmDurationMs(this.pcmBytesWritten);
          hilog.info(DOMAIN, TAG, 'Estimated playback duration: %dms, setting timer', durationMs);
          setTimeout(() => {
            if (this.synthesisDone && reqId === this.requestId && this.isPlaying) {
              hilog.info(DOMAIN, TAG, 'Playback timer fired, advancing chunk');
              this.synthesisDone = false;
              this.pcmBytesWritten = 0;
              this.onChunkComplete();
            }
          }, durationMs);
        },
        onStop: (reqId: string, response: textToSpeech.StopResponse) => {
          hilog.info(DOMAIN, TAG, 'TTS onStop: %s', reqId);
        },
        onData: (reqId: string, audioData: ArrayBuffer, response: textToSpeech.SynthesisResponse) => {
          if (reqId !== this.requestId) return;
          if (this.audioRenderer) {
            try {
              this.audioRenderer.write(audioData);
              this.pcmBytesWritten += audioData.byteLength;
              hilog.info(DOMAIN, TAG, 'onData: %d bytes written (total: %d)', audioData.byteLength, this.pcmBytesWritten);
            } catch (e) { hilog.error(DOMAIN, TAG, 'AudioRenderer write failed: %s', String(e)); }
          }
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
      this.audioRenderer = await createAudiobookRenderer((state: audio.AudioState) => this.handleAudioStateChange(state));
      hilog.info(DOMAIN, TAG, 'TTS engine + AudioRenderer(AUDIOBOOK) created');
      if (this.pendingText) { const t = this.pendingText; const c = this.pendingStartChunk; this.pendingText = ''; this.pendingStartChunk = 0; this.speak(t, c); }
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'TTS init failed: code=%d msg=%s', err.code, err.message);
      throw new Error(err.message);
    }
  }

  private handleAudioStateChange(state: audio.AudioState): void {
    hilog.info(DOMAIN, TAG, 'AudioRenderer state: %d', state);
    if (state === audio.AudioState.STATE_STOPPED || state === audio.AudioState.STATE_PAUSED) {
      if (this.synthesisDone && this.isPlaying) {
        this.synthesisDone = false;
        setTimeout(() => { this.onChunkComplete(); }, 100);
      }
    }
  }

  /** Start speaking text. Long text is split into chunks. startChunk: resume from index. */
  speak(text: string, startChunk: number = 0): void {
    if (!this.engine) {
      hilog.info(DOMAIN, TAG, 'Engine not ready, queueing text (%d chars)', text.length);
      this.pendingText = text;
      this.pendingStartChunk = startChunk;
      return;
    }
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks;
    this.chunkParaMap = r.chunkParaMap;
    this.currentChunkIndex = (startChunk > 0 && startChunk < this.chunks.length) ? startChunk : 0;
    this.isPlaying = true;
    this.speakCurrentChunk();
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
    // Engine needs recovery time after stop() — if recently stopped, delay speak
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
      this.isPlaying = false; this.notifyState(); return;
    }
    // notifyState moved to onStart callback — highlight updates when audio actually plays
    this.requestId = Date.now().toString() + '-' + this.currentChunkIndex;
    const params = buildSpeakParams(this.speed, this.volume, this.pitch, this.requestId);
    try {
      this.engine.speak(this.chunks[this.currentChunkIndex], params);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'engine.speak failed: %s', String(e));
      this.isPlaying = false; this.notifyState();
    }
  }

  private onChunkComplete(): void {
    this.lastCompletedReqId = this.requestId;
    this.currentChunkIndex++;
    if (this.isPlaying && this.currentChunkIndex < this.chunks.length) {
      // No lastStopTime here — engine finished naturally, no recovery needed
      this.speakCurrentChunk();
    } else if (this.currentChunkIndex >= this.chunks.length) {
      this.isPlaying = false;
      this.lastStopTime = Date.now();
      this.notifyState();
      if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
    }
    // If paused mid-chunk, just stop — don't advance or trigger callback
  }

  /** Pause = stop TTS + stop AudioRenderer (flush PCM buffer so sound stops immediately) */
  pause(): void {
    if (this.engine) {
      this.isPlaying = false;
      this.lastCompletedReqId = this.requestId;
      this.lastStopTime = Date.now();
      this.engine.stop();
      // ponytail: stop() not pause() — flushes buffered PCM so no residual playback after pause.
      // resume() calls start() which re-initializes rendering; tested fine on AudioRenderer state machine.
      if (this.audioRenderer) { try { this.audioRenderer.stop(); } catch (e) { hilog.error(DOMAIN, TAG, 'AudioRenderer stop failed: %s', String(e)); } }
      this.notifyState();
    }
  }

  /** Resume = re-speak current chunk + restart AudioRenderer */
  resume(): void {
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) return;
    this.isPlaying = true;
    if (this.audioRenderer) { try { this.audioRenderer.start(); } catch (e) { hilog.error(DOMAIN, TAG, 'AudioRenderer start failed: %s', String(e)); } }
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

  /** Centralized stop→speak pattern. Engine recovery delay handled by speakCurrentChunk(). */
  private stopAndSpeak(afterStop: () => void, shouldSpeak: boolean): void {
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

  clear(): void {
    this.chunks = []; this.chunkParaMap = []; this.currentChunkIndex = 0; this.isPlaying = false;
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
  }

  shutdown(): void {
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
    if (this.audioRenderer) {
      try { this.audioRenderer.stop(); this.audioRenderer.release(); } catch (e) { hilog.error(DOMAIN, TAG, 'AudioRenderer release failed: %s', String(e)); }
      this.audioRenderer = null;
    }
    if (this.engine) {
      try { this.engine.shutdown(); } catch (e) { hilog.error(DOMAIN, TAG, 'engine shutdown failed: %s', String(e)); }
      this.engine = null;
    }
    this.isPlaying = false; this.chunks = [];
  }
}
