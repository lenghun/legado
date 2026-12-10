import { textToSpeech } from '@kit.CoreSpeechKit';
import { TtsOnlineBridge, OnlineHostAdapter } from './TtsOnlineBridge';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from '@audiobook/shared-infra';
import { splitTextIntoChunks, mergeMinForText, getParagraphIdx, buildSpeakParams, MAX_CHUNK_LENGTH, START_WATCHDOG_MS, STOP_SETTLE_MS, PCM_REUSE_STREAM } from '@audiobook/playback-core';
import { prefetchTexts, SpeechUnitPlan, planFromText, onlineStartWatchdogMs } from '@audiobook/playback-core';
import { OnlineTtsConfig } from '@audiobook/playback-core';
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
import { InterruptHintKind } from '@audiobook/playback-core';
import { TtsInterruptHost, TtsInterruptResume } from './TtsInterruptResume';
import { TtsNetworkWait, TtsNetworkWaitHost } from './TtsNetworkWait';

export { TTSState, TTSStateCallback } from '@audiobook/playback-core';
export { TtsState as TtsMachineState } from '@audiobook/playback-core';

const TAG = 'TTSManager';
const DOMAIN = 0x9902;
const SPEED_KEY = 'tts_speed';
// 重建后到下发的等待：新建引擎立刻喂文本会回一条极短的"完成"（87 字 495ms 报完成 → 跳段）。
const REBUILD_SETTLE_MS = 200;
const PROGRESS_CHECK_MS = 5000; // 推进看门狗巡检周期
/**
 * 等网期间起播看门狗的复查间隔：这一段只是「还没发出去」，不是没出声。不区分的话，每次退避
 * 空档都会被判一次哑死，多打一次请求、还把退避越推越长（真机 2026-12-10：21 秒的等待被看门狗
 * 打断成「retry 6 in 21000ms」再叠一轮）。
 */
const NET_WAIT_RECHECK_MS = 15000;
/** 退后台是否主动销毁重建引擎：false=保持播放，回前台只补续读；真哑由两级看门狗兜底。 */
const BG_PROACTIVE_REBUILD = false;

/** 系统中断导致的暂停/恢复要同步通知栏；用户自己的播控由 UI 负责，不在这里重复写。 */
export interface TtsPlaybackStatePort {
  onPlaybackState(playing: boolean): void;
}

/** TTS 编排：停走 requestStopThen，陈旧 reqId 丢弃，恢复统一走 TtsRecovery。 */
export class TTSManager implements TTSWatchdogHost, TtsRecoveryHost, TtsPcmHost, TtsListenerBinderHost, TtsInterruptHost, TtsNetworkWaitHost {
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
  /** 暂停过：下一次开口前必须整链重置（用户/播控/中断/后台/看门狗放弃，一视同仁）。 */
  private needsFreshStart: boolean = false;
  /** 测试可覆写：退后台是否主动重建引擎（生产默认 BG_PROACTIVE_REBUILD） */
  private bgProactiveRebuild: boolean = BG_PROACTIVE_REBUILD;
  /** init 单飞（D7）：并发的 createEngine 只会有一个真正执行 */
  private initPromise: Promise<void> | null = null;
  private pendingText: string = '';
  /** 引擎未就绪时暂存的段落单元（取消切段后不能再靠 pendingText 重切，否则单元语义丢失）。 */
  private pendingPlan: SpeechUnitPlan | null = null;
  private pendingStartChunk: number = 0;
  private preload: TTSPreloadBuffer = new TTSPreloadBuffer();
    private machine: TtsMachine = new TtsMachine();
  private watchdog: TTSWatchdog;
  private recovery: TtsRecovery;
  private settleTimers: TimerRegistry = new TimerRegistry();
  private startWatchdogMs: number = START_WATCHDOG_MS; // 测试可覆写缩短
  private rebuilding: boolean = false;     // 引擎重建窗口标志（隔离旧引擎余波回调）
  private isWatchdogReread: boolean = false; // watchdog重读标记（其doSpeak不重置重建预算）
  private errorRetryCount: number = 0; // 当前段合成错误已重试次数
  private abortCallback: ((reason: string) => void) | null = null; // 自动恢复放弃时通知上层收尾
  /** 当前段的自渲染播放器（null = 这段走系统播放）。onComplete 是否推进由它是否存在决定 */
  private pcm: TtsPcmController;
  /** 在线语音通道（用户自定义服务地址）；isActive() 时全部跳过系统引擎与 PCM 通道。 */
  private online: TtsOnlineBridge = new TtsOnlineBridge();
  private interrupt: TtsInterruptResume;
  /** 切网/断网时等网络恢复再续读（网络类错误不判死；网络回来立刻重发同一段）。 */
  private netWait: TtsNetworkWait;
  private playbackStatePort: TtsPlaybackStatePort | null = null;

  private constructor() {
    this.watchdog = new TTSWatchdog(this, (): number => this.startExtensionMs());
    this.recovery = new TtsRecovery(this);
    this.pcm = new TtsPcmController(this);
    this.interrupt = new TtsInterruptResume(this);
    this.netWait = new TtsNetworkWait(this);
    this.netWait.startMonitor();
  }

  /** 起播看门狗要求顺延的毫秒数；返回 -1 表示当前段既没在合成、也没在等网，可以判哑死。 */
  private startExtensionMs(): number {
    if (this.netWait.isWaiting()) { return NET_WAIT_RECHECK_MS; }
    return this.online.startExtensionMs(this.requestId, this.currentChunkText().length);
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

  /** AVSessionManager 注入：系统中断引发的暂停/自动续读要同步通知栏播放态。 */
  setPlaybackStatePort(port: TtsPlaybackStatePort): void { this.playbackStatePort = port; }

  notifyPlaybackState(playing: boolean): void {
    if (this.playbackStatePort) { this.playbackStatePort.onPlaybackState(playing); }
  }

  /** 系统音频焦点中断的统一入口（由 AudioInterruptHandler 转发）。 */
  handleSystemInterrupt(hint: InterruptHintKind): void { this.interrupt.handle(hint); }

  /** TtsInterruptHost：系统中断的暂停也保留「下次全量重置」标记。 */
  pauseBySystem(): void { this.pauseInternal('system'); }

  markNeedsFreshStart(): void { this.needsFreshStart = true; }

  /** 获取当前状态机状态（测试/日志用） */
  getMachineState(): TtsState { return this.machine.getState(); }

  get stopSettleTimerId(): number { return this.settleTimers.has('settle') ? 1 : -1; }
  get startWatchdogTimerId(): number { return this.watchdog.isStartArmed() ? 1 : -1; }

  async init(): Promise<void> {
    // D7：并发调用方都在 engine==null 时进入会各建一个引擎（后者覆盖前者，前者永不 shutdown），用单飞收敛。
    if (this.engine || this.online.isActive()) { return; }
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
    this.wireOnline();
    if (this.online.load()) {
      // 在线语音：不建系统引擎。没有"引擎哑死"这种故障，网络失败会明确回调 onError。
      FileLogger.getInstance().log(TAG, `[init] online tts active (skip system engine) voice=${this.online.getConfig().voice}`);
      this.flushPending();
      return;
    }
    if (this.engine) { return; }
    try {
      this.engine = await this.createSystemEngine();
      this.engine.setListener(this.createListener());
      FileLogger.getInstance().log(TAG, '[init] system engine created (v2.0.5 3-state machine + settle protocol)');
      this.flushPending();
    } catch (e) { const err = e as BusinessError; hilog.error(DOMAIN, TAG, '[init] FAILED: %s', err.message); throw new Error(err.message); }
  }

  private flushPending(): void {
    const plan = this.pendingPlan;
    const c = this.pendingStartChunk;
    this.pendingPlan = null;
    if (plan !== null) {
      this.pendingStartChunk = 0;
      this.pendingText = '';
      this.speakUnits(plan, c);
      return;
    }
    if (this.pendingText) {
      const t = this.pendingText;
      this.pendingText = ''; this.pendingStartChunk = 0;
      this.speak(t, c);
    }
  }

  private async createSystemEngine(): Promise<textToSpeech.TextToSpeechEngine> {
    return createEngineViaKit();
  }

  /** 把编排层能力注入在线桥（其余逻辑都在 TtsOnlineBridge 里，避免本类膨胀）。 */
  private wireOnline(): void {
    const h = new OnlineHostAdapter();
    h.fReqId = (): string => this.requestId;
    h.fFilesDir = (): string => FileLogger.getInstance().getFilesDirValue();
    h.fStarted = (): void => { this.markStart(); };
    h.fFinished = (reqId: string): void => { this.onChunkComplete(); };
    h.fError = (reqId: string, code: number): void => { this.handleSynthError(reqId, code); };
    h.fStop = (): void => { if (this.isCurrentlyListening()) { this.handleSystemInterrupt(InterruptHintKind.STOP); } };
    h.fPause = (): void => { this.pause(); };
    h.fRebuild = (): Promise<void> => this.rebuildSystemEngine();
    this.online.attach(h);
  }

  /** 在线模式按 200 字切段（整段返回，段太长首段等太久）；系统引擎沿用 8000。 */
  private chunkLimit(): number { return this.online.chunkLimit(MAX_CHUNK_LENGTH); }

  private async rebuildSystemEngine(): Promise<void> {
    if (this.engine) {
      try { this.engine.shutdown(); } catch (e) { hilog.warn(DOMAIN, TAG, '[rebuildSystemEngine] shutdown: %s', String(e)); }
      this.engine = null;
    }
    await this.init();
  }

  getOnlineConfig(): OnlineTtsConfig { return this.online.getConfig(); }
  isOnlineActive(): boolean { return this.online.isActive(); }

  /** 设置页保存后应用：参数变更即时生效，系统/在线模式切换由桥负责重建。 */
  async applyOnlineConfig(cfg: OnlineTtsConfig): Promise<void> {
    const active: boolean = await this.online.apply(cfg);
    FileLogger.getInstance().log(TAG, `[onlineCfg] applied enabled=${cfg.enabled} online=${active}`);
  }

  /** 面板保存：当前段不打断，旧参数缓存作废，后几段立刻用新参数重新预取。 */
  async applyOnlineConfigLive(cfg: OnlineTtsConfig): Promise<void> {
    const active: boolean = await this.online.apply(cfg);
    if (!active) { return; }
    this.reprefetchFollowing('liveCfg');
    this.notifyState();
  }

  /** 用当前参数把「本段之后」的若干段重新预热（含预读队列里的下一页首段，翻页也不再等合成）。 */
  private reprefetchFollowing(reason: string): void {
    const depth: number = this.online.prefetchDepth();
    if (!this.online.isActive() || depth <= 0 || this.chunks.length === 0) { return; }
    const following: string[] =
      prefetchTexts(this.chunks, Math.max(0, this.targetChunk), depth, this.preload.peek(depth));
    if (following.length === 0) { return; }
    this.online.warm(following);
    FileLogger.getInstance().log(TAG,
      `[reprefetch] ${reason} from=${this.targetChunk}/${this.chunks.length} depth=${depth} texts=${following.length}`);
  }

  /** 唯一的全量重置：暂停后继续都走这里——播放态全部归零，只保留阅读位置。 */
  async recreateEngine(): Promise<void> {
    this.pcm.stop();
    this.pcm.resetRetries();
    this.watchdog.reset();
    this.preload.clear();
    this.settleTimers.cancel('settle');
    this.machine.markIdle();
    this.requestId = '';
    this.errorRetryCount = 0;
    this.bgSuspended = false;
    this.needsFreshStart = false;
    // 在线通道只重置播放态：已合成音频与在途请求留下，恢复时同一页不必重新下两三遍。
    if (this.online.resetForResume()) { await this.init(); return; }
    this.online.dispose();
    if (this.engine) { try { this.engine.shutdown(); } catch (e) { hilog.warn(DOMAIN, TAG, '[recreateEngine] shutdown: %s', (e as Error).message); } this.engine = null; }
    FileLogger.getInstance().logCritical(TAG, '[recreateEngine] full reset done, re-initializing');
    await this.init();
  }

  /** 停+（可选）读的统一入口：STOPPING 吸收余波，停稳后执行 action；IDLE 直接执行。 */
  private requestStopThen(action: (() => void) | null, name: string): void {
    this.pcm.stop();
    // 在线通道与 PCM 通道互斥：暂停/换段/翻页都要把在线播放器一起停掉，否则旧段会继续出声。
    this.online.stop();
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
    if (!this.engine && !this.online.isActive()) {
      this.pendingPlan = null;
      this.pendingText = text; this.pendingStartChunk = startChunk; return;
    }
    // 真实章节（>=300 字）把连续短段落攒到 MIN_CHUNK_CHARS，对白碎片不再各自重建一次合成请求。
    const r = splitTextIntoChunks(text, this.chunkLimit(), mergeMinForText(text));
    this.startUnits(r.chunks, r.chunkParaMap, startChunk);
  }

  /** 主路径：buildPageSpeechUnits 还原完整自然段（跨页同段合并一次读），行号映射供高亮。 */
  speakUnits(plan: SpeechUnitPlan, startUnit: number = 0): void {
    if (plan.units.length === 0) { return; }
    if (!this.engine && !this.online.isActive()) {
      this.pendingPlan = plan; this.pendingStartChunk = startUnit; this.pendingText = '';
      return;
    }
    const map: number[][] = plan.unitLines.map((line: number): number[] => [line, line]);
    this.startUnits(plan.units, map, startUnit);
  }

  /** speak / speakUnits 的公共落点：装填 chunks → 作废旧预读 → 停稳后读第一段。 */
  private startUnits(chunks: string[], chunkParaMap: number[][], startChunk: number): void {
    this.chunks = chunks;
    this.chunkParaMap = chunkParaMap;
    // 2026-11-02审计A4：预读队列属于"下一页"，新朗读开始时必须作废，否则页末会消费陈旧页
    this.preload.clear();
    this.targetChunk = (startChunk > 0 && startChunk < this.chunks.length) ? startChunk : 0;
    this.isListening = true;
    this.watchdog.onAdvance(); this.errorRetryCount = 0;
    FileLogger.getInstance().log(TAG,
      `[speak] isListening=true targetChunk=${this.targetChunk} units=${this.chunks.length}`);
    this.notifyState();
    this.requestStopThen((): void => { this.speakTargetChunk(); }, `speak@${this.targetChunk}`);
  }

  preloadNextChunks(text: string): void {
    this.preload.load(text, '', this.chunkLimit(), mergeMinForText(text));
  }

  /** 预读下一页：用与朗读完全相同的「完整段落单元」，token 仍是「章:页」。 */
  preloadNextUnits(plan: SpeechUnitPlan, token: string): void {
    this.preload.loadPlan(plan, token);
  }

  /** 带「章:页」令牌的预读：与 speak 同一套单元规则，否则翻页缓存必然 miss（审计A4）。 */
  preloadNextChunksWithToken(text: string, token: string): void {
    this.preload.load(text, token, this.chunkLimit(), mergeMinForText(text));
  }

  /** 页末/章末预热：目标页段落只入在线缓存，不消费不推进；系统通道忽略。 */
  warmPageUnits(plan: SpeechUnitPlan): void {
    if (!this.online.isActive() || plan.units.length === 0) { return; }
    const depth: number = this.online.prefetchDepth();
    if (depth <= 0) { return; }
    const head: string[] = plan.units.slice(0, Math.min(depth, plan.units.length));
    this.online.warm(head);
    FileLogger.getInstance().log(TAG,
      `[warmPage] units=${plan.units.length} warmed=${head.length}`);
  }

  /** 作废预读队列（字号提交/页边界变化后调用，防消费旧版式的下一页） */
  clearPreload(): void {
    this.preload.clear();
  }

  /** speakPreloaded: 读预加载的下一页。走停稳协议——先把当前页停稳再读，吸收余波。 */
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
    const r = splitTextIntoChunks(text, this.chunkLimit());
    this.chunks = r.chunks; this.chunkParaMap = r.chunkParaMap; return r.chunks;
  }

  getCurrentParagraphIdx(): number { return getParagraphIdx(this.chunkParaMap, Math.max(0, this.targetChunk)); }

  /** 读 targetChunk 指向的段落；STOPPING 期间由 pendingAction 在停稳后调用。 */
  speakTargetChunk(): void {
    if (this.targetChunk < 0) { this.targetChunk = 0; } // 哨兵-1归位
    if (!this.engine && !this.online.isActive()) {
      if (this.rebuilding) {
        // 重建窗口：请求暂存，重建完成后由看门狗重读当前 targetChunk（不丢失、也不误杀 isListening）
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
    if (this.needsFreshStart) {
      // 暂停过 → 先整链重置再开口；保留章节与 targetChunk，从当前位置继续。
      this.needsFreshStart = false;
      FileLogger.getInstance().logCritical(TAG, `[freshStart] resume@${this.targetChunk} full reset before speak`);
      void this.recovery.freshStart(`freshStart@${this.targetChunk}`);
      return;
    }
    this.doSpeak();
  }

  private doSpeak(): void {
    const isReread: boolean = this.isWatchdogReread;
    this.isWatchdogReread = false; // 消费即清，防早退路径泄漏
    if (this.targetChunk < 0) { this.targetChunk = 0; } // 哨兵-1归位
    if ((!this.engine && !this.online.isActive()) || this.targetChunk >= this.chunks.length) {
      this.isListening = false;
      this.machine.markIdle();
      this.notifyState(); return;
    }
    this.requestId = Date.now().toString() + '-' + this.targetChunk;
    this.machine.markSpeaking();
    this.watchdog.markChunk(this.chunks[this.targetChunk].length);

    if (this.online.isActive()) {
      // 一段 = 一次整段请求。following = 页内后面几段 + 下一页首段（peek 不消费）。
      const depth: number = this.online.prefetchDepth();
      const following: string[] = prefetchTexts(this.chunks, this.targetChunk, depth, this.preload.peek(depth));
      // 先武装再看门狗再开口：缓存命中时 speak 会同步触发 onStarted→disarmStart，反过来会重装看门狗。
      // 单次请求可能是一整段，看门狗按字数伸缩（固定 20s 会误判长段）。
      this.watchdog.armStart(onlineStartWatchdogMs(this.chunks[this.targetChunk].length));
      this.online.speak(this.chunks, this.targetChunk, following, this.requestId);
      if (!isReread) { this.watchdog.resetRebuildBudget(); }
      return;
    }

    const engine = this.engine;
    if (!engine) {
      // 在线分支已 return；这里是系统通道，engine 为空说明刚被 shutdown，按空闲收尾。
      this.isListening = false; this.machine.markIdle(); this.notifyState(); return;
    }
    const params = buildSpeakParams(this.speed, 0.8, 1.0, this.requestId);
    this.pcm.start(this.requestId); // 起算点等 onStart（由 startWatchdog 兜底）
    try {
      engine.speak(this.chunks[this.targetChunk], params);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'engine.speak failed: %s', String(e));
      this.pcm.stop();
      this.isListening = false; this.machine.markIdle(); this.notifyState();
    }
    FileLogger.getInstance().log(TAG, `[doSpeak] targetChunk=${this.targetChunk}/${this.chunks.length} reqId=${this.requestId}`);
    if (!isReread) { this.watchdog.resetRebuildBudget(); } // 新朗读请求 → 重置"每段只重建1次"预算（watchdog重读不重置）
    this.watchdog.armStart(this.startWatchdogMs); // 哑死守护：N秒无onStart → recreateEngine重读（覆盖所有doSpeak入口）
    this.watchdog.armProgress(PROGRESS_CHECK_MS); // 推进看门狗：onStart后长时间不推进 → 重读/重建/收尾
  }

  /** 由 AVSessionManager 注入真实中断端口（避免在 PcmAudioRenderer 里反向 import AudioInterruptHandler） */
  setPcmInterruptPort(port: PcmInterruptPort): void { this.pcm.setInterruptPort(port); }

  /** onStart 到达：用引擎返回的真实采样率启动自渲染；onData 若先到则先排队。 */
  startPcmRenderer(sampleRate: number): void { this.pcm.startRenderer(sampleRate); }

  /** TtsPcmHost：PCM 完成必须仍属于当前请求才允许推进（旧段的收尾不能把新段再推一次） */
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
    // 回滚开关：关闭单流复用时退回旧的「每段停流重建」，用于真机 A/B
    if (!PCM_REUSE_STREAM) { this.pcm.stop(); }
    this.pcm.resetRetries();
    this.errorRetryCount = 0; // 真推进了 → 错误重试预算与看门狗阶梯都清零
    this.watchdog.onAdvance();
    this.targetChunk++;
    if (this.isListening && this.targetChunk < this.chunks.length) {
      // 必须通知：高亮换算与页末预读都挂在 onStateChange 上，不通知＝预读只在页首触发一次。
      this.notifyState();
      this.speakTargetChunk(); return;
    }
    if (this.targetChunk >= this.chunks.length) {
      this.isListening = false;
      this.machine.markIdle();
      this.notifyState();
      // 整章收尾：先 drain 再停，避免削掉最后 ~400ms 尾音
      this.pcm.stop(true);
      if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
    }
  }

  private createListener(): textToSpeech.SpeakListener {
    return TtsListenerBinder.create(this);
  }

  /** 合成失败：网络类错误交给「等网恢复」，其余重试 ≤ MAX_ERROR_RETRY 次后暂停上报（错误 ≠ 读完，绝不静默跳段） */
  handleSynthError(reqId: string, code: number): void {
    // 已不在朗读（暂停/清场/换章）：这是旧请求迟到的结算，照旧往下会把「重试 1/2」记在下一段头上。
    if (!this.isListening) {
      FileLogger.getInstance().log(TAG, `[onError] dropped (not listening) reqId=${reqId} code=${code}`);
      return;
    }
    if (this.online.isActive() && this.netWait.enter(code)) { return; }
    TtsListenerBinder.handleSynthError(this, reqId, code);
  }

  /** TtsNetworkWaitHost：等网期间掐掉在途请求、原段重发；超预算才暂停并告知用户。 */
  cancelInflight(reason: string): void { this.online.cancelInflight(reason); }
  retryCurrentChunk(): void {
    this.requestStopThen((): void => { this.speakTargetChunk(); }, `netRetry@${this.targetChunk}`);
  }
  onNetworkWaitGiveUp(): void { this.pause(); this.abort('网络长时间不可用，已暂停朗读'); }

  /** 用户暂停：isListening=false + 停稳协议纯停，余波不再推进。 */
  pause(): void { this.pauseInternal('user'); }
  /** 系统中断暂停也走同一套停稳与全量重置语义，但不撤销中断守卫。 */
  private pauseInternal(source: 'user' | 'system'): void {
    if (source === 'user') {
      this.interrupt.cancel();
    }
    this.netWait.leave(); // 暂停后不再按网络退避重发，避免和「继续播放」抢同一段
    const caller: string = (new Error().stack || '').split('\n').slice(1, 4).map((s: string) => s.trim()).join(' | ');
    FileLogger.getInstance().log(TAG,
      `pause(${source}) FROM: ${caller} listening=${this.isListening} state=${this.machine.getState()}`);
    this.isListening = false;
    this.needsFreshStart = true;
    this.watchdog.disarmStart(); // 暂停期间撤除哑死守护（无僵尸定时器）
    this.watchdog.disarmProgress(); // 同理：暂停后不再判推进
    this.notifyState();
    this.requestStopThen(null, `pause:${source}`);
    // 在线通道没有引擎 onStop，停稳协议不推进状态机：显式归位，否则播控仍报「播放中」，
    // 隔一会儿系统又补一条 pause 过来，用户点了继续也像是没反应。
    if (!this.engine && this.machine.getState() === TtsState.SPEAKING) { this.machine.markIdle(); this.notifyState(); }
  }

  /** 只停不暂停：翻页/跨章前用，保留 isListening 供后续 pendingAction 继续。 */
  stopOnly(): void {
    FileLogger.getInstance().log(TAG, `[stopOnly] isListening=${this.isListening} state=${this.machine.getState()} targetChunk=${this.targetChunk}`);
    this.requestStopThen(null, 'stopOnly');
  }

  /** 翻页：换新页单元 + targetChunk=0；旧页余波落在 STOPPING 窗口，停稳后只读一次首段。 */
  flipToPage(input: SpeechUnitPlan | string): void {
    // 兼容旧调用（跨章翻页直接传页文本）：纯文本按「每行一段」转单元，不再按字数切。
    const plan: SpeechUnitPlan = typeof input === 'string' ? planFromText(input) : input;
    const map: number[][] = plan.unitLines.map((line: number): number[] => [line, line]);
    this.chunks = plan.units;
    this.chunkParaMap = map;
    this.preload.clear();
    this.targetChunk = 0;
    this.isListening = true;
    this.watchdog.onAdvance(); this.errorRetryCount = 0;
    this.notifyState();
    FileLogger.getInstance().log(TAG, `[flipToPage] units=${this.chunks.length} state=${this.machine.getState()} → settle protocol → read unit 0 once`);
    this.requestStopThen((): void => { this.speakTargetChunk(); }, 'flipToPage@0');
  }

  /** 从 targetChunk 继续读（AVSession/中断恢复），仍走停稳协议。 */
  resume(): void {
    // 用户/播控主动续读：撤销系统中断守卫，避免稍后探测又抢一次。
    this.interrupt.cancel();
    if (this.targetChunk < 0) { this.targetChunk = 0; }
    if ((!this.engine && !this.online.isActive()) || this.targetChunk >= this.chunks.length) {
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
    this.online.setSpeed(this.speed); // 在线段的语速在请求里，必须同步过去才会生效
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
    this.watchdog.disarmStart();
    // 主动重建路径本身就是全量重置（recreateEngine 会清标志），无需再排一次
    if (this.isListening && !this.bgProactiveRebuild) { this.needsFreshStart = true; }
    return this.recovery.onAppBackground();
  }

  /** startWatchdog 覆盖 doSpeak→onStart 空窗；推进看门狗覆盖 onStart 后死寂。 */
  private async recreateForStall(): Promise<void> {
    return this.recovery.recreateForStall();
  }

  isRebuildingNow(): boolean { return this.rebuilding; }
  isBgSuspended(): boolean { return this.bgSuspended; }

  onStartTimeout(): void {
    // 在线模式没有可重建的本地引擎：超时按合成失败处理（网络类错误会转成「等网恢复」）。
    if (this.online.isActive()) {
      this.handleSynthError(this.requestId, -2);
      return;
    }
    this.recovery.onStartTimeout();
  }

  onStartGiveUp(): void {
    this.needsFreshStart = true; this.recovery.onStartGiveUp();
  }

  onProgressStall(escalation: number): void {
    this.recovery.onProgressStall(escalation);
  }

  onProgressGiveUp(): void {
    this.needsFreshStart = true; this.recovery.onProgressGiveUp();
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
  // markChunk 后 markStart 前 elapsedMs=-1：后台挂住时区分「真播」与「假 SPEAKING」。
  isAwaitingStart(): boolean { return this.watchdog.elapsedMs() < 0; }
  markIdle(): void { this.machine.markIdle(); }
  abort(reason: string): void { if (this.abortCallback) { this.abortCallback(reason); } }

  /** TtsListenerBinderHost：回调装配与合成错误处理仍通过统一停稳/PCM 入口执行 */
  elapsedMs(): number { return this.watchdog.elapsedMs(); }
  markStart(): void { this.watchdog.markStart(); this.netWait.leave(); }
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
  isEngineReady(): boolean { return this.engine !== null || this.online.isActive(); }
  hasContent(): boolean { return this.chunks.length > 0; }
  isCurrentlyListening(): boolean { return this.isListening; }

  clear(): void {
    if (this.chunks.length === 0 && this.targetChunk === 0 && !this.isListening && this.requestId === '' && this.machine.getState() === TtsState.IDLE) return;
    FileLogger.getInstance().log(TAG, `[clear] chunks=${this.chunks.length} targetChunk=${this.targetChunk} isListening=${this.isListening} state=${this.machine.getState()}`);
    this.pcm.stop();
    this.interrupt.cancel();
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
    this.requestId = ''; this.needsFreshStart = false;
  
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
    FileLogger.getInstance().log(TAG, 'shutdown: engine shutting down');
    this.needsFreshStart = false;
    this.interrupt.cancel();
    this.pcm.stop();
    this.settleTimers.cancel('settle');
    this.watchdog.disarmStart();
    this.watchdog.disarmProgress();
    this.netWait.leave();
    this.netWait.stopMonitor();
    this.online.dispose();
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
