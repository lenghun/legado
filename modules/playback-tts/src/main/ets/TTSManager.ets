import { textToSpeech } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from '@audiobook/shared-infra';
import { splitTextIntoChunks, getParagraphIdx, buildSpeakParams, MIN_CHUNK_CHARS } from '@audiobook/playback-core';
import { TTSState, TTSStateCallback } from '@audiobook/playback-core';
import { FileLogger } from '@audiobook/shared-infra';
import { TtsState, shouldEnterStopping, TtsMachine } from '@audiobook/playback-core';
import { TTSWatchdog, TTSWatchdogHost } from './TTSWatchdog';
import { createSystemEngine as createEngineViaKit } from './TTSEngineFactory';
import { TTSPreloadBuffer, PreloadTake } from '@audiobook/playback-core';
import { TimerRegistry } from '@audiobook/shared-infra';
import { TtsRecovery, TtsRecoveryHost } from './TtsRecovery';
import { PcmInterruptPort } from './PcmAudioRenderer';
import { TtsPcmController, TtsPcmHost } from './TtsPcmController';
import { TtsListenerBinder, TtsListenerBinderHost } from './TtsListenerBinder';

export { TTSState, TTSStateCallback } from '@audiobook/playback-core';
export { TtsState as TtsMachineState } from '@audiobook/playback-core';

const TAG = 'TTSManager';
const DOMAIN = 0x9902;
const MAX_CHUNK_LENGTH = 8000;
/** 章节长度达到该值才启用短段合并：小文本保持逐段切，避免改变既有 chunk 契约 */
const MIN_MERGE_TEXT_CHARS = 300;
const SPEED_KEY = 'tts_speed';
const STOP_SETTLE_MS = 300;
// 重建引擎后到下发 speak 的等待：新建的在线引擎立刻喂文本会被回一条极短的"完成"
// （2026-11-05 真机实测：87 字 495ms 报完成 → 跳段），先让它就绪。
const REBUILD_SETTLE_MS = 200;
const START_WATCHDOG_MS = 4000; // doSpeak→onStart正常<200ms，4秒=30倍余量（_briefs/14）
const PROGRESS_CHECK_MS = 5000; // 推进看门狗巡检周期
const MAX_ERROR_RETRY = 2;
/** 退后台是否主动销毁重建引擎：false=保持播放，回前台只补续读；真哑由两级看门狗兜底。 */
const BG_PROACTIVE_REBUILD = false;
 // 单段合成失败重试上限（错误≠读完）

/** TTS 编排：停走 requestStopThen，陈旧 reqId 丢弃，恢复统一走 TtsRecovery。 */export class TTSManager implements TTSWatchdogHost, TtsRecoveryHost, TtsPcmHost, TtsListenerBinderHost {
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
  private preload: TTSPreloadBuffer = new TTSPreloadBuffer();
    private machine: TtsMachine = new TtsMachine();
  private watchdog: TTSWatchdog;
  private recovery: TtsRecovery;
  private settleTimers: TimerRegistry = new TimerRegistry();
  // startWatchdog: 引擎哑死守护（2026-10-26事故, _briefs/14_tts_rebuild.md）
  private startWatchdogMs: number = START_WATCHDOG_MS; // 测试可覆写缩短
  private rebuilding: boolean = false;     // 引擎重建窗口标志（隔离旧引擎余波回调）
  private isWatchdogReread: boolean = false; // watchdog重读标记（其doSpeak不重置重建预算）
  private errorRetryCount: number = 0; // 当前段合成错误已重试次数
  private abortCallback: ((reason: string) => void) | null = null; // 自动恢复放弃时通知上层收尾
  /** 当前段的自渲染播放器（null = 这段走系统播放）。onComplete 是否推进由它是否存在决定 */
  private pcm: TtsPcmController;

  private constructor() {
    this.watchdog = new TTSWatchdog(this);
    this.recovery = new TtsRecovery(this);
    this.pcm = new TtsPcmController(this);
  }

  static getInstance(): TTSManager {
    if (!TTSManager.instance) { TTSManager.instance = new TTSManager(); }
    return TTSManager.instance;
  }

  onStateChange(callback: TTSStateCallback): void { this.stateCallback = callback; }
  onChapterComplete(callback: () => void): void { this.chapterCompleteCallback = callback; }

  /** 自动恢复放弃时通知上层收尾，避免通知栏停在"播放中"但实际无声。 */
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
  getMachineState(): TtsState { return this.machine.getState(); }

  get stopSettleTimerId(): number { return this.settleTimers.has('settle') ? 1 : -1; }
  get startWatchdogTimerId(): number { return this.watchdog.isStartArmed() ? 1 : -1; }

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
    return createEngineViaKit();
  }

  async recreateEngine(): Promise<void> {
    if (this.engine) { try { this.engine.shutdown(); } catch (e) { hilog.warn(DOMAIN, TAG, '[recreateEngine] shutdown: %s', (e as Error).message); } this.engine = null; }
    FileLogger.getInstance().log(TAG, '[recreateEngine] old engine shut down, re-initializing');
    await this.init();
  }

  
  /** 停+（可选）读的统一入口：STOPPING 吸收余波，停稳后执行 action；IDLE 直接执行。 */
  private requestStopThen(action: (() => void) | null, name: string): void {
    this.stopPcmPlayer();
    const decision = shouldEnterStopping(this.machine.getState(), this.engine !== null);
    if (!decision.needStopPhase) {
      FileLogger.getInstance().logCritical(TAG,
        `[requestStopThen] ${decision.reason} → run action '${name}' immediately (state=${this.machine.getState()})`);
      if (action) { action(); }
      return;
    }
    // 进入/重启STOPPING余波窗口
    this.settleTimers.cancel('settle');
    const from: TtsState = this.machine.getState();
    this.machine.beginStop(action, name);
    if (this.engine) {
      try { this.engine.stop(); } catch (e) {
        hilog.warn(DOMAIN, TAG, 'engine.stop failed: %s', String(e));
        FileLogger.getInstance().logCritical(TAG, `[requestStopThen] engine.stop FAILED: ${String(e)}`);
      }
    }
    this.settleTimers.after('settle', STOP_SETTLE_MS, (): void => {
      FileLogger.getInstance().logCritical(TAG, `[SETTLE] timeout ${STOP_SETTLE_MS}ms (onStop never came) → settle`);
      this.settleFromStopping('TIMEOUT');
    });
    FileLogger.getInstance().logCritical(TAG,
      `[STATE] ${from}→STOPPING (pending=${name || 'null'}) ${decision.reason} + settleTimer(${STOP_SETTLE_MS}ms)`);
  }

  /** 停稳：余波窗口结束，清 timer 后执行 pendingAction；无 action 则归位 IDLE。 */
  private settleFromStopping(trigger: string): void {
    if (this.machine.getState() !== TtsState.STOPPING) {
      FileLogger.getInstance().logCritical(TAG, `[SETTLE] ignored (state=${this.machine.getState()}, trigger=${trigger})`);
      return;
    }
    this.settleTimers.cancel('settle');
    const pending = this.machine.takePending();
    const action = pending.action;
    const name = pending.name;
    FileLogger.getInstance().logCritical(TAG, `[SETTLE] trigger=${trigger} → run pendingAction '${name || 'null'}'`);
    // 先归位IDLE；action里的doSpeak会转SPEAKING
    if (action) { action(); }
    if (this.machine.getState() === TtsState.IDLE) {
      FileLogger.getInstance().logCritical(TAG, `[STATE] STOPPING→IDLE (settled, no speak)`);
    } else {
      FileLogger.getInstance().logCritical(TAG, `[STATE] STOPPING→${this.machine.getState()} (settled → '${name}')`);
    }
  }

  
  /** speak：先停稳旧请求，再读新文本的 startChunk 段。 */
  speak(text: string, startChunk: number = 0): void {
    if (!this.engine) {
      this.pendingText = text; this.pendingStartChunk = startChunk; return;
    }
    // 真实章节（>=300 字）把连续短段落攒到 MIN_CHUNK_CHARS：对白碎片不再各自重建一次合成请求；
    // 小文本/测试夹具保持逐段切，避免改变既有 chunk 契约。
    const mergeMin = text.length >= MIN_MERGE_TEXT_CHARS ? MIN_CHUNK_CHARS : 0;
    const r = splitTextIntoChunks(text, MAX_CHUNK_LENGTH, mergeMin);
    this.chunks = r.chunks;
    this.chunkParaMap = r.chunkParaMap;
    // 2026-11-02审计A4：预读队列属于"下一页"，新朗读开始时必须作废，否则页末会消费陈旧页
    this.preload.clear();
    this.targetChunk = (startChunk > 0 && startChunk < this.chunks.length) ? startChunk : 0;
    this.isListening = true;
    this.watchdog.onAdvance(); this.errorRetryCount = 0;
    FileLogger.getInstance().log(TAG, `[speak] isListening=true targetChunk=${this.targetChunk} chunks=${this.chunks.length} len=${text.length}`);
    this.notifyState();
    this.requestStopThen((): void => { this.speakTargetChunk(); }, `speak@${this.targetChunk}`);
  }

  preloadNextChunks(text: string): void {
    this.preload.load(text, '', MAX_CHUNK_LENGTH);
  }

  /** 带归属令牌的预读：token=「章:页」，消费时校验（2026-11-02审计A4） */
  preloadNextChunksWithToken(text: string, token: string): void {
    this.preload.load(text, token, MAX_CHUNK_LENGTH);
  }

  /** 作废预读队列（字号提交/页边界变化后调用，防消费旧版式的下一页） */
  clearPreload(): void {
    this.preload.clear();
  }

  /**
   * speakPreloaded: 读预加载的下一页。走停稳协议——先把当前页停稳再读，吸收余波。
   */
  speakPreloaded(): boolean {
    return this.speakPreloadedWithToken('');
  }

  /** 带令牌消费预读队列：token不匹配→拒绝消费并清队列，交回上层走speakChapter读当前页（审计A4） */
  speakPreloadedWithToken(token: string): boolean {
    const taken: PreloadTake = this.preload.take(token);
    if (taken.status === 'empty') { return false; }
    if (taken.status === 'mismatch') {
      FileLogger.getInstance().logCritical(TAG,
        `[speakPreloaded] token mismatch (want=${token}) → reject & clear`);
      return false;
    }
    this.chunks = taken.chunks; this.chunkParaMap = taken.chunkParaMap;
    this.targetChunk = 0; this.isListening = true;
    this.watchdog.onAdvance(); this.errorRetryCount = 0;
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
      this.machine.markIdle();
      this.notifyState(); return;
    }
    if (this.targetChunk >= this.chunks.length) {
      this.isListening = false;
      this.machine.markIdle();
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
      this.machine.markIdle();
      this.notifyState(); return;
    }
    this.requestId = Date.now().toString() + '-' + this.targetChunk;
    const params = buildSpeakParams(this.speed, 0.8, 1.0, this.requestId);
    this.startPcmPlayer(this.requestId);
    this.machine.markSpeaking();
    this.watchdog.markChunk(this.chunks[this.targetChunk].length);
     // 起算点等onStart（doSpeak→onStart由startWatchdog兜底）
    try {
      this.engine.speak(this.chunks[this.targetChunk], params);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'engine.speak failed: %s', String(e));
      this.stopPcmPlayer();
      this.isListening = false; this.machine.markIdle(); this.notifyState();
    }
    FileLogger.getInstance().log(TAG, `[doSpeak] targetChunk=${this.targetChunk}/${this.chunks.length} reqId=${this.requestId}`);
    if (!isReread) { this.watchdog.resetRebuildBudget(); } // 新朗读请求 → 重置"每段只重建1次"预算（watchdog重读不重置）
    this.watchdog.armStart(this.startWatchdogMs); // 哑死守护：N秒无onStart → recreateEngine重读（覆盖所有doSpeak入口）
    this.watchdog.armProgress(PROGRESS_CHECK_MS); // 推进看门狗：onStart后长时间不推进 → 重读/重建/收尾
  }

  /**
   * 自渲染：每段一个 PcmAudioRenderer。它的完成回调只在这段「合成完成 + PCM 队列耗尽」时触发，
   * 而且要求 reqId 仍是当前段——防止用户已翻页/换段后，旧段的收尾把新段再推进一次。
   */
  /** 由 AVSessionManager 注入真实中断端口（避免在 PcmAudioRenderer 里反向 import AudioInterruptHandler） */
  setPcmInterruptPort(port: PcmInterruptPort): void { this.pcm.setInterruptPort(port); }

  private startPcmPlayer(reqId: string): void { this.pcm.start(reqId); }

  /** onStart 到达：用引擎返回的真实采样率启动自渲染；onData 若先到则先排队。 */
  startPcmRenderer(sampleRate: number): void { this.pcm.startRenderer(sampleRate); }

  /** 停当前段的自渲染（打断/换段/清空都要走这里，不能只停引擎） */
  private stopPcmPlayer(drainFirst: boolean = false): void { this.pcm.stop(drainFirst); }

  /** TtsPcmHost：PCM 完成必须仍属于当前请求才允许推进 */
  isCurrentRequest(reqId: string): boolean { return this.requestId === reqId; }

  onPlaybackFinished(_reqId: string): void { this.onChunkComplete(); }

  onRendererRetry(): void {
    this.requestStopThen((): void => { this.speakTargetChunk(); }, 'pcmRendererRetry');
  }

  onRendererGiveUp(): void {
    this.isListening = false;
    this.machine.markIdle();
    this.notifyState();
    if (this.abortCallback) { this.abortCallback('音频播放器启动失败'); }
  }

  /** 一段真读完：清重试/看门狗，再 targetChunk++。流不在这里停，下一段直接续写（段间无缝）。 */
  onChunkComplete(): void {
    FileLogger.getInstance().log(TAG, `[onChunkComplete] targetChunk=${this.targetChunk}/${this.chunks.length} isListening=${this.isListening}`);
    this.pcm.resetRetries();
    this.errorRetryCount = 0; // 真推进了 → 错误重试预算与看门狗阶梯都清零
    this.watchdog.onAdvance();
    this.targetChunk++;
    if (this.isListening && this.targetChunk < this.chunks.length) {
      this.speakTargetChunk(); return;
    }
    if (this.targetChunk >= this.chunks.length) {
      this.isListening = false;
      this.machine.markIdle();
      this.notifyState();
      // 整章收尾：先 drain 再停，避免削掉最后 ~400ms 尾音
      this.stopPcmPlayer(true);
      if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
    }
  }

  /** 日志取证：本段实际时长 vs 字数预期，不参与推进决策。 */
  private buildProgressLine(reqId: string): string {
    return TtsListenerBinder.buildProgressLine(this, reqId);
  }

  private createListener(): textToSpeech.SpeakListener {
    return TtsListenerBinder.create(this);
  }

  /** 合成失败：重试 ≤ MAX_ERROR_RETRY 次；超限则暂停并上报（错误 ≠ 读完，绝不静默跳段） */
  handleSynthError(reqId: string, code: number): void {
    TtsListenerBinder.handleSynthError(this, reqId, code);
  }

  /** 用户暂停：isListening=false + 停稳协议纯停，余波不再推进。 */
  pause(): void {
    const stack = new Error().stack || '';
    const caller = stack.split('\n').slice(1, 4).map((s: string) => s.trim()).join(' | ');
    FileLogger.getInstance().logCritical(TAG, `pause CALLED FROM: ${caller} isListening=${this.isListening} state=${this.machine.getState()}`);
    this.isListening = false;
    this.watchdog.disarmStart(); // 用户不想听了 → 撤除哑死守护（无僵尸定时器）
    this.watchdog.disarmProgress(); // 同理：暂停后不再判推进
    this.notifyState();
    this.requestStopThen(null, 'pause');
    FileLogger.getInstance().log(TAG, `[pause] isListening=false`);
  }

  /** 只停不暂停：翻页/跨章前用，保留 isListening 供后续 pendingAction 继续。 */
  stopOnly(): void {
    FileLogger.getInstance().log(TAG, `[stopOnly] isListening=${this.isListening} state=${this.machine.getState()} targetChunk=${this.targetChunk}`);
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
    this.preload.clear();
    this.targetChunk = 0;
    this.isListening = true;
    this.watchdog.onAdvance(); this.errorRetryCount = 0;
    this.notifyState();
    FileLogger.getInstance().log(TAG, `[flipToPage] chunks=${this.chunks.length} state=${this.machine.getState()} → settle protocol → read chunk 0 once`);
    this.requestStopThen((): void => { this.speakTargetChunk(); }, 'flipToPage@0');
  }

  /** 从 targetChunk 继续读（AVSession/中断恢复），仍走停稳协议。 */
  resume(): void {
    if (this.targetChunk < 0) { this.targetChunk = 0; }
    if (!this.engine || this.targetChunk >= this.chunks.length) {
      // 2026-11-02审计A8：早退前绝不能留 isListening=true 的假播态（否则播控显示播放、实际无声无调度）
      this.isListening = false;
      this.machine.markIdle();
      this.notifyState();
      FileLogger.getInstance().logCritical(TAG, `[resume] nothing to read (engine=${this.engine ? 'ok' : 'null'} chunk=${this.targetChunk}/${this.chunks.length}) → stay paused`);
      return;
    }
    this.isListening = true;
    this.notifyState();
    FileLogger.getInstance().log(TAG, `[resume] isListening=true targetChunk=${this.targetChunk} state=${this.machine.getState()}`);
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

  /** 停稳后重读当前段（推进看门狗一级恢复）。 */
  rereadCurrentChunk(): void {
    FileLogger.getInstance().logCritical(TAG, `[rereadCurrentChunk] state=${this.machine.getState()} targetChunk=${this.targetChunk}`);
    this.requestStopThen((): void => { this.speakTargetChunk(); }, `reread@${this.targetChunk}`);
  }

  /** 三条恢复路径共用：退后台 / 引擎哑死 / 推进看门狗二级。 */
  private async rebuildThenReread(reason: string, keepWatchdogReread: boolean): Promise<string> {
    return this.recovery.rebuildThenReread(reason, keepWatchdogReread);
  }

  /** 回前台：不重建；仅当"应该在播但没在播"时补一次续读（引擎真哑由看门狗兜底） */
  onAppForeground(): void {
    this.recovery.onAppForeground();
  }

  async onAppBackground(): Promise<void> {
    this.watchdog.disarmStart(); // 撤掉旧引擎 speak 挂着的哑死定时器；重读时会重新武装
    return this.recovery.onAppBackground();
  }

  /** startWatchdog 覆盖 doSpeak→onStart 空窗；推进看门狗覆盖 onStart 后死寂。 */
  /** 时长预算 = 字数 × 每字毫秒 ÷ 语速 × 2（安全系数）；下限 60s，保证慢速/长段不被误杀 */
  private async recreateForStall(): Promise<void> {
    return this.recovery.recreateForStall();
  }

  isRebuildingNow(): boolean { return this.rebuilding; }

  onStartTimeout(): void {
    this.recovery.onStartTimeout();
  }

  onStartGiveUp(): void {
    this.recovery.onStartGiveUp();
  }

  onProgressStall(escalation: number): void {
    this.recovery.onProgressStall(escalation);
  }

  onProgressGiveUp(): void {
    this.recovery.onProgressGiveUp();
  }

  /** TtsRecoveryHost：把恢复编排需要的状态读写暴露给 TtsRecovery，避免它反向摸 Manager 字段 */
  getRequestIdValue(): string { return this.requestId; }
  setRequestIdValue(v: string): void { this.requestId = v; }
  setListening(v: boolean): void { this.isListening = v; }
  setRebuilding(v: boolean): void { this.rebuilding = v; }
  isWatchdogRereadNow(): boolean { return this.isWatchdogReread; }
  setWatchdogReread(v: boolean): void { this.isWatchdogReread = v; }
  getRebuildSettleMs(): number { return this.rebuildSettleMs; }
  getBgProactiveRebuild(): boolean { return this.bgProactiveRebuild; }
  getBgSuspended(): boolean { return this.bgSuspended; }
  setBgSuspended(v: boolean): void { this.bgSuspended = v; }
  markIdle(): void { this.machine.markIdle(); }
  abort(reason: string): void { if (this.abortCallback) { this.abortCallback(reason); } }

  /** TtsListenerBinderHost：回调装配与合成错误处理仍通过统一停稳/PCM 入口执行 */
  elapsedMs(): number { return this.watchdog.elapsedMs(); }
  markStart(): void { this.watchdog.markStart(); }
  currentChunkText(): string {
    return (this.targetChunk >= 0 && this.targetChunk < this.chunks.length) ? this.chunks[this.targetChunk] : '';
  }
  stopThenReplay(): void {
    this.requestStopThen((): void => { this.speakTargetChunk(); }, `replay@${this.targetChunk}`);
  }
  settleStopping(trigger: string): void { this.settleFromStopping(trigger); }
  pushPcmData(data: ArrayBuffer): void { this.pcm.pushData(data); }
  markPcmSynthesisComplete(): void { this.pcm.markSynthesisComplete(); }
  retryThenSpeak(): void {
    this.requestStopThen((): void => { this.speakTargetChunk(); }, `onErrorRetry@${this.targetChunk}`);
  }
  getErrorRetryCount(): number { return this.errorRetryCount; }
  setErrorRetryCount(v: number): void { this.errorRetryCount = v; }

  getSpeed(): number { return this.speed; }
  getCurrentChunk(): number { return Math.max(0, this.targetChunk); }
  getTotalChunks(): number { return this.chunks.length; }
  isEngineReady(): boolean { return this.engine !== null; }
  hasContent(): boolean { return this.chunks.length > 0; }
  isCurrentlyListening(): boolean { return this.isListening; }

  clear(): void {
    if (this.chunks.length === 0 && this.targetChunk === 0 && !this.isListening && this.requestId === '' && this.machine.getState() === TtsState.IDLE) return;
    FileLogger.getInstance().log(TAG, `[clear] chunks=${this.chunks.length} targetChunk=${this.targetChunk} isListening=${this.isListening} state=${this.machine.getState()}`);
    this.stopPcmPlayer();
    const from: TtsState = this.machine.getState();
    this.watchdog.disarmStart();
    this.watchdog.disarmProgress();
    this.watchdog.resetRebuildBudget();
    this.isWatchdogReread = false;
    this.watchdog.onAdvance();
    this.errorRetryCount = 0;
    // clear 保留 STOPPING 窗口，但必须清空 pending，避免停稳后误读已清空的数据
    this.machine.neutralizePending();
    this.pendingText = '';
    this.pendingStartChunk = 0;
    this.chunks = []; this.chunkParaMap = []; this.preload.clear();
    this.targetChunk = 0; this.isListening = false;
    this.requestId = '';
    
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
    this.settleTimers.cancel('settle');
    this.machine.markIdle();
    FileLogger.getInstance().logCritical(TAG, `[STATE] clear → IDLE`);
  }

  shutdown(): void {
    FileLogger.getInstance().logCritical(TAG, 'shutdown: engine shutting down');
    this.stopPcmPlayer();
    this.settleTimers.cancel('settle');
    this.watchdog.disarmStart();
    this.watchdog.disarmProgress();
    
    if (this.engine) {
      try { this.engine.shutdown(); } catch (e) { hilog.error(DOMAIN, TAG, 'shutdown failed: %s', String(e)); }
      this.engine = null;
      FileLogger.getInstance().log(TAG, 'shutdown: system engine shut down');
    }
    this.isListening = false; this.chunks = [];
    this.targetChunk = 0; this.chunkParaMap = [];
    this.preload.clear();
    this.requestId = '';
    this.machine.reset();
  }
}
