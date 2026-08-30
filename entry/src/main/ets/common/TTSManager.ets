import { textToSpeech } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';
import { splitTextIntoChunks, getParagraphIdx, buildSpeakParams } from './TTSChunker';
import { TTSState, TTSStateCallback } from './TTSTypes';
import { FileLogger } from './FileLogger';
import { shouldSkipOnComplete, shouldReplayOnStop } from './TTSStateMachineFlow';

export { TTSState, TTSStateCallback } from './TTSTypes';

const TAG = 'TTSManager';
const DOMAIN = 0x9902;
const MAX_CHUNK_LENGTH = 8000;
const SPEED_KEY = 'tts_speed';
const SPEAK_GUARD_MS = 300;

/**
 * TTS播放状态机 v2.0.4
 *
 * v2.0.4: readChunk内容标识驱动——每个请求记录"它读的是第几段"（readChunk），
 *        所有回调统一对比 readChunk vs targetChunk：
 *        - readChunk == targetChunk → 当前请求 → 按类型正常处理
 *        - readChunk != targetChunk → 旧请求遗留回调 → 不推进，直接读targetChunk
 *        解决翻页后假onComplete劫持导致新页第1段不读的bug。
 *
 * v2.0.2: onBackground时stepBack后退一格，防止锁屏跳段。
 *
 * 状态:
 * - isListening: 用户是否想听（初始false）
 * - targetChunk: 当前该读哪段（初始0；-1为哨兵=待重读第0段）
 * - readChunk: 最近一次engine.speak实际读的段号（内容标识）
 *
 * 回调规则:
 * - onComplete: if isListening && readChunk==targetChunk → targetChunk++ → 读targetChunk
 *               if isListening && readChunk!=targetChunk → 旧请求假完成 → 不推进，读targetChunk
 * - onStop:     if isListening → 读targetChunk（不推进）
 * - onBackground: stepBack() → targetChunk--（或加载上一章最后一段；第1段→哨兵-1）
 *
 * 防重复speak: readTargetChunkSafe()用时间戳守卫，SPEAK_GUARD_MS内的重复读请求只执行一次
 * （假onComplete和真onStop都触发读targetChunk时只读一次）。
 */
export class TTSManager {
  private static instance: TTSManager | null = null;
  private engine: textToSpeech.TextToSpeechEngine | null = null;
  private chunks: string[] = [];
  private chunkParaMap: number[][] = [];
  private targetChunk: number = 0;
  private isListening: boolean = false;
  private speed: number = 1.0;
  private stateCallback: TTSStateCallback | null = null;
  private chapterCompleteCallback: (() => void) | null = null;
  private needPrevChapterCallback: (() => void) | null = null;
  private requestId: string = '';
  private recoveryTimerId: number = -1;
  private pendingText: string = '';
  private pendingStartChunk: number = 0;
  private nextChunks: string[] = [];
  private nextChunkParaMap: number[][] = [];
  // v2.0.4: 内容标识——本次请求实际读的段号 + 防重复speak时间戳守卫
  private readChunk: number = -1;
  private lastSpeakAt: number = 0;
  private lastSpeakChunk: number = -2;

  private constructor() {}

  static getInstance(): TTSManager {
    if (!TTSManager.instance) { TTSManager.instance = new TTSManager(); }
    return TTSManager.instance;
  }

  onStateChange(callback: TTSStateCallback): void { this.stateCallback = callback; }
  onChapterComplete(callback: () => void): void { this.chapterCompleteCallback = callback; }
  onNeedPrevChapter(callback: () => void): void { this.needPrevChapterCallback = callback; }

  notifyState(): void {
    if (this.stateCallback) {
      this.stateCallback({ isListening: this.isListening, currentChunk: Math.max(0, this.targetChunk), totalChunks: this.chunks.length, speed: this.speed });
    }
  }

  triggerChapterComplete(): void {
    if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
  }

  /**
   * stepBack: onBackground时后退targetChunk一格，防止锁屏跳段。
   * - targetChunk > 0 → targetChunk--（当前页内后退）
   * - targetChunk == 0 → 通知ReaderPage加载上一章最后一段
   * - 第1章第1段（callback未改变targetChunk，仍为0）→ 设哨兵-1：
   *   使假onComplete的readChunk(0) != targetChunk(-1) → 不推进 → 读回第0段
   */
  stepBack(): void {
    if (this.targetChunk > 0) {
      this.targetChunk--;
      FileLogger.getInstance().logCritical(TAG, `[stepBack] targetChunk ${this.targetChunk + 1} → ${this.targetChunk} (same page)`);
    } else {
      const before: number = this.targetChunk;
      FileLogger.getInstance().logCritical(TAG, `[stepBack] targetChunk=0 → need prev chapter last chunk`);
      if (this.needPrevChapterCallback) { this.needPrevChapterCallback(); }
      else { FileLogger.getInstance().logCritical(TAG, `[stepBack] no needPrevChapterCallback — staying at chunk 0`); }
      if (this.targetChunk === before) {
        // 第1章第1段：无上一章可退 → 哨兵-1，防止假onComplete的readChunk=0被误判为当前请求
        this.targetChunk = -1;
        FileLogger.getInstance().logCritical(TAG, `[stepBack] first chunk of first chapter → sentinel targetChunk=-1`);
      }
    }
    this.notifyState();
  }

  /**
   * stepBackToPrevChapter: ReaderPage加载上一章后调用，设targetChunk为最后一段。
   */
  stepBackToPrevChapter(chunkCount: number): void {
    if (chunkCount > 0) {
      this.targetChunk = chunkCount - 1;
      FileLogger.getInstance().logCritical(TAG, `[stepBackToPrevChapter] targetChunk=${this.targetChunk}/${chunkCount}`);
    } else {
      this.targetChunk = 0;
      FileLogger.getInstance().logCritical(TAG, `[stepBackToPrevChapter] chunkCount=0, staying at 0`);
    }
    this.notifyState();
  }

  async init(): Promise<void> {
    try { this.speed = parseFloat(Storage.getInstance().get(SPEED_KEY, '1.0')) || 1.0; } catch (e) { this.speed = 1.0; }
    if (this.engine) { return; }
    try {
      this.engine = await this.createSystemEngine();
      this.engine.setListener(this.createListener());
      FileLogger.getInstance().log(TAG, '[init] system engine created (v2.0.4 readChunk state machine)');
      if (this.pendingText) { const t = this.pendingText; const c = this.pendingStartChunk; this.pendingText = ''; this.pendingStartChunk = 0; this.speak(t, c); }
    } catch (e) { const err = e as BusinessError; hilog.error(DOMAIN, TAG, '[init] FAILED: %s', err.message); throw new Error(err.message); }
  }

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

  /**
   * speak: 用户想听 → isListening=true + 主动调engine.speak
   */
  speak(text: string, startChunk: number = 0): void {
    if (!this.engine) {
      this.pendingText = text; this.pendingStartChunk = startChunk; return;
    }
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks; this.chunkParaMap = r.chunkParaMap;
    this.targetChunk = (startChunk > 0 && startChunk < this.chunks.length) ? startChunk : 0;
    this.isListening = true;
    FileLogger.getInstance().log(TAG, `[speak] isListening=true targetChunk=${this.targetChunk} chunks=${this.chunks.length} len=${text.length}`);
    this.speakTargetChunk();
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
    this.targetChunk = 0; this.isListening = true;
    this.doSpeak();
    FileLogger.getInstance().log(TAG, `[speakPreloaded] isListening=true targetChunk=0 chunks=${this.chunks.length}`);
    return true;
  }

  splitText(text: string): string[] {
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks; this.chunkParaMap = r.chunkParaMap; return r.chunks;
  }

  getCurrentParagraphIdx(): number { return getParagraphIdx(this.chunkParaMap, Math.max(0, this.targetChunk)); }

  // ─── 状态机核心路径 ───

  /**
   * speakTargetChunk: 读targetChunk指向的段落
   * isListening状态机驱动：只在isListening=true时读
   */
  speakTargetChunk(): void {
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
    if (this.targetChunk < 0) { this.targetChunk = 0; } // 哨兵-1归位
    if (!this.engine || this.targetChunk >= this.chunks.length) {
      this.isListening = false; this.notifyState(); return;
    }
    this.doSpeak();
  }

  /**
   * readTargetChunkSafe: 防重复speak读targetChunk。
   * 假onComplete和真onStop都触发"读targetChunk"时，SPEAK_GUARD_MS内同一目标段只读一次。
   */
  private readTargetChunkSafe(): void {
    const now: number = Date.now();
    if (this.lastSpeakChunk === this.targetChunk && (now - this.lastSpeakAt) < SPEAK_GUARD_MS) {
      FileLogger.getInstance().logCritical(TAG, `[readTargetChunkSafe] DUPLICATE speak suppressed targetChunk=${this.targetChunk} sinceLast=${now - this.lastSpeakAt}ms`);
      return;
    }
    this.speakTargetChunk();
  }

  private doSpeak(): void {
    if (this.targetChunk < 0) { this.targetChunk = 0; } // 哨兵-1归位
    if (!this.engine || this.targetChunk >= this.chunks.length) {
      this.isListening = false; this.notifyState(); return;
    }
    this.requestId = Date.now().toString() + '-' + this.targetChunk;
    this.readChunk = this.targetChunk; // v2.0.4 内容标识：本请求读的就是这一段
    this.lastSpeakAt = Date.now();
    this.lastSpeakChunk = this.targetChunk;
    const params = buildSpeakParams(this.speed, 0.8, 1.0, this.requestId);
    try {
      this.engine.speak(this.chunks[this.targetChunk], params);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'engine.speak failed: %s', String(e));
      this.isListening = false; this.notifyState();
    }
    FileLogger.getInstance().log(TAG, `[doSpeak] targetChunk=${this.targetChunk}/${this.chunks.length} reqId=${this.requestId}`);
  }

  /**
   * onChunkComplete: 当前请求一段真读完了（调用方已确认readChunk==targetChunk）
   * 状态机: if isListening → targetChunk++ → 读targetChunk
   */
  onChunkComplete(): void {
    FileLogger.getInstance().log(TAG, `[onChunkComplete] targetChunk=${this.targetChunk}/${this.chunks.length} isListening=${this.isListening}`);
    this.targetChunk++;
    if (this.isListening && this.targetChunk < this.chunks.length) {
      this.speakTargetChunk(); return;
    }
    if (this.targetChunk >= this.chunks.length) {
      this.isListening = false; this.notifyState();
      if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
    }
  }

  private createListener(): textToSpeech.SpeakListener {
    return {
      onStart: (reqId: string, response: textToSpeech.StartResponse) => {
        FileLogger.getInstance().log(TAG, `onStart reqId=${reqId} sr=${response.sampleRate}`);
        this.notifyState();
      },
      onComplete: (reqId: string, response: textToSpeech.CompleteResponse) => {
        if (response.type === 0) { return; } // 合成完成，忽略
        FileLogger.getInstance().logCritical(TAG, `onComplete type=1 reqId=${reqId} readChunk=${this.readChunk} targetChunk=${this.targetChunk} isListening=${this.isListening}`);
        if (!this.isListening) {
          FileLogger.getInstance().logCritical(TAG, `onComplete → SKIPPED (notListening)`);
          return;
        }
        // v2.0.4 核心判断：内容标识对比（reqId检查降为辅助——翻页时旧请求reqId可能仍等于currentReqId）
        if (this.readChunk === this.targetChunk) {
          // 当前请求正常完成 → 推进读下一段
          const decision = shouldSkipOnComplete(this.isListening, reqId === this.requestId);
          if (decision.skip) {
            FileLogger.getInstance().logCritical(TAG, `onComplete → SKIPPED (${decision.reason})`);
            return;
          }
          this.onChunkComplete();
        } else {
          // 旧请求遗留的假完成 → 不推进，直接读targetChunk（翻页场景=新页第1段）
          FileLogger.getInstance().logCritical(TAG, `onComplete → STALE (readChunk=${this.readChunk} != targetChunk=${this.targetChunk}) → replay targetChunk (no advance)`);
          this.readTargetChunkSafe();
        }
      },
      onStop: (reqId: string, response: textToSpeech.StopResponse) => {
        FileLogger.getInstance().logCritical(TAG, `onStop reqId=${reqId} type=${response.type} readChunk=${this.readChunk} targetChunk=${this.targetChunk} isListening=${this.isListening} currentReqId=${this.requestId}`);
        // 旧request的stop回调（reqId不匹配且内容也不匹配）→ 忽略
        if (reqId !== this.requestId && this.readChunk !== this.targetChunk) {
          FileLogger.getInstance().logCritical(TAG, `onStop → SKIPPED (stale reqId, current=${this.requestId})`);
          return;
        }
        // 状态机: if isListening → 读targetChunk（不推进；无论readChunk是否==targetChunk都读当前目标段）
        const stopDecision = shouldReplayOnStop(this.isListening);
        if (stopDecision.shouldReplay) {
          FileLogger.getInstance().logCritical(TAG, `onStop → REPLAY targetChunk=${this.targetChunk} (readChunk=${this.readChunk})`);
          this.readTargetChunkSafe();
        } else {
          FileLogger.getInstance().logCritical(TAG, `onStop → SKIPPED (${stopDecision.reason})`);
        }
      },
      onData: (_reqId: string, _audioData: ArrayBuffer, _response: textToSpeech.SynthesisResponse) => {},
      onError: (reqId: string, errorCode: number, errorMessage: string) => {
        FileLogger.getInstance().logCritical(TAG, `onError code=${errorCode} msg=${errorMessage} reqId=${reqId}`);
        if (reqId !== this.requestId) return;
        if (!this.isListening) return;
        this.targetChunk++;
        if (this.targetChunk < this.chunks.length) {
          this.speakTargetChunk();
        } else {
          this.isListening = false; this.notifyState(); this.triggerChapterComplete();
        }
      },
    };
  }

  /**
   * pause: 用户不想听了 → isListening=false + engine.stop()
   * 不主动speak，等onStop回调来时isListening=false自然跳过
   */
  pause(): void {
    const stack = new Error().stack || '';
    const caller = stack.split('\n').slice(1, 4).map((s: string) => s.trim()).join(' | ');
    FileLogger.getInstance().logCritical(TAG, `pause CALLED FROM: ${caller} isListening=${this.isListening}`);
    this.isListening = false;
    if (this.engine) { this.engine.stop(); }
    this.notifyState();
    FileLogger.getInstance().log(TAG, `[pause] isListening=false`);
  }

  /**
   * stopOnly: 只engine.stop()，不设isListening=false，不clear
   * 用于翻页：用户还想听，等onStop回调来→isListening=true→读targetChunk（新页第1段）
   */
  stopOnly(): void {
    FileLogger.getInstance().log(TAG, `[stopOnly] isListening=${this.isListening} targetChunk=${this.targetChunk}`);
    if (this.engine) { this.engine.stop(); }
  }

  /**
   * flipToPage: 翻页时调用——更新新页内容+targetChunk=0+isListening=true
   * 不主动调speak/speakChapter。
   *
   * v2.0.4: 无论假onComplete先到还是真onStop先到，回调里的readChunk(旧段) != targetChunk(0)
   * 都会走"不推进直接读targetChunk"分支 → 新页第1段必然被读。防重复守卫保证只读一次。
   */
  flipToPage(text: string): void {
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks;
    this.chunkParaMap = r.chunkParaMap;
    this.nextChunks = [];
    this.nextChunkParaMap = [];
    this.targetChunk = 0;
    this.isListening = true;
    this.notifyState();
    if (this.requestId !== '' && this.engine) {
      FileLogger.getInstance().log(TAG, `[flipToPage] chunks=${this.chunks.length} → engine.stop() → wait callbacks → readChunk!=0 → replay targetChunk=0`);
      this.engine.stop();
    } else {
      FileLogger.getInstance().log(TAG, `[flipToPage] chunks=${this.chunks.length} requestId=empty → direct speakTargetChunk`);
      this.speakTargetChunk();
    }
  }

  /**
   * resume: 从targetChunk继续读（用于AVSession/音频中断恢复）
   */
  resume(): void {
    if (this.targetChunk < 0) { this.targetChunk = 0; }
    if (!this.engine || this.targetChunk >= this.chunks.length) return;
    this.isListening = true;
    this.speakTargetChunk();
    FileLogger.getInstance().log(TAG, `[resume] isListening=true targetChunk=${this.targetChunk}`);
  }

  next(): void {
    if (this.targetChunk < this.chunks.length - 1) {
      this.targetChunk++;
      if (this.isListening) { this.stopAndSpeak(); }
    }
  }

  previous(): void {
    if (this.targetChunk > 0) {
      this.targetChunk--;
      if (this.isListening) { this.stopAndSpeak(); }
    }
  }

  setSpeed(speed: number): void {
    this.speed = Math.max(0.5, Math.min(2.0, isNaN(speed) ? 1.0 : speed));
    Storage.getInstance().put(SPEED_KEY, String(this.speed));
    if (this.isListening && this.chunks.length > 0 && this.targetChunk >= 0 && this.targetChunk < this.chunks.length) {
      this.stopAndSpeak();
    } else { this.notifyState(); }
  }

  private stopAndSpeak(): void {
    if (this.engine) { this.engine.stop(); }
    this.speakTargetChunk();
  }

  getSpeed(): number { return this.speed; }
  getCurrentChunk(): number { return Math.max(0, this.targetChunk); }
  isEngineReady(): boolean { return this.engine !== null; }
  hasContent(): boolean { return this.chunks.length > 0; }
  isCurrentlyListening(): boolean { return this.isListening; }
  getRecoveryTimerId(): number { return this.recoveryTimerId; }
  getLastCompleteTime(): number { return 0; }

  clear(): void {
    if (this.chunks.length === 0 && this.targetChunk === 0 && !this.isListening && this.requestId === '') return;
    FileLogger.getInstance().log(TAG, `[clear] chunks=${this.chunks.length} targetChunk=${this.targetChunk} isListening=${this.isListening}`);
    this.chunks = []; this.chunkParaMap = []; this.nextChunks = []; this.nextChunkParaMap = [];
    this.targetChunk = 0; this.isListening = false;
    this.requestId = '';
    this.readChunk = -1;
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
    this.isListening = false; this.chunks = [];
    this.readChunk = -1;
  }
}
