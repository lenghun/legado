import { textToSpeech } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';
import { splitTextIntoChunks, getParagraphIdx, buildSpeakParams } from './TTSChunker';
import { TTSState, TTSStateCallback } from './TTSTypes';
import { FileLogger } from './FileLogger';
import { describeProgress as describeProgressPure, progressBudgetMs as progressBudgetMsPure, ProgressReport } from './TTSProgressFlow';
import { TtsState, dispatchCallback, shouldEnterStopping } from './TTSStateMachineFlow';

export { TTSState, TTSStateCallback } from './TTSTypes';
export { TtsState as TtsMachineState } from './TTSStateMachineFlow';

const TAG = 'TTSManager';
const DOMAIN = 0x9902;
const MAX_CHUNK_LENGTH = 8000;
const SPEED_KEY = 'tts_speed';
const STOP_SETTLE_MS = 300;
// 重建引擎后到下发 speak 的等待：新建的在线引擎立刻喂文本会被回一条极短的"完成"
// （2026-11-05 真机实测：87 字 495ms 报完成 → 跳段），先让它就绪。
const REBUILD_SETTLE_MS = 200;
const START_WATCHDOG_MS = 4000; // doSpeak→onStart正常<200ms，4秒=30倍余量（_briefs/14）
const PROGRESS_CHECK_MS = 5000; // 推进看门狗巡检周期
const MAX_ERROR_RETRY = 2;
/**
 * 退后台是否主动销毁重建引擎。
 * true  = 旧策略（2026-10-28 拍板）：退后台就重建，代价是重建引擎 1~3s + settle 200ms 的静默空档；
 * false = 新策略：退后台不重建、保持播放；回前台只在"确实没在播"时补一次续读，
 *         引擎真哑由 startWatchdog(4s) / 推进看门狗(5s) 兜底（它们才是失效判据）。
 */
const BG_PROACTIVE_REBUILD = false;
 // 单段合成失败重试上限（错误≠读完）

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
 *
 * startWatchdog引擎哑死守护（2026-10-26事故, _briefs/14_tts_rebuild.md）：
 * doSpeak后4秒无onStart（引擎回调链冻结）→ recreateEngine销毁重建 → 重读targetChunk；
 * 每段只重建1次，重建后仍哑则放弃自动恢复。独立旁路，不改3状态机转换。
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
  private requestId: string = '';
  /** 重建引擎后到下发 speak 的等待（生产 500ms；UT 置 0 便于同步断言） */
  private rebuildSettleMs: number = REBUILD_SETTLE_MS;
  /** 退后台标记：回前台时判断是否需要补续读 */
  private bgSuspended: boolean = false;
  /** 测试可覆写：退后台是否主动重建引擎（生产默认 BG_PROACTIVE_REBUILD） */
  private bgProactiveRebuild: boolean = BG_PROACTIVE_REBUILD;
  /** init 单飞（D7）：并发的 createEngine 只会有一个真正执行 */
  private initPromise: Promise<void> | null = null;
  private pendingText: string = '';
  private pendingStartChunk: number = 0;
  private nextChunks: string[] = [];
  private nextChunkParaMap: number[][] = [];
    private machineState: TtsState = TtsState.IDLE;
  private pendingAction: (() => void) | null = null;
  private pendingActionName: string = '';
  private stopSettleTimerId: number = -1;
  // startWatchdog: 引擎哑死守护（2026-10-26事故, _briefs/14_tts_rebuild.md）
  private startWatchdogTimerId: number = -1;
  private startWatchdogMs: number = START_WATCHDOG_MS; // 测试可覆写缩短
  private rebuildCount: number = 0;        // 当前段已自动重建次数（每段上限1）
  private rebuilding: boolean = false;     // 引擎重建窗口标志（隔离旧引擎余波回调）
  private isWatchdogReread: boolean = false; // watchdog重读标记（其doSpeak不重置重建预算）
  private nextChunksToken: string = ''; // 预读队列归属令牌「章:页」，消费时校验（审计A4）
  private progressTimerId: number = -1; // 推进看门狗（审计B1）：SPEAKING却长时间不推进
  private lastChunkStartTs: number = 0; // 本段onStart时间（起算点；doSpeak→onStart由startWatchdog管）
  private lastChunkChars: number = 0; // 本段字数，用于时长预算
  private progressEscalation: number = 0; // 升级阶梯：1=重读当前段 2=重建引擎 3=放弃收尾
  private errorRetryCount: number = 0; // 当前段合成错误已重试次数
  private abortCallback: ((reason: string) => void) | null = null; // 自动恢复放弃时通知上层收尾

  private constructor() {}

  static getInstance(): TTSManager {
    if (!TTSManager.instance) { TTSManager.instance = new TTSManager(); }
    return TTSManager.instance;
  }

  onStateChange(callback: TTSStateCallback): void { this.stateCallback = callback; }
  onChapterComplete(callback: () => void): void { this.chapterCompleteCallback = callback; }

  /**
   * 自动恢复放弃时的回调（合成连续失败 / 推进看门狗三级仍不推进）。
   * 上层负责 setPlaying(false) 与用户提示——绝不能让通知栏停在"播放中"而实际无声。
   */
  onAbort(callback: (reason: string) => void): void { this.abortCallback = callback; }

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

  async init(): Promise<void> {
    // D7(2026-11-05)：并发调用方（MainPage / speakChapterPage）都在 engine==null 时进入会各建一个引擎，
    // 后者覆盖前者 → 先前那个永不 shutdown。用 in-flight promise 单飞。
    if (this.engine) { return; }
    if (this.initPromise) { return this.initPromise; }
    this.initPromise = this.doInit();
    try {
      await this.initPromise;
    } finally {
      this.initPromise = null;
    }
  }

  private async doInit(): Promise<void> {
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
    // 2026-11-02审计A4：预读队列属于"下一页"，新朗读开始时必须作废，否则页末会消费陈旧页
    this.nextChunks = []; this.nextChunkParaMap = []; this.nextChunksToken = '';
    this.targetChunk = (startChunk > 0 && startChunk < this.chunks.length) ? startChunk : 0;
    this.isListening = true;
    this.progressEscalation = 0; this.errorRetryCount = 0;
    FileLogger.getInstance().log(TAG, `[speak] isListening=true targetChunk=${this.targetChunk} chunks=${this.chunks.length} len=${text.length}`);
    this.notifyState();
    this.requestStopThen((): void => { this.speakTargetChunk(); }, `speak@${this.targetChunk}`);
  }

  preloadNextChunks(text: string): void {
    if (!text || text.length === 0) { this.clearPreload(); return; }
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.nextChunks = r.chunks; this.nextChunkParaMap = r.chunkParaMap; this.nextChunksToken = '';
  }

  /** 带归属令牌的预读：token=「章:页」，消费时校验（2026-11-02审计A4） */
  preloadNextChunksWithToken(text: string, token: string): void {
    if (!text || text.length === 0) { this.clearPreload(); return; }
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH);
    this.nextChunks = r.chunks; this.nextChunkParaMap = r.chunkParaMap; this.nextChunksToken = token;
  }

  /** 作废预读队列（字号提交/页边界变化后调用，防消费旧版式的下一页） */
  clearPreload(): void {
    this.nextChunks = []; this.nextChunkParaMap = []; this.nextChunksToken = '';
  }

  /**
   * speakPreloaded: 读预加载的下一页。走停稳协议——先把当前页停稳再读，吸收余波。
   */
  speakPreloaded(): boolean {
    return this.speakPreloadedWithToken('');
  }

  /** 带令牌消费预读队列：token不匹配→拒绝消费并清队列，交回上层走speakChapter读当前页（审计A4） */
  speakPreloadedWithToken(token: string): boolean {
    if (this.nextChunks.length === 0) { return false; }
    if (token !== '' && this.nextChunksToken !== '' && token !== this.nextChunksToken) {
      FileLogger.getInstance().logCritical(TAG,
        `[speakPreloaded] token mismatch (want=${token} got=${this.nextChunksToken}) → reject & clear`);
      this.clearPreload();
      return false;
    }
    this.chunks = this.nextChunks; this.chunkParaMap = this.nextChunkParaMap;
    this.nextChunks = []; this.nextChunkParaMap = []; this.nextChunksToken = '';
    this.targetChunk = 0; this.isListening = true;
    this.progressEscalation = 0; this.errorRetryCount = 0;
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
    if (this.targetChunk < 0) { this.targetChunk = 0; } // 哨兵-1归位
    if (!this.engine) {
      if (this.rebuilding) {
        // 引擎重建窗口：请求暂存不执行，重建完成后由startWatchdog重读当前targetChunk
        // （翻页/rereadCurrentChunk 等在重建期间到达的请求因此不丢失、也不误杀isListening）
        FileLogger.getInstance().log(TAG, `[speakTargetChunk] engine rebuilding — defer read (targetChunk=${this.targetChunk})`);
        return;
      }
      this.isListening = false;
      this.machineState = TtsState.IDLE;
      this.notifyState(); return;
    }
    if (this.targetChunk >= this.chunks.length) {
      this.isListening = false;
      this.machineState = TtsState.IDLE;
      this.notifyState(); return;
    }
    this.doSpeak();
  }

  private doSpeak(): void {
    const isReread: boolean = this.isWatchdogReread;
    this.isWatchdogReread = false; // 消费即清，防早退路径泄漏
    if (this.targetChunk < 0) { this.targetChunk = 0; } // 哨兵-1归位
    if (!this.engine || this.targetChunk >= this.chunks.length) {
      this.isListening = false;
      this.machineState = TtsState.IDLE;
      this.notifyState(); return;
    }
    this.requestId = Date.now().toString() + '-' + this.targetChunk;
    const params = buildSpeakParams(this.speed, 0.8, 1.0, this.requestId);
    this.machineState = TtsState.SPEAKING;
    this.lastChunkChars = this.chunks[this.targetChunk].length;
    this.lastChunkStartTs = 0; // 起算点等onStart（doSpeak→onStart由startWatchdog兜底）
    try {
      this.engine.speak(this.chunks[this.targetChunk], params);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'engine.speak failed: %s', String(e));
      this.isListening = false; this.machineState = TtsState.IDLE; this.notifyState();
    }
    FileLogger.getInstance().log(TAG, `[doSpeak] targetChunk=${this.targetChunk}/${this.chunks.length} reqId=${this.requestId}`);
    if (!isReread) { this.rebuildCount = 0; } // 新朗读请求 → 重置"每段只重建1次"预算（watchdog重读不重置）
    this.armStartWatchdog(); // 哑死守护：N秒无onStart → recreateEngine重读（覆盖所有doSpeak入口）
    this.armProgressWatchdog(); // 推进看门狗：onStart后长时间不推进 → 重读/重建/收尾
  }

  /**
   * onChunkComplete: SPEAKING态一段真读完了 → targetChunk++ → 读下一段。
   * 调用前已由状态机确认当前处于SPEAKING且isListening=true。
   */
  onChunkComplete(): void {
    FileLogger.getInstance().log(TAG, `[onChunkComplete] targetChunk=${this.targetChunk}/${this.chunks.length} isListening=${this.isListening}`);
    this.errorRetryCount = 0; // 真推进了 → 错误重试预算与看门狗阶梯都清零
    this.progressEscalation = 0;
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

  /**
   * 观测用：算本段"实际播了多久 vs 按字数预期多久"。
   * 只用于日志取证（后台回来是否被误报为完成），不参与任何决策。
   */
  private describeProgress(reqId: string): string {
    const chunkText = (this.targetChunk >= 0 && this.targetChunk < this.chunks.length) ? this.chunks[this.targetChunk] : '';
    const elapsed = this.lastChunkStartTs > 0 ? (Date.now() - this.lastChunkStartTs) : -1;
    const report: ProgressReport = describeProgressPure({
      reqId: reqId, chunk: this.targetChunk, totalChunks: this.chunks.length,
      chars: chunkText.length, elapsedMs: elapsed, speed: this.speed,
    });
    const head: string = chunkText.substring(0, 16).replace(/\s+/g, '');
    return `${report.line} head="${head}"`;
  }

  private createListener(): textToSpeech.SpeakListener {
    return {
      onStart: (reqId: string, response: textToSpeech.StartResponse) => {
        if (this.requestId !== '' && reqId !== this.requestId) {
          // 旧请求的迟到 onStart 不能撤当前段看门狗/重置起算点
          FileLogger.getInstance().log(TAG, `onStart ignored (stale reqId=${reqId} current=${this.requestId})`);
          return;
        }
        this.disarmStartWatchdog(); // 引擎真活信号到达 → 撤除哑死守护
        this.lastChunkStartTs = Date.now(); // 推进看门狗起算点：此刻起按字数预算判超时
        FileLogger.getInstance().log(TAG, `onStart sr=${response.sampleRate} ${this.describeProgress(reqId)}`);
        this.notifyState();
      },
      onComplete: (reqId: string, response: textToSpeech.CompleteResponse) => {
        if (response.type === 0) { return; } // 合成完成，忽略
        // 重建窗口内 requestId 为空 → 旧回调自然落到下面这道 ID 闸（不再单独判 rebuilding）
        if (reqId !== this.requestId) {
          // 2026-11-05 审计：旧请求的迟到完成不能算到当前段头上（此前只有 onError 有这层校验）
          FileLogger.getInstance().log(TAG, `onComplete ignored (stale reqId=${reqId} current=${this.requestId})`);
          return;
        }
        FileLogger.getInstance().logCritical(TAG, `onComplete type=1 state=${this.machineState} isListening=${this.isListening} ${this.describeProgress(reqId)}`);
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
        if (reqId !== this.requestId) {
          // 2026-11-05 审计：旧请求的 onStop 不能打断当前段（真机实测会出现 -1 的 stop 打在 -2 的请求上）
          FileLogger.getInstance().log(TAG, `onStop ignored (stale reqId=${reqId} current=${this.requestId})`);
          return;
        }
        FileLogger.getInstance().logCritical(TAG, `onStop type=${response.type} state=${this.machineState} isListening=${this.isListening} currentReqId=${this.requestId} ${this.describeProgress(reqId)}`);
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
        if (reqId !== this.requestId) {
          // 2026-11-02审计A3：旧请求的迟到错误不能算到当前段头上
          FileLogger.getInstance().log(TAG, `onError ignored (stale reqId=${reqId} current=${this.requestId})`);
          return;
        }
        this.errorRetryCount++;
        if (this.errorRetryCount <= MAX_ERROR_RETRY) {
          // 2026-11-02审计A3：错误≠读完——旧行为直接 targetChunk++ 会把整段内容静默吞掉
          FileLogger.getInstance().logCritical(TAG, `[onError] retry ${this.errorRetryCount}/${MAX_ERROR_RETRY} chunk=${this.targetChunk}/${this.chunks.length}`);
          this.requestStopThen((): void => { this.speakTargetChunk(); }, `onErrorRetry@${this.targetChunk}`);
          return;
        }
        // 连续失败：停稳+暂停+通知上层收尾，不再谎报播放中
        FileLogger.getInstance().logCritical(TAG, `[onError] give up after ${MAX_ERROR_RETRY} retries chunk=${this.targetChunk}/${this.chunks.length} code=${errorCode}`);
        this.errorRetryCount = 0;
        this.pause();
        if (this.abortCallback) { this.abortCallback(`合成失败 code=${errorCode}`); }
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
    this.disarmStartWatchdog(); // 用户不想听了 → 撤除哑死守护（无僵尸定时器）
    this.disarmProgressWatchdog(); // 同理：暂停后不再判推进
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
    this.nextChunksToken = '';
    this.targetChunk = 0;
    this.isListening = true;
    this.progressEscalation = 0; this.errorRetryCount = 0;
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
    if (!this.engine || this.targetChunk >= this.chunks.length) {
      // 2026-11-02审计A8：早退前绝不能留 isListening=true 的假播态（否则播控显示播放、实际无声无调度）
      this.isListening = false;
      this.machineState = TtsState.IDLE;
      this.notifyState();
      FileLogger.getInstance().logCritical(TAG, `[resume] nothing to read (engine=${this.engine ? 'ok' : 'null'} chunk=${this.targetChunk}/${this.chunks.length}) → stay paused`);
      return;
    }
    this.isListening = true;
    this.notifyState();
    FileLogger.getInstance().log(TAG, `[resume] isListening=true targetChunk=${this.targetChunk} state=${this.machineState}`);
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
   * rereadCurrentChunk: 停稳后重读当前段（推进看门狗一级恢复动作）。
   * 唯一调用点是 checkProgress()；旧的"回前台健康检查"路径已删（20号），故不再对外暴露。
   */
  private rereadCurrentChunk(): void {
    FileLogger.getInstance().logCritical(TAG, `[rereadCurrentChunk] state=${this.machineState} targetChunk=${this.targetChunk}`);
    this.requestStopThen((): void => { this.speakTargetChunk(); }, `reread@${this.targetChunk}`);
  }

  /**
   * rebuildThenReread: 三条恢复路径（退后台 / 引擎哑死 / 推进看门狗二级）共用的
   * 「重建引擎 → 等引擎就绪 → 重读当前段」实现，避免三份逻辑各自漂移。
   *
   * 单一判据：进入重建窗口时把 requestId 置空 —— 旧引擎的任何回调都因 ID 不匹配被丢弃，
   * 不再依赖 rebuilding 标志做二次拦截（该标志只保留「重建期间推迟 speak」的职责）。
   *
   * @param reason  日志标识
   * @param keepWatchdogReread 重读时是否置 isWatchdogReread（哑死路径要，避免重置重建预算）
   * @returns 'reread' 已发起重读 / 'aborted' 用户已暂停或已翻段 / 'failed' 引擎没起来
   */
  private async rebuildThenReread(reason: string, keepWatchdogReread: boolean): Promise<string> {
    const reqIdBefore: string = this.requestId;
    this.rebuilding = true;
    this.requestId = ''; // 旧回调的 ID 自此全部失效
    try {
      await this.recreateEngine();
    } catch (e) {
      this.rebuilding = false;
      FileLogger.getInstance().logCritical(TAG, `[${reason}] recreateEngine FAILED: ${String(e)}`);
      return 'failed';
    }
    this.rebuilding = false;

    if (!this.isListening) {
      this.machineState = TtsState.IDLE;
      this.notifyState();
      FileLogger.getInstance().log(TAG, `[${reason}] user stopped during rebuild — stay IDLE`);
      return 'aborted';
    }
    if (this.requestId !== '' && this.requestId !== reqIdBefore) {
      // 重建窗口内到达的新 speak 已由 init() 的 pendingText 通道开读 → 不重读（防读两遍）
      FileLogger.getInstance().log(TAG, `[${reason}] new speak consumed during rebuild — skip reread`);
      return 'aborted';
    }

    // 等新引擎就绪（实测重建后立刻 speak 会拿到一条极短视频的假完成 → 跳段）
    const token: number = this.targetChunk;
    await this.delay(this.rebuildSettleMs);
    if (!this.isListening) {
      FileLogger.getInstance().log(TAG, `[${reason}] user stopped during settle — skip reread`);
      return 'aborted';
    }
    if (this.targetChunk !== token) {
      FileLogger.getInstance().log(TAG, `[${reason}] chunk changed during settle (${token}→${this.targetChunk}) — skip reread`);
      return 'aborted';
    }
    this.isWatchdogReread = keepWatchdogReread;
    try { this.speakTargetChunk(); } finally { this.isWatchdogReread = false; }
    return 'reread';
  }

  /**
   * onAppBackground: 退后台销毁重建TTS引擎并重读当前段（2026-10-28, _briefs/17_bgrebuild.md, 用户拍板）。
   * 根治三病: 锁屏提前报完成(reqId正常但假complete)/迟到余波/引擎哑死 — 旧引擎连同其回调链整体废弃。
   * 锚点=targetChunk不动: 重读当前段, 不跳段不重读整页; 旧v2.0.2"后退一格"补丁连根删除。
   * isListening语义: 重建期间用户感知短暂静默, 引擎就绪后立即重读当前段。
   * chunks/nextChunks/targetChunk/预读队列全不动 — 引擎只是喇叭, 内容SSOT不变。
   */
  async onAppBackground(): Promise<void> {
    const tStart: number = Date.now();
    if (!this.bgProactiveRebuild) {
      // 新策略：不动引擎，让系统 TTS 继续播（切后台不该有静默空档）
      this.bgSuspended = true;
      FileLogger.getInstance().logCritical(TAG,
        `[onAppBackground] keep engine (no rebuild) listening=${this.isCurrentlyListening()} chunk=${this.targetChunk}/${this.chunks.length} state=${this.machineState}`);
      return;
    }
    if (!this.isCurrentlyListening()) {
      // 未在听: 无需重建 — 只留EV快照(与EntryAbility旧版行为一致), 不动引擎
      FileLogger.getInstance().logCritical(TAG, `[onAppBackground] not listening — skip rebuild`);
      FileLogger.getInstance().logEvent('EV', 'onBackground_snapshot', '', 'LIFECYCLE', 'onBackground',
        `isListening=false chunk=${this.getCurrentChunk()}/${this.getTotalChunks()}`);
      return;
    }
    const chunkBefore: number = this.targetChunk;
    FileLogger.getInstance().logCritical(TAG, `[onAppBackground] listening — destroy & rebuild engine, reread chunk=${chunkBefore}`);
    FileLogger.getInstance().logEvent('EV', 'onBackground_snapshot', '', 'LIFECYCLE', 'onBackground',
      `isListening=true chunk=${this.getCurrentChunk()}/${this.getTotalChunks()}`);
    this.disarmStartWatchdog(); // 撤掉旧引擎speak挂着的哑死定时器, 防重建窗口内双重建竞态; 重读的doSpeak会重新武装
    const tRebuild0: number = Date.now();
    const r: string = await this.rebuildThenReread('onAppBackground', false);
    FileLogger.getInstance().logCritical(TAG,
      `[bgTiming] rebuild+reread=${Date.now() - tRebuild0}ms total=${Date.now() - tStart}ms result=${r}`);
    if (r === 'failed') {
      FileLogger.getInstance().logCritical(TAG, `[onAppBackground] rebuild FAILED — give up auto recovery`);
      this.isListening = false;
      this.machineState = TtsState.IDLE;
      this.notifyState();
      return;
    }
    if (r === 'aborted') { return; }
    FileLogger.getInstance().logCritical(TAG, `[onAppBackground] rebuild done — reread chunk ${chunkBefore} → ${this.targetChunk}`);
    FileLogger.getInstance().logEvent('EV', 'onBackground_rebuild', '', 'LIFECYCLE', 'onBackground',
      `chunkBefore=${chunkBefore} chunkAfter=${this.targetChunk}`);
  }

  /** 回前台：不重建；仅当"应该在播但没在播"时补一次续读（引擎真哑由看门狗兜底） */
  onAppForeground(): void {
    const wasBg: boolean = this.bgSuspended;
    this.bgSuspended = false;
    FileLogger.getInstance().log(TAG,
      `[onAppForeground] wasBg=${wasBg} listening=${this.isListening} state=${this.machineState} chunk=${this.targetChunk}/${this.chunks.length}`);
    if (!wasBg) { return; }
    if (!this.isListening || this.chunks.length === 0) { return; }
    if (this.machineState === TtsState.SPEAKING) { return; } // 还在播，不打扰
    this.rereadCurrentChunk();
  }

  /**
   * startWatchdog: 引擎哑死守护（2026-10-26事故, _briefs/14_tts_rebuild.md）。
   * 事故根因: 系统TTS引擎长时间后台播放后回调链冻结，doSpeak后连onStart都不来，
   * 重发speak无效，唯一恢复=销毁重建引擎。onStart是"引擎真活"的唯一信号：
   * doSpeak发出后N秒（默认4s，正常<200ms）无onStart → recreateEngine重建 → 重读。
   * 覆盖所有doSpeak入口（speak/advance/rereadCurrentChunk 续读）：
   * arm在doSpeak尾部、disarm在onStart头部，自然全覆盖。独立旁路，不碰3状态机。
   */
  private armStartWatchdog(): void {
    this.disarmStartWatchdog();
    this.startWatchdogTimerId = setTimeout(() => { this.onStartWatchdogFired(); }, this.startWatchdogMs);
  }

  private disarmStartWatchdog(): void {
    if (this.startWatchdogTimerId !== -1) {
      clearTimeout(this.startWatchdogTimerId);
      this.startWatchdogTimerId = -1;
    }
  }

  /** watchdog到点仍无onStart → 重建引擎1次并重读当前段；重建后仍哑则放弃自动恢复。 */
  private async onStartWatchdogFired(): Promise<void> {
    this.startWatchdogTimerId = -1;
    if (!this.isListening || this.machineState !== TtsState.SPEAKING) {
      FileLogger.getInstance().log(TAG, `[startWatchdog] fired but state=${this.machineState} isListening=${this.isListening} — ignore`);
      return;
    }
    if (this.rebuildCount >= 1) {
      // 重建后重读又无onStart → 放弃自动恢复（防死循环重建）；引擎保留，用户手动点播放再试
      this.isListening = false;
      this.machineState = TtsState.IDLE;
      this.notifyState();
      FileLogger.getInstance().logCritical(TAG, `[startWatchdog] no onStart after rebuild — give up auto recovery (chunk=${this.targetChunk})`);
      return;
    }
    this.rebuildCount++;
    FileLogger.getInstance().logCritical(TAG, `[startWatchdog] no onStart in ${this.startWatchdogMs}ms — engine is mute → recreateEngine (chunk=${this.targetChunk})`);
    const r: string = await this.rebuildThenReread('startWatchdog', true);
    if (r === 'failed') {
      FileLogger.getInstance().logCritical(TAG, `[startWatchdog] recreateEngine FAILED — give up`);
      this.isListening = false;
      this.machineState = TtsState.IDLE;
      this.notifyState();
    }
  }

  /**
   * 推进看门狗（2026-11-02审计B1）：现有 startWatchdog 只覆盖 doSpeak→onStart 的空窗，
   * 而 14 号事故实锤的失效形态是「onStart 之后死寂」——那一刻它已经撤防了。
   * 这里补的正是"已经开始读、却再也不推进"这一段：按本段字数算时长预算，超了才升级。
   */
  /** 重建后的引擎就绪等待（Promise 包装 setTimeout，不阻塞 UI 线程） */
  private delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => { setTimeout(() => { resolve(); }, ms); });
  }

  private armProgressWatchdog(): void {
    if (this.progressTimerId !== -1) { return; }
    this.progressTimerId = setInterval(() => { this.checkProgress(); }, PROGRESS_CHECK_MS) as number;
  }

  private disarmProgressWatchdog(): void {
    if (this.progressTimerId !== -1) { clearInterval(this.progressTimerId); this.progressTimerId = -1; }
  }

  /** 时长预算 = 字数 × 每字毫秒 ÷ 语速 × 2（安全系数）；下限 60s，保证慢速/长段不被误杀 */
  private progressBudgetMs(): number {
    return progressBudgetMsPure(this.lastChunkChars, this.speed);
  }

  private checkProgress(): void {
    if (this.rebuilding || !this.isListening || this.machineState !== TtsState.SPEAKING) { return; }
    if (this.lastChunkStartTs <= 0) { return; } // 还没 onStart：这一段归 startWatchdog 管
    const elapsed: number = Date.now() - this.lastChunkStartTs;
    const budget: number = this.progressBudgetMs();
    if (elapsed <= budget) { return; }
    this.progressEscalation++;
    FileLogger.getInstance().logCritical(TAG,
      `[progressWatchdog] no advance in ${elapsed}ms (budget=${Math.round(budget)}ms) chunk=${this.targetChunk}/${this.chunks.length} esc=${this.progressEscalation}`);
    if (this.progressEscalation === 1) {
      this.lastChunkStartTs = 0; // 重读会重新 onStart，起算点重来
      this.rereadCurrentChunk();
      return;
    }
    if (this.progressEscalation === 2) {
      this.lastChunkStartTs = 0;
      this.recreateForStall();
      return;
    }
    // 三级仍不推进：放弃自动恢复，交给上层收尾（绝不留"系统在播/用户无声"的假活）
    FileLogger.getInstance().logCritical(TAG, `[progressWatchdog] give up auto recovery chunk=${this.targetChunk}/${this.chunks.length}`);
    this.pause();
    if (this.abortCallback) { this.abortCallback('朗读长时间无推进'); }
  }

  private async recreateForStall(): Promise<void> {
    if (this.rebuilding) { return; }
    const r: string = await this.rebuildThenReread('progressWatchdog', false);
    if (r === 'failed') {
      this.pause();
      if (this.abortCallback) { this.abortCallback('引擎重建失败'); }
    }
  }

  getSpeed(): number { return this.speed; }
  getCurrentChunk(): number { return Math.max(0, this.targetChunk); }
  getTotalChunks(): number { return this.chunks.length; }
  isEngineReady(): boolean { return this.engine !== null; }
  hasContent(): boolean { return this.chunks.length > 0; }
  isCurrentlyListening(): boolean { return this.isListening; }

  clear(): void {
    if (this.chunks.length === 0 && this.targetChunk === 0 && !this.isListening && this.requestId === '' && this.machineState === TtsState.IDLE) return;
    FileLogger.getInstance().log(TAG, `[clear] chunks=${this.chunks.length} targetChunk=${this.targetChunk} isListening=${this.isListening} state=${this.machineState}`);
    const from: TtsState = this.machineState;
    this.disarmStartWatchdog();
    this.disarmProgressWatchdog();
    this.rebuildCount = 0;
    this.isWatchdogReread = false;
    this.progressEscalation = 0;
    this.errorRetryCount = 0;
    this.pendingAction = null;
    this.pendingActionName = '';
    this.pendingText = '';
    this.pendingStartChunk = 0;
    this.chunks = []; this.chunkParaMap = []; this.nextChunks = []; this.nextChunkParaMap = [];
    this.nextChunksToken = '';
    this.targetChunk = 0; this.isListening = false;
    this.requestId = '';
    this.lastChunkStartTs = 0;
    // 2026-11-02审计A2：clear 不再硬切 IDLE——STOPPING 的300ms余波窗口必须保留。
    // 否则 pause()+clear()+speak() 会在几毫秒内建立新 SPEAKING，旧请求迟到的 onComplete
    // 被当成新请求读完 → 新页第1段被跳过，或旧 onStop 判 replay 让第1段读两遍（审计B1）。
    if (from === TtsState.STOPPING) {
      FileLogger.getInstance().logCritical(TAG, `[STATE] clear during STOPPING → keep settle window (data cleared, pending neutralized)`);
      return;
    }
    if (from === TtsState.SPEAKING && this.engine) {
      // 裸调（调用方没先 pause）：走停稳协议把引擎停掉，settle 时 pendingAction 为空不会误读已清空的 chunks
      this.requestStopThen(null, 'clear');
      return;
    }
    this.cancelStopSettleTimer();
    this.machineState = TtsState.IDLE;
    FileLogger.getInstance().logCritical(TAG, `[STATE] clear → IDLE`);
  }

  shutdown(): void {
    FileLogger.getInstance().logCritical(TAG, 'shutdown: engine shutting down');
    this.cancelStopSettleTimer();
    this.disarmStartWatchdog();
    this.disarmProgressWatchdog();
    this.lastChunkStartTs = 0;
    this.pendingAction = null;
    this.pendingActionName = '';
    if (this.engine) {
      try { this.engine.shutdown(); } catch (e) { hilog.error(DOMAIN, TAG, 'shutdown failed: %s', String(e)); }
      this.engine = null;
      FileLogger.getInstance().log(TAG, 'shutdown: system engine shut down');
    }
    this.isListening = false; this.chunks = [];
    this.targetChunk = 0; this.chunkParaMap = [];
    this.nextChunks = []; this.nextChunkParaMap = [];
    this.requestId = '';
    this.machineState = TtsState.IDLE;
  }
}