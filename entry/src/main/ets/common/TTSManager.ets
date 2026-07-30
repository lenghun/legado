import { textToSpeech } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';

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
 */
export class TTSManager {
  private static instance: TTSManager | null = null;
  private engine: textToSpeech.TextToSpeechEngine | null = null;
  private chunks: string[] = [];
  private currentChunkIndex: number = 0;
  private speed: number = 1.0;
  private pitch: number = 1.0;
  private volume: number = 0.8;
  private isPlaying: boolean = false;
  private stateCallback: TTSStateCallback | null = null;
  private chapterCompleteCallback: (() => void) | null = null;
  private requestId: string = '';
  private lastCompletedReqId: string = '';

  private constructor() {}

  static getInstance(): TTSManager {
    if (!TTSManager.instance) {
      TTSManager.instance = new TTSManager();
    }
    return TTSManager.instance;
  }

  onStateChange(callback: TTSStateCallback): void {
    this.stateCallback = callback;
  }

  onChapterComplete(callback: () => void): void {
    this.chapterCompleteCallback = callback;
  }

  private notifyState(): void {
    if (this.stateCallback) {
      this.stateCallback({
        isPlaying: this.isPlaying,
        currentChunk: this.currentChunkIndex,
        totalChunks: this.chunks.length,
        speed: this.speed,
      });
    }
  }

  async init(): Promise<void> {
    if (this.engine) return;
    // Restore saved speed
    try {
      const saved = Storage.getInstance().get(SPEED_KEY, '1.0');
      this.speed = parseFloat(saved) || 1.0;
    } catch (e) {
      this.speed = 1.0;
    }

    const extraParam: Record<string, Object> = {
      'style': 'interaction-broadcast',
      'locate': 'CN',
      'name': 'EngineName',
    };

    const initParams: textToSpeech.CreateEngineParams = {
      language: 'zh-CN',
      person: 0,
      online: 1, // 1 = online mode
      extraParams: extraParam,
    };

    try {
      this.engine = await textToSpeech.createEngine(initParams);
      this.engine.setListener({
        onStart: (reqId: string, response: textToSpeech.StartResponse) => {
          hilog.info(DOMAIN, TAG, 'TTS onStart: %s', reqId);
          this.lastStartTime = Date.now();
          this.synthesisDone = false; // reset for new chunk
          this.notifyState();
        },
        onComplete: (reqId: string, response: textToSpeech.CompleteResponse) => {
          hilog.info(DOMAIN, TAG, 'TTS onComplete: %s', reqId);
          if (reqId !== this.requestId) return;
          if (reqId === this.lastCompletedReqId) return;
          if (!this.synthesisDone) {
            // First onComplete: synthesis done, NOT playback done. Wait for second.
            this.synthesisDone = true;
            hilog.info(DOMAIN, TAG, 'onComplete: synthesis done, waiting for playback');
            // Fallback: if second onComplete doesn't fire, advance after generous estimate
            const textLen = this.chunks[this.currentChunkIndex].replace('[p300]', '').replace(/\u3000/g, '').length;
            const fallbackMs = (textLen / 3.0) * 1000 / this.speed + 3000; // generous upper bound
            setTimeout(() => {
              if (this.synthesisDone && reqId === this.requestId && reqId !== this.lastCompletedReqId) {
                hilog.info(DOMAIN, TAG, 'onComplete: fallback timeout, advancing');
                this.synthesisDone = false;
                this.lastCompletedReqId = reqId;
                this.onChunkComplete();
              }
            }, fallbackMs);
            return;
          }
          // Second onComplete: playback actually finished!
          hilog.info(DOMAIN, TAG, 'onComplete: playback done, advancing');
          this.synthesisDone = false;
          this.lastCompletedReqId = reqId;
          // ponytail: 150ms safety delay — onComplete may fire slightly before audio ends
          setTimeout(() => { this.onChunkComplete(); }, 150);
        },
        onStop: (reqId: string, response: textToSpeech.StopResponse) => {
          hilog.info(DOMAIN, TAG, 'TTS onStop: %s', reqId);
          // Informational only — state is managed by pause()/setSpeed()/next()/previous()
          // Removing isPlaying=false here because engine sometimes fires onStop
          // with the NEW requestId right after onStart during speed changes.
        },
        onData: (reqId: string, audio: ArrayBuffer, response: textToSpeech.SynthesisResponse) => {
          // PCM audio data — not used (engine plays internally)
        },
        onError: (reqId: string, errorCode: number, errorMessage: string) => {
          hilog.error(DOMAIN, TAG, 'TTS error: code=%d msg=%s', errorCode, errorMessage);
          if (reqId === this.requestId) {
            const wasPlaying = this.isPlaying;
            this.isPlaying = false;
            this.notifyState();
            // Only advance if was playing — if user paused, let them retry on resume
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
      hilog.info(DOMAIN, TAG, 'TTS engine created');
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'TTS init failed: code=%d msg=%s', err.code, err.message);
      throw new Error(err.message);
    }
  }

  /**
   * Start speaking text. Long text is split into chunks.
   * startChunk: resume from a specific chunk index (for position restore).
   */
  speak(text: string, startChunk: number = 0): void {
    if (!this.engine) {
      hilog.error(DOMAIN, TAG, 'Engine not initialized');
      return;
    }

    this.chunks = this.splitText(text);
    this.currentChunkIndex = (startChunk > 0 && startChunk < this.chunks.length) ? startChunk : 0;
    this.isPlaying = true;
    this.speakCurrentChunk();
  }

  private chunkParaMap: number[][] = []; // chunkIdx -> [startParaIdx, endParaIdx]

  /**
   * Split text into chunks — ONE paragraph per chunk.
   * Each paragraph gets its own chunk so onStart/onComplete fires per paragraph,
   * enabling accurate highlight sync. Paragraphs >8000 chars are hard-split.
   */
  splitText(text: string): string[] {
    const paragraphs = text.split(/\n+/).filter(p => p.trim().length > 0);
    const chunks: string[] = [];
    this.chunkParaMap = [];

    for (let i = 0; i < paragraphs.length; i++) {
      const segment = paragraphs[i].trim() + '[p300]';
      if (segment.length > MAX_CHUNK_LENGTH) {
        for (const sc of this.hardSplit(segment)) {
          chunks.push(sc);
          this.chunkParaMap.push([i, i]);
        }
      } else {
        chunks.push(segment);
        this.chunkParaMap.push([i, i]);
      }
    }
    this.chunks = chunks;
    return chunks;
  }

  /** Returns the paragraph index (relative to TTS text) currently being read */
  getCurrentParagraphIdx(): number {
    if (this.currentChunkIndex < 0 || this.currentChunkIndex >= this.chunkParaMap.length) return -1;
    return this.chunkParaMap[this.currentChunkIndex][0];
  }

  // ponytail: char-boundary split — simplest guarantee no chunk exceeds limit
  private hardSplit(text: string): string[] {
    const chunks: string[] = [];
    let pos = 0;
    while (pos < text.length) {
      chunks.push(text.substring(pos, Math.min(pos + MAX_CHUNK_LENGTH, text.length)));
      pos += MAX_CHUNK_LENGTH;
    }
    return chunks.length > 0 ? chunks : [text];
  }

  private lastStopTime: number = 0;
  private lastStartTime: number = 0;
  private static readonly ENGINE_RECOVERY_MS: number = 200;
  private synthesisDone: boolean = false; // first onComplete = synthesis, second = playback

  private speakCurrentChunk(): void {
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) {
      this.isPlaying = false;
      this.notifyState();
      return;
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
      this.isPlaying = false;
      this.notifyState();
      return;
    }

    const chunk = this.chunks[this.currentChunkIndex];
    this.requestId = Date.now().toString() + '-' + this.currentChunkIndex;

    const extraParam: Record<string, Object> = {
      'queueMode': 0, // FLUSH mode — replace current, we control timing
      'speed': this.speed,
      'volume': this.volume,
      'pitch': this.pitch,
      'languageContext': 'zh-CN',
      'audioType': 'pcm',
      'soundChannel': 3,
      'playType': 1,
    };

    const params: textToSpeech.SpeakParams = {
      requestId: this.requestId,
      extraParams: extraParam,
    };

    // notifyState moved to onStart callback — highlight updates when audio actually plays
    try {
      this.engine.speak(chunk, params);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'engine.speak failed: %s', String(e));
      this.isPlaying = false;
      this.notifyState();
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
      if (this.chapterCompleteCallback) {
        this.chapterCompleteCallback();
      }
    }
    // If paused mid-chunk, just stop — don't advance or trigger callback
  }

  /** Pause = stop and remember position. queueMode:1 needs stop to clear queue. */
  pause(): void {
    if (this.engine) {
      this.isPlaying = false;
      this.lastCompletedReqId = this.requestId;
      this.lastStopTime = Date.now();
      this.engine.stop(); // flush queued chunks
      this.notifyState();
    }
  }

  /** Resume = re-speak current chunk */
  resume(): void {
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) return;
    this.isPlaying = true;
    this.speakCurrentChunk();
  }

  /** Skip to next chunk */
  next(): void {
    if (this.currentChunkIndex < this.chunks.length - 1) {
      const wasPlaying = this.isPlaying;
      this.stopAndSpeak(() => { this.currentChunkIndex++; }, wasPlaying);
    }
  }

  /** Go back to previous chunk */
  previous(): void {
    if (this.currentChunkIndex > 0) {
      const wasPlaying = this.isPlaying;
      this.stopAndSpeak(() => { this.currentChunkIndex--; }, wasPlaying);
    }
  }

  setSpeed(speed: number): void {
    this.speed = Math.max(0.5, Math.min(2.0, speed));
    Storage.getInstance().put(SPEED_KEY, String(this.speed));
    if (this.isPlaying && this.chunks.length > 0 && this.currentChunkIndex < this.chunks.length) {
      this.stopAndSpeak(() => {}, true);
    } else {
      this.notifyState();
    }
  }

  /**
   * Centralized stop→speak pattern.
   * Engine recovery delay is handled by speakCurrentChunk() — callers don't need to delay.
   */
  private stopAndSpeak(afterStop: () => void, shouldSpeak: boolean): void {
    this.lastCompletedReqId = this.requestId;
    this.lastStopTime = Date.now();
    if (this.engine) this.engine.stop();
    afterStop();
    if (shouldSpeak) {
      this.speakCurrentChunk(); // speakCurrentChunk handles the delay
    } else {
      this.notifyState();
    }
  }

  getSpeed(): number {
    return this.speed;
  }

  getCurrentChunk(): number {
    return this.currentChunkIndex;
  }

  isEngineReady(): boolean {
    return this.engine !== null;
  }

  hasContent(): boolean {
    return this.chunks.length > 0;
  }

  isCurrentlyPlaying(): boolean {
    return this.isPlaying;
  }

  private recoveryTimerId: number = -1;

  clear(): void {
    this.chunks = [];
    this.chunkParaMap = [];
    this.currentChunkIndex = 0;
    this.isPlaying = false;
    if (this.recoveryTimerId !== -1) {
      clearTimeout(this.recoveryTimerId);
      this.recoveryTimerId = -1;
    }
  }

  shutdown(): void {
    if (this.recoveryTimerId !== -1) {
      clearTimeout(this.recoveryTimerId);
      this.recoveryTimerId = -1;
    }
    if (this.engine) {
      try { this.engine.shutdown(); } catch (e) { /* ignore */ }
      this.engine = null;
    }
    this.isPlaying = false;
    this.chunks = [];
  }
}
