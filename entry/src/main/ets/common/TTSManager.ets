import { textToSpeech } from '@kit.CoreSpeechKit';
import { audio } from '@kit.AudioKit';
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
  private audioRenderer: audio.AudioRenderer | null = null;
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
  private synthesisDone: boolean = false;
  private pcmBytesWritten: number = 0;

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
          this.notifyState();
        },
        onComplete: (reqId: string, response: textToSpeech.CompleteResponse) => {
          // playType:0 → onComplete fires once when synthesis is done (all PCM delivered via onData)
          // Calculate PCM playback duration and set timer to advance when audio finishes
          hilog.info(DOMAIN, TAG, 'TTS onComplete (synthesis done): %s, PCM bytes: %d', reqId, this.pcmBytesWritten);
          if (reqId !== this.requestId) return;
          if (reqId === this.lastCompletedReqId) return;
          this.synthesisDone = true;
          this.lastCompletedReqId = reqId;
          // Calculate playback duration: bytes / (sampleRate * channels * bytesPerSample) * 1000
          // 16000Hz, 1 channel, S16LE (2 bytes) = 32000 bytes/sec
          const durationMs = Math.ceil(this.pcmBytesWritten / 32) + 200; // +200ms safety margin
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
          // PCM audio data from TTS — write to AudioRenderer for STREAM_USAGE_AUDIOBOOK playback
          if (reqId !== this.requestId) return;
          if (this.audioRenderer) {
            try {
              this.audioRenderer.write(audioData);
              this.pcmBytesWritten += audioData.byteLength;
              hilog.info(DOMAIN, TAG, 'onData: %d bytes written (total: %d)', audioData.byteLength, this.pcmBytesWritten);
            } catch (e) {
              hilog.error(DOMAIN, TAG, 'AudioRenderer write failed: %s', String(e));
            }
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

      // Create AudioRenderer with STREAM_USAGE_AUDIOBOOK for AVSession notification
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
      this.audioRenderer = await audio.createAudioRenderer(audioRendererOptions);
      this.audioRenderer.on('stateChange', (state: audio.AudioState) => {
        hilog.info(DOMAIN, TAG, 'AudioRenderer state: %d', state);
        if (state === audio.AudioState.STATE_STOPPED || state === audio.AudioState.STATE_PAUSED) {
          // AudioRenderer finished playing current chunk's PCM data
          if (this.synthesisDone && this.isPlaying) {
            this.synthesisDone = false;
            setTimeout(() => { this.onChunkComplete(); }, 100);
          }
        }
      });
      await this.audioRenderer.start();
      hilog.info(DOMAIN, TAG, 'TTS engine + AudioRenderer(AUDIOBOOK) created');
      if (this.pendingText) { const t = this.pendingText; const c = this.pendingStartChunk; this.pendingText = ''; this.pendingStartChunk = 0; this.speak(t, c); }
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
      hilog.info(DOMAIN, TAG, 'Engine not ready, queueing text (%d chars)', text.length);
      this.pendingText = text;
      this.pendingStartChunk = startChunk;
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
      'playType': 0, // 0 = synthesize only, return PCM via onData (NOT play internally)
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

  /** Pause = stop TTS + stop AudioRenderer */
  pause(): void {
    if (this.engine) {
      this.isPlaying = false;
      this.lastCompletedReqId = this.requestId;
      this.lastStopTime = Date.now();
      this.engine.stop();
      if (this.audioRenderer) {
        try { this.audioRenderer.pause(); } catch (e) { hilog.error(DOMAIN, TAG, 'AudioRenderer pause failed: %s', String(e)); }
      }
      this.notifyState();
    }
  }

  /** Resume = re-speak current chunk + restart AudioRenderer */
  resume(): void {
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) return;
    this.isPlaying = true;
    if (this.audioRenderer) {
      try { this.audioRenderer.start(); } catch (e) { hilog.error(DOMAIN, TAG, 'AudioRenderer start failed: %s', String(e)); }
    }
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
  private pendingText: string = ''; private pendingStartChunk: number = 0;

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
    if (this.audioRenderer) {
      try { this.audioRenderer.stop(); this.audioRenderer.release(); } catch (e) { /* ignore */ }
      this.audioRenderer = null;
    }
    if (this.engine) {
      try { this.engine.shutdown(); } catch (e) { /* ignore */ }
      this.engine = null;
    }
    this.isPlaying = false;
    this.chunks = [];
  }
}
