import { textToSpeech } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';
import { splitTextIntoChunks, getParagraphIdx, buildSpeakParams } from './TTSChunker';
import { TTSState, TTSStateCallback } from './TTSTypes';
import { FileLogger } from './FileLogger';
import { TtsState, dispatchCallback, shouldEnterStopping } from './TTSStateMachineFlow';

export { TTSState, TTSStateCallback } from './TTSTypes';
export { TtsState as TtsMachineState } from './TTSStateMachineFlow';

const TAG = 'TTSManager';
const DOMAIN = 0x9902;
const MAX_CHUNK_LENGTH = 8000;
const SPEED_KEY = 'tts_speed';
const STOP_SETTLE_MS = 300;

/**
 * TTS播放状态机 v2.0.5 — 三状态机（IDLE/SPEAKING/STOPPING）+ 停稳协议。
 *
 * 所有历史bug根因：新speak落在旧stop的余波窗口（日志实测11~50ms），
 * 余波里的假onComplete/假onStop打到新请求上 → 读两遍/读错段/跨章跳章。
 *
 * v2.0.5 方案：状态机吸收余波——
 * ```
 * IDLE      没在读。任何回调→忽略（天然免疫余波和引擎抽风）
 * SPEAKING  正在读。onComplete→推进读下一段；onStop→系统中断，重读targetChunk
 * STOPPING  刚发engine.stop()，余波窗口（STOP_SETTLE_MS超时守卫）。
 *           任何回调→忽略；onStop到达或超时→停稳→执行pendingAction→按需转SPEAKING
 * ```
 *
 * 停稳协议：所有"停+读"场景（翻页/跨章/锁屏恢复/暂停后恢复）统一走：
 *   1. state=STOPPING + 记pendingAction + engine.stop() + 起stopSettleTimer
 *   2. 余波回调全部忽略
 *   3. 停稳（onStop到或300ms超时）→ 执行pendingAction → pendingAction里有speak则转SPEAKING
 *
 * 状态:
 * - machineState: 状态机状态（IDLE/SPEAKING/STOPPING）
 * - isListening: 用户是否想听
 * - targetChunk: 当前该读哪段（-1为哨兵=待重读第0段）
 * - pendingAction: 停稳后要执行的动作（null=纯停）
 *
 * v2.0.4的readChunk内容标识对比和SPEAK_GUARD_MS时间戳守卫已被状态机取代，删除。
 * reqId检查保留为日志辅助（不再做跳过决策——状态机说了算）。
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
    private machineState: TtsState = TtsState.IDLE;
  private pendingAction: (() => void) | null = null;
  private pendingActionName: string = '';
  private stopSettleTimerId: number = -1;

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

  /** 获取当前状态机状态（测试/日志用） */
  getMachineState(): TtsState { return this.machineState; }

  /**
   * stepBack: onBackground时后退targetChunk一格，防止锁屏跳段。
   * - targetChunk > 0 → targetChunk--（当前页内后退）
   * - targetChunk == 0 → 通知ReaderPage加载上一章最后一段
   * - 第1章第1段（callback未改变targetChunk，仍为0）→ 设哨兵-1：IDLE态自然忽略回调，转SPEAKING时归位读第0段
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
        // 第1章第1段：无上一章可退 → 哨兵-1，转SPEAKING时归位读第0段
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
      FileLogger.getInstance().log(TAG, '[init] system engine created (v2.0.5 3-state machine + settle protocol)');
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
   * requestStopThen: 所有"停+（可选）读"场景的统一入口。
   * 1. SPEAKING/STOPPING（引擎在）→ state=STOPPING + pendingAction=action + engine.stop() + 起settleTimer
   *    （STOPPING重入=快速连翻：替换pendingAction+重启窗口，最后一次请求生效）
   * 2. IDLE（或引擎不在）→ 无余波，直接执行action
   * 余波回调全部被STOPPING态吸收；停稳（onStop到或300ms超时）后执行pendingAction。
   *
   * @param action 停稳后要执行的动作；null=纯停（pause/stopOnly）
   * @param name   动作名（日志用）
   */
  private requestStopThen(action: (() => void) | null, name: string): void {
    const decision = shouldEnterStopping(this.machineState, this.engine !== null);
    if (!decision.needStopPhase) {
      FileLogger.getInstance().logCritical(TAG,
        `[requestStopThen] ${decision.reason} → run action '${name}' immediately (state=${this.machineState})`);
      if (action) { action(); }
      return;
    }
    // 进入/重启STOPPING余波窗口
    this.cancelStopSettleTimer();
    const from: TtsState = this.machineState;
    this.machineState = TtsState.STOPPING;
    this.pendingAction = action;
    this.pendingActionName = name;
    if (this.engine) {
      try { this.engine.stop(); } catch (e) {
        hilog.warn(DOMAIN, TAG, 'engine.stop failed: %s', String(e));
        FileLogger.getInstance().logCritical(TAG, `[requestStopThen] engine.stop FAILED: ${String(e)}`);
      }
    }
    this.stopSettleTimerId = setTimeout(() => {
      this.stopSettleTimerId = -1;
      FileLogger.getInstance().logCritical(TAG, `[SETTLE] timeout ${STOP_SETTLE_MS}ms (onStop never came) → settle`);
      this.settleFromStopping('TIMEOUT');
    }, STOP_SETTLE_MS);
    FileLogger.getInstance().logCritical(TAG,
      `[STATE] ${from}→STOPPING (pending=${name || 'null'}) ${decision.reason} + settleTimer(${STOP_SETTLE_MS}ms)`);
  }

  private cancelStopSettleTimer(): void {
    if (this.stopSettleTimerId !== -1) {
      clearTimeout(this.stopSettleTimerId);
      this.stopSettleTimerId = -1;
    }
  }

  /**
   * settleFromStopping: 停稳——余波窗口结束（onStop到达或超时）。
   * 清timer → 执行pendingAction → pendingAction里的speak会把状态转成SPEAKING；
   * 若无action或action未转入SPEAKING，则按语义归位（纯停→IDLE）。
   */
  private settleFromStopping(trigger: string): void {
    if (this.machineState !== TtsState.STOPPING) {
      FileLogger.getInstance().logCritical(TAG, `[SETTLE] ignored (state=${this.machineState}, trigger=${trigger})`);
      return;
    }
    this.cancelStopSettleTimer();
    const action = this.pendingAction;
    const name = this.pendingActionName;
    this.pendingAction = null;
    this.pendingActionName = '';
    FileLogger.getInstance().logCritical(TAG, `[SETTLE] trigger=${trigger} → run pendingAction '${name || 'null'}'`);
    // 先归位IDLE；action里的doSpeak会转SPEAKING
    this.machineState = TtsState.IDLE;
    if (action) { action(); }
    if (this.machineState === TtsState.IDLE) {
      FileLogger.getInstance().logCritical(TAG, `[STATE] STOPPING→IDLE (settled, no speak)`);
    } else {
      FileLogger.getInstance().logCritical(TAG, `[STATE] STOPPING→${this.machineState} (settled → '${name}')`);
    }
  }

  
  /**
   * speak: 用户想听 → 更新chunks + requestStopThen(读targetChunk)
   * 先停稳旧请求（吸收余波），再读新文本第startChunk段。
   */
  speak(text: string, startChunk: number = 0): void {
    if (!this.engine) {
      this.pendingText = text; this.pendingStartChunk = startChunk; return;
    }
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks;
    this.chunkParaMap = r.chunkParaMap;
    this.targetChunk = (startChunk > 0 && startChunk < this.chunks.length) ? startChunk : 0;
    this.isListening = true;
    FileLogger.getInstance().log(TAG, `[speak] isListening=true targetChunk=${this.targetChunk} chunks=${this.chunks.length} len=${text.length}`);
    this.notifyState();
    this.requestStopThen((): void => { this.speakTargetChunk(); }, `speak@${this.targetChunk}`);
  }

  preloadNextChunks(text: string): void {
    if (!text || text.length === 0) return;
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.nextChunks = r.chunks; this.nextChunkParaMap = r.chunkParaMap;
  }

  /**
   * speakPreloaded: 读预加载的下一页。走停稳协议——先把当前页停稳再读，吸收余波。
   */
  speakPreloaded(): boolean {
    if (this.nextChunks.length === 0) { return false; }
    this.chunks = this.nextChunks; this.chunkParaMap = this.nextChunkParaMap;
    this.nextChunks = []; this.nextChunkParaMap = [];
    this.targetChunk = 0; this.isListening = true;
    FileLogger.getInstance().log(TAG, `[speakPreloaded] isListening=true targetChunk=0 chunks=${this.chunks.length}`);
    this.notifyState();
    this.requestStopThen((): void => { this.doSpeak(); }, 'speakPreloaded@0');
    return true;
  }

  splitText(text: string): string[] {
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.chunks = r.chunks; this.chunkParaMap = r.chunkParaMap; return r.chunks;
  }

  getCurrentParagraphIdx(): number { return getParagraphIdx(this.chunkParaMap, Math.max(0, this.targetChunk)); }

  
  /**
   * speakTargetChunk: 读targetChunk指向的段落。
   * 只在非STOPPING时调（STOPPING期间的一切speak由pendingAction在停稳后执行）。
   */
  speakTargetChunk(): void {
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
    if (this.targetChunk < 0) { this.targetChunk = 0; } // 哨兵-1归位
    if (!this.engine || this.targetChunk >= this.chunks.length) {
      this.isListening = false;
      this.machineState = TtsState.IDLE;
      this.notifyState(); return;
    }
    this.doSpeak();
  }

  private doSpeak(): void {
    if (this.targetChunk < 0) { this.targetChunk = 0; } // 哨兵-1归位
    if (!this.engine || this.targetChunk >= this.chunks.length) {
      this.isListening = false;
      this.machineState = TtsState.IDLE;
      this.notifyState(); return;
    }
    this.requestId = Date.now().toString() + '-' + this.targetChunk;
    const params = buildSpeakParams(this.speed, 0.8, 1.0, this.requestId);
    this.machineState = TtsState.SPEAKING;
    try {
      this.engine.speak(this.chunks[this.targetChunk], params);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'engine.speak failed: %s', String(e));
      this.isListening = false; this.machineState = TtsState.IDLE; this.notifyState();
    }
    FileLogger.getInstance().log(TAG, `[doSpeak] targetChunk=${this.targetChunk}/${this.chunks.length} reqId=${this.requestId}`);
  }

  /**
   * onChunkComplete: SPEAKING态一段真读完了 → targetChunk++ → 读下一段。
   * 调用前已由状态机确认当前处于SPEAKING且isListening=true。
   */
  onChunkComplete(): void {
    FileLogger.getInstance().log(TAG, `[onChunkComplete] targetChunk=${this.targetChunk}/${this.chunks.length} isListening=${this.isListening}`);
    this.targetChunk++;
    if (this.isListening && this.targetChunk < this.chunks.length) {
      this.speakTargetChunk(); return;
    }
    if (this.targetChunk >= this.chunks.length) {
      this.isListening = false;
      this.machineState = TtsState.IDLE;
      this.notifyState();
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
        FileLogger.getInstance().logCritical(TAG, `onComplete type=1 reqId=${reqId} state=${this.machineState} targetChunk=${this.targetChunk} isListening=${this.isListening}`);
        const d = dispatchCallback(this.machineState, 'onComplete', this.isListening);
        FileLogger.getInstance().logCritical(TAG, `onComplete → ${d.action} (${d.reason})`);
        if (d.action === 'advance') {
          // 事件溯源: 段落真读完推进（EV行，非状态变迁）
          FileLogger.getInstance().logEvent('EV', 'advance', '', 'SYSTEM', 'advance',
            `chunk=${this.targetChunk}/${this.chunks.length} reqId=${reqId}`);
          this.onChunkComplete();
        }
        // ignore / settle(onComplete不触停稳——只有onStop或超时停稳)
      },
      onStop: (reqId: string, response: textToSpeech.StopResponse) => {
        FileLogger.getInstance().logCritical(TAG, `onStop reqId=${reqId} type=${response.type} state=${this.machineState} targetChunk=${this.targetChunk} isListening=${this.isListening} currentReqId=${this.requestId}`);
        const d = dispatchCallback(this.machineState, 'onStop', this.isListening);
        FileLogger.getInstance().logCritical(TAG, `onStop → ${d.action} (${d.reason})`);
        if (d.action === 'replay') {
          // SPEAKING态系统中断（锁屏/音频抢占）→ 停稳引擎再重读targetChunk，防重入
          this.requestStopThen((): void => { this.speakTargetChunk(); }, `replay@${this.targetChunk}`);
        } else if (d.action === 'settle') {
          // STOPPING余波窗口收到onStop → 停稳，执行pendingAction
          this.settleFromStopping('onStop');
        }
        // ignore（IDLE态）→ 不做任何事
      },
      onData: (_reqId: string, _audioData: ArrayBuffer, _response: textToSpeech.SynthesisResponse) => {},
      onError: (reqId: string, errorCode: number, errorMessage: string) => {
        FileLogger.getInstance().logCritical(TAG, `onError code=${errorCode} msg=${errorMessage} reqId=${reqId} state=${this.machineState}`);
        if (this.machineState !== TtsState.SPEAKING) return; // 余波/空闲态的错误忽略
        if (!this.isListening) return;
        this.targetChunk++;
        if (this.targetChunk < this.chunks.length) {
          this.speakTargetChunk();
        } else {
          this.isListening = false;
          this.machineState = TtsState.IDLE;
          this.notifyState(); this.triggerChapterComplete();
        }
      },
    };
  }

  /**
   * pause: 用户不想听了 → isListening=false + 停稳协议纯停（action=null）。
   * 余波里的onComplete/onStop全被STOPPING/IDLE态忽略。
   */
  pause(): void {
    const stack = new Error().stack || '';
    const caller = stack.split('\n').slice(1, 4).map((s: string) => s.trim()).join(' | ');
    FileLogger.getInstance().logCritical(TAG, `pause CALLED FROM: ${caller} isListening=${this.isListening} state=${this.machineState}`);
    this.isListening = false;
    this.notifyState();
    this.requestStopThen(null, 'pause');
    FileLogger.getInstance().log(TAG, `[pause] isListening=false`);
  }

  /**
   * stopOnly: 只停（不设isListening=false，不clear）。翻页/跨章前调用——
   * 余波在STOPPING窗口被吸收，后续flipToPage/speak的pendingAction在新窗口执行。
   */
  stopOnly(): void {
    FileLogger.getInstance().log(TAG, `[stopOnly] isListening=${this.isListening} state=${this.machineState} targetChunk=${this.targetChunk}`);
    this.requestStopThen(null, 'stopOnly');
  }

  /**
   * flipToPage: 翻页时调用——更新新页内容 + targetChunk=0 + isListening=true +
   * requestStopThen(读新页第1段)。
   * 旧页请求的余波（假onComplete/假onStop）全部落在STOPPING窗口被忽略；
   * 停稳后只执行一次"读新页第1段" → 新页第1段必读且只读一遍。
   * 快速连翻：每次flipToPage重启STOPPING窗口+替换pendingAction，只有最后一次的读被执行。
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
    FileLogger.getInstance().log(TAG, `[flipToPage] chunks=${this.chunks.length} state=${this.machineState} → settle protocol → read chunk 0 once`);
    this.requestStopThen((): void => { this.speakTargetChunk(); }, 'flipToPage@0');
  }

  /**
   * resume: 从targetChunk继续读（用于AVSession/音频中断恢复）。
   * 走停稳协议：先吸收旧请求余波，停稳后读targetChunk。
   */
  resume(): void {
    if (this.targetChunk < 0) { this.targetChunk = 0; }
    this.isListening = true;
    this.notifyState();
    FileLogger.getInstance().log(TAG, `[resume] isListening=true targetChunk=${this.targetChunk} state=${this.machineState}`);
    if (!this.engine || this.targetChunk >= this.chunks.length) { return; }
    this.requestStopThen((): void => { this.speakTargetChunk(); }, `resume@${this.targetChunk}`);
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
    this.requestStopThen((): void => { this.speakTargetChunk(); }, `stopAndSpeak@${this.targetChunk}`);
  }

  /**
   * forceRefresh: 回前台健康检查兜底(2026-10-23)。
   * 后台音频回调被系统冻结时SPEAKING是假活; 回前台3秒无推进时强制停稳重读当前段。
   * onBackground已stepBack, 重读落点=用户听到的位置。
   */
  forceRefresh(): void {
    FileLogger.getInstance().logCritical(TAG, `[forceRefresh] state=${this.machineState} targetChunk=${this.targetChunk}`);
    this.requestStopThen((): void => { this.speakTargetChunk(); }, `forceRefresh@${this.targetChunk}`);
  }

  getSpeed(): number { return this.speed; }
  getCurrentChunk(): number { return Math.max(0, this.targetChunk); }
  getTotalChunks(): number { return this.chunks.length; }
  isEngineReady(): boolean { return this.engine !== null; }
  hasContent(): boolean { return this.chunks.length > 0; }
  isCurrentlyListening(): boolean { return this.isListening; }
  getRecoveryTimerId(): number { return this.recoveryTimerId; }
  getLastCompleteTime(): number { return 0; }

  clear(): void {
    if (this.chunks.length === 0 && this.targetChunk === 0 && !this.isListening && this.requestId === '' && this.machineState === TtsState.IDLE) return;
    FileLogger.getInstance().log(TAG, `[clear] chunks=${this.chunks.length} targetChunk=${this.targetChunk} isListening=${this.isListening} state=${this.machineState}`);
    this.cancelStopSettleTimer();
    this.pendingAction = null;
    this.pendingActionName = '';
    this.chunks = []; this.chunkParaMap = []; this.nextChunks = []; this.nextChunkParaMap = [];
    this.targetChunk = 0; this.isListening = false;
    this.requestId = '';
    this.machineState = TtsState.IDLE;
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
    FileLogger.getInstance().logCritical(TAG, `[STATE] clear → IDLE`);
  }

  shutdown(): void {
    FileLogger.getInstance().logCritical(TAG, 'shutdown: engine shutting down');
    this.cancelStopSettleTimer();
    this.pendingAction = null;
    this.pendingActionName = '';
    if (this.recoveryTimerId !== -1) { clearTimeout(this.recoveryTimerId); this.recoveryTimerId = -1; }
    if (this.engine) {
      try { this.engine.shutdown(); } catch (e) { hilog.error(DOMAIN, TAG, 'shutdown failed: %s', String(e)); }
      this.engine = null;
      FileLogger.getInstance().log(TAG, 'shutdown: system engine shut down');
    }
    this.isListening = false; this.chunks = [];
    this.machineState = TtsState.IDLE;
  }
}