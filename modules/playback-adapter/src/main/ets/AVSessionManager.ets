import { avSession } from '@kit.AVSessionKit';
import { common, wantAgent } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { TTSManager, TtsPlaybackStatePort } from './TTSManager';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { audio } from '@kit.AudioKit';
import { FileLogger } from '@audiobook/shared-infra';
import { TimerRegistry } from '@audiobook/shared-infra';
import { startBackground, stopBackground, BgStateHolder, registerSuspendListener } from './AVSessionBg';
import { hidebug } from '@kit.PerformanceAnalysisKit';
import { AudioInterruptHandler } from './AudioInterruptHandler';
import { PcmInterruptPort, PcmRendererLike } from './PcmAudioRenderer';
import { window } from '@kit.ArkUI';
import { slimMemory } from '@audiobook/shared-infra';
import { formatMemDetailLine, formatMemVMLine, buildMemLimitReport, formatCpuLine,
  NativeMemSnapshot, VMMemSnapshot, MemLimitSnapshot } from '@audiobook/shared-infra';
import { shouldReuseFocusRenderer, shouldReleaseBackgroundTask, BG_RELEASE_IDLE_MS,
  KEEPALIVE_VOLUME } from '@audiobook/playback-core';

/** 把已有的 AudioInterruptHandler 注入 PCM 自渲染，避免在 renderer 里反向 import 造成依赖环 */
class AVPcmInterruptPort implements PcmInterruptPort {
  attach(renderer: PcmRendererLike): void {
    AudioInterruptHandler.getInstance().attach(renderer as audio.AudioRenderer);
  }

  detach(renderer?: PcmRendererLike): void {
    if (renderer) {
      AudioInterruptHandler.getInstance().detach(renderer as audio.AudioRenderer);
    } else {
      AudioInterruptHandler.getInstance().detach();
    }
  }
}

/** 系统中断暂停/自动续读时同步通知栏；用户点播控仍由 AVSession 回调自己处理。 */
class AVInterruptPlaybackPort implements TtsPlaybackStatePort {
  onPlaybackState(playing: boolean): void {
    AVSessionManager.getInstance().setPlaying(playing).catch((e: Error): void => {
      FileLogger.getInstance().logCritical('AVSessionManager', `system interrupt playback sync failed: ${e.message}`);
    });
  }
}

const TAG = 'AVSessionManager';
const DOMAIN = 0x9902;

export class AVSessionManager {
  private static instance: AVSessionManager | null = null;
  private session: avSession.AVSession | null = null;
  private tts: TTSManager = TTSManager.getInstance();
  private context: common.UIAbilityContext | null = null;
  private timers: TimerRegistry = new TimerRegistry();
  private isBgRunning: boolean = false;
  private focusRenderer: audio.AudioRenderer | null = null;
  private silenceWriter: ((data: ArrayBuffer) => void) | null = null;
  private totalChars: number = 1;
  private chapterNextCallback: (() => void) | null = null;
  private chapterPrevCallback: (() => void) | null = null;
  private static readonly SILENCE_BUFFER_SIZE: number = 4096;
  private silenceBuffer: ArrayBuffer = new ArrayBuffer(AVSessionManager.SILENCE_BUFFER_SIZE);
  private static readonly HEARTBEAT_INTERVAL_MS: number = 15000;
  private static readonly MEM_MONITOR_INTERVAL_MS: number = 15000;
  private pausedAt: number = 0; // 进入暂停态的时间戳：定时器可能延迟触发，用它算真实空闲时长

  private constructor() {}

  static getInstance(): AVSessionManager {
    if (!AVSessionManager.instance) {
      AVSessionManager.instance = new AVSessionManager();
    }
    return AVSessionManager.instance;
  }

  async init(context: common.UIAbilityContext): Promise<void> {
    if (this.session) return;
    this.context = context;
    try {
      this.session = await avSession.createAVSession(context, '澄阅', 'audio');
      this.tts.setPcmInterruptPort(new AVPcmInterruptPort());
      this.tts.setPlaybackStatePort(new AVInterruptPlaybackPort());

      // setLaunchAbility: 点击通知栏可拉起 EntryAbility
      try {
        const wantAgentInfo: wantAgent.WantAgentInfo = {
          wants: [{ bundleName: 'net.coldsoul.legado', abilityName: 'EntryAbility' }],
          operationType: wantAgent.OperationType.START_ABILITY,
          requestCode: 0,
          wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
        };
        const agent = await wantAgent.getWantAgent(wantAgentInfo);
        await this.session.setLaunchAbility(agent);
        FileLogger.getInstance().log(TAG, 'setLaunchAbility OK');
      } catch (e) {
        hilog.error(DOMAIN, TAG, 'setLaunchAbility failed: %s', String(e));
        FileLogger.getInstance().logCritical(TAG, `setLaunchAbility failed: ${String(e)}`);
      }

      this.session.on('play', () => {
        try {
          // 事件溯源: 播控中心play命令（USER来源）
          FileLogger.getInstance().logEvent('ST', 'PAUSED_USER', 'PLAYING', 'USER', 'avcmd_play', this.buildEventCtx());
          this.tts.resume();
          this.setPlaying(true);
          FileLogger.getInstance().log(TAG, 'AVSession play callback');
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'AVSession play callback: %s', String(e));
          FileLogger.getInstance().logCritical(TAG, `play callback error: ${String(e)}`);
        }
      });
      this.session.on('pause', () => {
        try {
          // 事件溯源: 播控中心pause命令（USER来源）
          FileLogger.getInstance().logEvent('ST', 'PLAYING', 'PAUSED_USER', 'USER', 'avcmd_pause', this.buildEventCtx());
          this.tts.pause(); this.setPlaying(false);
        } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession pause callback: %s', String(e)); }
        FileLogger.getInstance().logCritical(TAG, 'AVSession pause callback');
      });
      this.session.on('playNext', () => {
        try { if (this.chapterNextCallback) this.chapterNextCallback(); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession next callback: %s', String(e)); }
      });
      this.session.on('playPrevious', () => {
        try { if (this.chapterPrevCallback) this.chapterPrevCallback(); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession previous callback: %s', String(e)); }
      });
      this.session.on('stop', () => {
        // v2.0.0: 状态机驱动 — isListening决定行为
        // 用户想听且没在听 → resume
        // 用户在听 → pause
        try {
          if (this.tts.hasContent() && !this.tts.isCurrentlyListening()) {
            this.tts.resume();
            this.setPlaying(true);
          } else if (this.tts.isCurrentlyListening()) {
            this.tts.pause();
            this.setPlaying(false);
          }
        } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession stop callback: %s', String(e)); }
        FileLogger.getInstance().logCritical(TAG, 'AVSession stop callback');
      });

      // Set initial metadata + playback state BEFORE activate (required by docs)
      const initialMetadata: avSession.AVMetadata = {
        assetId: '0', title: '准备中', artist: '澄阅', album: '澄阅',
        duration: 999999, // positive placeholder so system renders notification card; -1 causes skip
      };
      await this.session.setAVMetadata(initialMetadata);

      const initialState: avSession.AVPlaybackState = {
        state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        position: { elapsedTime: 0, updateTime: new Date().getTime() },
        speed: 1.0, bufferedTime: 0, loopMode: avSession.LoopMode.LOOP_MODE_SINGLE,
      };
      await this.session.setAVPlaybackState(initialState);

      await this.session.activate();

      // 显式设置后台播放模式：让系统明确保护此会话
      try {
        await this.session.setBackgroundPlayMode(avSession.BackgroundPlayMode.ENABLE_BACKGROUND_PLAY);
        FileLogger.getInstance().log(TAG, 'setBackgroundPlayMode(ENABLE_BACKGROUND_PLAY) OK');
      } catch (e) {
        hilog.error(DOMAIN, TAG, 'setBackgroundPlayMode failed: %s', String(e));
        FileLogger.getInstance().logCritical(TAG, `setBackgroundPlayMode failed: ${String(e)}`);
      }

      // 注册长时任务挂起监听: 系统判"无有效播放"时先挂起(不取消),回调里立即恢复触发复检
      registerSuspendListener((taskId: number) => {
        // 2026-11-05：定时/用户已停（TTS 不在播）时绝不能刷 PLAY ——
        // 否则系统挂起长时任务后卡片会被我们重新拉回"播放中"（用户实拍：定时结束但卡片仍显示播放）。
        if (!this.tts.isCurrentlyListening()) {
          FileLogger.getInstance().logCritical(TAG, `suspend received: task ${taskId} but tts idle — keep PAUSE`);
          this.pushPausedState();
          return;
        }
        FileLogger.getInstance().logCritical(TAG, `suspend received: task ${taskId} — refreshing PLAY state to recover`);
        this.recoverFromSuspend();
      });
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'AVSession init failed: code=%d msg=%s', err.code, err.message);
      FileLogger.getInstance().logCritical(TAG, `AVSession init failed: code=${err.code} msg=${err.message}`);
    }
  }

  async setMetadata(bookName: string, chapterName: string, totalChars: number = 1000): Promise<void> {
    if (!this.session) return;
    this.totalChars = Math.max(1, totalChars);
    // 系统把 duration/elapsedTime 当毫秒处理 → 用字数×300ms 估算（每字约300ms朗读）
      try {
      const metadata: avSession.AVMetadata = {
        assetId: '1', title: chapterName, artist: bookName, album: '澄阅',
        duration: this.totalChars * 300, // 字数×300ms，进度条按比例显示
      };
      await this.session.setAVMetadata(metadata);
    } catch (e) { hilog.error(DOMAIN, TAG, 'setMetadata failed: %s', String(e)); }
  }

  private async holdFocus(hold: boolean): Promise<void> {
    try {
      if (hold) {
        // 已持有时 re-assert 音量即可：重复 on('writeData') 会在连续听书时累积回调
        if (shouldReuseFocusRenderer(hold, this.focusRenderer !== null, this.silenceWriter !== null)) {
          this.activateFocusRendererAudible();
          FileLogger.getInstance().log(TAG, 'holdFocus ON (already held, skip re-register)');
          return;
        }
        if (!this.focusRenderer) {
          const r = await audio.createAudioRenderer({ streamInfo: { samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_44100, channels: audio.AudioChannel.CHANNEL_1, sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE, encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW }, rendererInfo: { usage: audio.StreamUsage.STREAM_USAGE_AUDIOBOOK, rendererFlags: 0 } });
          this.focusRenderer = r;
        }
        // 真静音混音: 不参与焦点仲裁消除DUCK锯齿; 活跃播放判定靠挂起监听恢复兜底
        // (2026-10-23 DUCK风暴32次实锤: 与TTS真流抢焦点,每段开头DUCK致音量锯齿断续)
        try {
          this.focusRenderer.setSilentModeAndMixWithOthers(true);
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'focusRenderer silent-mix failed: %s', String(e));
          FileLogger.getInstance().logCritical(TAG, `focusRenderer silent-mix failed: ${String(e)}`);
        }
        // 音量单独 try：silent-mix 抛异常时也必须把音量压到 0.001，否则写零流也可能被放大
        try {
          await this.focusRenderer.setVolume(KEEPALIVE_VOLUME);
          FileLogger.getInstance().log(TAG, 'focusRenderer silent-mix(0.001) mode OK');
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'focusRenderer setVolume failed: %s', String(e));
          FileLogger.getInstance().logCritical(TAG, `focusRenderer setVolume failed: ${String(e)}`);
        }
        // 2026-11-30：去掉 40Hz ±1 方波。保活流只在「正在播放」时存在，而那时 TTS 流本身就是有效播放；
        // 方波一旦 setVolume 失败就是可闻底噪，收益却无法证明。改回全零，保活只依赖 AVSession + 长时任务。
        const writer = (data: ArrayBuffer) => { new Uint8Array(data).fill(0); };
        this.silenceWriter = writer;
        this.focusRenderer.on('writeData', writer);
        await this.focusRenderer.start();
        FileLogger.getInstance().log(TAG, 'focusRenderer keepalive=zeros (tone removed)');
        // Attach audio interrupt handler to this renderer for audio focus monitoring
        AudioInterruptHandler.getInstance().attach(this.focusRenderer);
      } else {
        // 只摘保活流自己的监听：PCM 流的 audioInterrupt 还要用来收 RESUME。
        if (this.focusRenderer) { AudioInterruptHandler.getInstance().detach(this.focusRenderer); }
        if (this.silenceWriter && this.focusRenderer) { this.focusRenderer.off('writeData', this.silenceWriter); }
        this.silenceWriter = null;
        if (this.focusRenderer) { await this.focusRenderer.stop(); await this.focusRenderer.release(); this.focusRenderer = null; }
      }
    } catch (e) { hilog.error(DOMAIN, TAG, 'holdFocus(%s): %s', String(hold), String(e)); }
    FileLogger.getInstance().log(TAG, `holdFocus ${hold ? 'ON' : 'OFF'}`);
  }

  async setPlaying(isPlaying: boolean, readChars: number = 0): Promise<void> {
    if (!this.session) {
      hilog.error(DOMAIN, TAG, 'setPlaying: session is null, skip');
      FileLogger.getInstance().logCritical(TAG, `setPlaying: session null, isPlaying=${isPlaying}`);
      return;
    }
    FileLogger.getInstance().log(TAG, `setPlaying isPlaying=${isPlaying} readChars=${readChars}`);
    try {
      if (isPlaying) {
        this.pausedAt = 0;
        await this.session.activate();
        this.cancelBgRelease();  // 又开始听了 → 撤销空闲释放
        this.startHeartbeat();  // 启动保活心跳
      } else {
        this.pausedAt = Date.now();
        this.stopHeartbeat();  // 停止保活心跳
        this.scheduleBgRelease();  // 2026-11-02 审计C5：暂停久了要还后台任务配额，否则易被判"后台滥用"
      }

      // setWindowKeepScreenOn: 播放时true防CPU降频，暂停时false
      if (this.context) {
        try {
          const win = await window.getLastWindow(this.context);
          await win.setWindowKeepScreenOn(isPlaying);
          FileLogger.getInstance().log(TAG, `setWindowKeepScreenOn(${isPlaying}) OK`);
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'setWindowKeepScreenOn failed: %s', String(e));
          FileLogger.getInstance().logCritical(TAG, `setWindowKeepScreenOn(${isPlaying}) failed: ${String(e)}`);
        }
      }

      await this.holdFocus(isPlaying);
      const now = new Date().getTime();
      const state: avSession.AVPlaybackState = {
        state: isPlaying ? avSession.PlaybackState.PLAYBACK_STATE_PLAY : avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        position: { elapsedTime: readChars * 300, updateTime: now }, // 已读字数×300ms，比例对应进度条
        speed: this.tts.getSpeed(),
        bufferedTime: 0,
        loopMode: avSession.LoopMode.LOOP_MODE_SINGLE,
      };
      await this.session.setAVPlaybackState(state);
      if (isPlaying) {
        // 本地标志只是「上次申请的结果」，不是系统当前持有状态：暂停期间长时任务可能被
        // 系统回收，或上次 stop 失败留下假 true。每次转播放都强制走一次申请，
        // 重复的 9800005 由 startBackground 当作已持有时兜底（2026-12-05 后台冻结根因）。
        const bgHolder: BgStateHolder = { isBgRunning: false, context: this.context };
        this.isBgRunning = await startBackground(bgHolder);
        if (!this.isBgRunning) {
          hilog.error(DOMAIN, TAG, 'startBackground failed — rolling back to PAUSE');
          FileLogger.getInstance().logCritical(TAG, `setPlaying: startBackground failed — PAUSE rollback (see AVSessionBg for err.code)`);
          const rollback: avSession.AVPlaybackState = { state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE, position: { elapsedTime: 0, updateTime: now }, speed: this.tts.getSpeed(), bufferedTime: 0 };
          await this.session.setAVPlaybackState(rollback);
        }
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'setPlaying: %s', String(e));
    }
  }

  async deactivate(): Promise<void> {
    this.cancelBgRelease();
    this.stopHeartbeat();  // 停止保活心跳
    // Detach audio interrupt handler
    AudioInterruptHandler.getInstance().detach();
    if (this.session) {
      try {
        const state: avSession.AVPlaybackState = {
          state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        };
        await this.session.setAVPlaybackState(state);
        this.session.off('play');
        this.session.off('pause');
        this.session.off('playNext');
        this.session.off('playPrevious');
        this.session.off('stop');
        await this.holdFocus(false);
        const bgHolder: BgStateHolder = { isBgRunning: this.isBgRunning, context: this.context };
        await stopBackground(bgHolder);
        this.isBgRunning = bgHolder.isBgRunning;
        await this.session.deactivate();
      } catch (e) {
        hilog.error(DOMAIN, TAG, 'deactivate: %s', String(e));
      }
      // 补 destroy：deactivate 后销毁会话资源，彻底释放（重连路径 init() 会重建）
      try {
        await this.session.destroy();
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'session.destroy failed: %s', String(e));
      }
      this.session = null;
    }
  }

  /**
   * 暂停空闲超时后释放长时任务（docs/design/15 §6.5 承接）。
   * 原有设计是"暂停不取消后台任务，避免频繁 start/stop 抖动"，代价是暂停后仍占 AUDIO_PLAYBACK 配额；
   * 21 号那次 SIGKILL 说明该代价会被系统记账，所以加个 10 分钟兜底：真没人听就还回去，播放时重新申请。
   */
  private scheduleBgRelease(): void {
    this.cancelBgRelease();
    this.timers.after('bgRelease', BG_RELEASE_IDLE_MS, (): void => {
      if (this.tts.isCurrentlyListening()) { return; }
      if (this.pausedAt <= 0) { return; }
      if (!shouldReleaseBackgroundTask(Date.now() - this.pausedAt, BG_RELEASE_IDLE_MS)) { return; }
      const holder: BgStateHolder = { isBgRunning: this.isBgRunning, context: this.context };
      stopBackground(holder).then(() => {
        this.isBgRunning = holder.isBgRunning;
        FileLogger.getInstance().log(TAG, `[bgRelease] idle 10min → stopBackground (isBgRunning=${this.isBgRunning})`);
      }).catch((e: Error) => {
        FileLogger.getInstance().logCritical(TAG, `[bgRelease] stopBackground failed: ${e.message}`);
      });
    });
  }

  private cancelBgRelease(): void {
    this.timers.cancel('bgRelease');
  }

  private startHeartbeat(): void {
    this.stopHeartbeat();
    this.timers.every('heartbeat', AVSessionManager.HEARTBEAT_INTERVAL_MS, (): void => { this.checkSessionAlive(); });
    this.startMemMonitor();
  }

  private stopHeartbeat(): void {
    this.timers.cancel('heartbeat');
    this.stopMemMonitor();
  }

  private startMemMonitor(): void {
    if (this.timers.has('mem')) { return; }
    this.timers.every('mem', AVSessionManager.MEM_MONITOR_INTERVAL_MS, (): void => { this.logMemoryWatermark(); });
    this.logMemoryWatermark();
  }

  private stopMemMonitor(): void {
    this.timers.cancel('mem');
  }

  private logMemoryWatermark(): void {
    // 21号崩溃取证①: 心跳升级为内存分布全景——native 7字段 + JS堆 + 配额对比(超80% CRITICAL预警) + CPU。
    // 每路独立try-catch: 任一hidebug失败只打一行failed，不中断其他路取证。
    let rss: number = -1; // native取值失败时保持-1，配额对比不误报
    try {
      const memInfo = hidebug.getAppNativeMemInfo();
      FileLogger.getInstance().log(TAG, `[mem] rss=${memInfo.rss}KB pss=${memInfo.pss}KB vss=${memInfo.vss}KB`);
      const native: NativeMemSnapshot = {
        pss: Number(memInfo.pss), vss: Number(memInfo.vss), rss: Number(memInfo.rss),
        sharedDirty: Number(memInfo.sharedDirty), privateDirty: Number(memInfo.privateDirty),
        sharedClean: Number(memInfo.sharedClean), privateClean: Number(memInfo.privateClean),
      };
      FileLogger.getInstance().log(TAG, formatMemDetailLine(native));
      rss = native.rss;
    } catch (e) {
      FileLogger.getInstance().log(TAG, `[mem] getAppNativeMemInfo failed: ${String(e)}`);
    }
    try {
      const vm = hidebug.getAppVMMemoryInfo();
      const vmSnap: VMMemSnapshot = {
        totalHeap: Number(vm.totalHeap), heapUsed: Number(vm.heapUsed), allArraySize: Number(vm.allArraySize),
      };
      FileLogger.getInstance().log(TAG, formatMemVMLine(vmSnap));
    } catch (e) {
      FileLogger.getInstance().log(TAG, `[memVM] getAppVMMemoryInfo failed: ${String(e)}`);
    }
    try {
      const limit = hidebug.getAppMemoryLimit();
      const limitSnap: MemLimitSnapshot = {
        rssLimit: Number(limit.rssLimit), vssLimit: Number(limit.vssLimit),
        vmHeapLimit: Number(limit.vmHeapLimit), vmTotalHeapSize: Number(limit.vmTotalHeapSize),
      };
      const report = buildMemLimitReport(limitSnap, rss);
      if (report.critical) {
        FileLogger.getInstance().logCritical(TAG, report.line); // 超80%配额——低内存被杀提前预警
        // 2026-11-05(D6)：预警必须伴随处置，否则只是"留下遗言"。只清可重建缓存，不碰播放链路。
        slimMemory('rss80%');
      } else {
        FileLogger.getInstance().log(TAG, report.line);
      }
    } catch (e) {
      FileLogger.getInstance().log(TAG, `[memLimit] getAppMemoryLimit failed: ${String(e)}`);
    }
    try {
      FileLogger.getInstance().log(TAG, formatCpuLine(hidebug.getCpuUsage(), hidebug.getSystemCpuUsage()));
    } catch (e) {
      FileLogger.getInstance().log(TAG, `[cpu] getCpuUsage failed: ${String(e)}`);
    }
  }

  private recoverFromSuspend(): void {
    // 同一道闸：不在播时只推 PAUSE，不激活焦点/不刷 PLAY
    if (!this.tts.isCurrentlyListening()) {
      this.pushPausedState();
      return;
    }
    // 系统挂起长时任务后的恢复动作:
    // ① AVSession刷PLAYING(告知系统媒体会话活跃)
    // ② focusRenderer重申真静音混音+0.001音量(不参与焦点仲裁,再次挂起仍由监听兜底)
    if (!this.session) return;
    // 事件溯源: 挂起恢复（设计§5 AVSessionBg行——recover逻辑在此,ST只记这一次不重复）
    FileLogger.getInstance().logEvent('ST', 'SUSPENDED', 'PLAYING', 'SYSTEM', 'taskSuspend_recover', this.buildEventCtx());
    try {
      const state: avSession.AVPlaybackState = { state: avSession.PlaybackState.PLAYBACK_STATE_PLAY, position: { elapsedTime: 0, updateTime: new Date().getTime() }, speed: this.tts.getSpeed(), bufferedTime: 0 };
      this.session.setAVPlaybackState(state).catch((e: Error) => {
        FileLogger.getInstance().logCritical(TAG, `recover: setAVPlaybackState failed: ${e.message}`);
      });
    } catch (e) {
      FileLogger.getInstance().logCritical(TAG, `recover: session state error: ${String(e)}`);
    }
    this.activateFocusRendererAudible();
  }

  /** 向会话推一次 PAUSE（卡片状态纠正用；不改心跳/长时任务） */
  /** 清掉 ReaderPage 注入的翻章回调：避免单例持有已销毁页面（退出阅读页时调用） */
  clearChapterNavigate(): void {
    this.chapterNextCallback = null;
    this.chapterPrevCallback = null;
    FileLogger.getInstance().log(TAG, 'clearChapterNavigate: callbacks cleared');
  }

  private pushPausedState(): void {
    if (!this.session) { return; }
    try {
      const paused: avSession.AVPlaybackState = {
        state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        speed: this.tts.getSpeed(),
        bufferedTime: 0,
      };
      this.session.setAVPlaybackState(paused).catch((e: Error) => {
        FileLogger.getInstance().logCritical(TAG, `pushPausedState failed: ${e.message}`);
      });
    } catch (e) {
      FileLogger.getInstance().logCritical(TAG, `pushPausedState error: ${String(e)}`);
    }
  }

  private activateFocusRendererAudible(): void {
    // 真静音混音: 不参与焦点仲裁消除DUCK锯齿; 活跃播放判定靠挂起监听恢复兜底
    // (2026-10-23 DUCK风暴32次实锤; 方法名保留不改,调用方不动)
    if (!this.focusRenderer) return;
    try {
      this.focusRenderer.setSilentModeAndMixWithOthers(true);
    } catch (e) {
      FileLogger.getInstance().logCritical(TAG, `activateFocusRenderer silent-mix failed: ${String(e)}`);
    }
    // 音量单独兜底：silent-mix 抛异常时也必须压到 0.001
    this.focusRenderer.setVolume(KEEPALIVE_VOLUME).then((): void => {
      FileLogger.getInstance().log(TAG, 'focusRenderer → silent-mix(0.001) mode');
    }).catch((e: Error): void => {
      FileLogger.getInstance().logCritical(TAG, `activateFocusRendererAudible failed: ${String(e)}`);
    });
  }

  /**
   * 事件溯源ST/EV行上下文快照（AVSessionManager侧可得维度; fg/focus暂无权威来源,
   * 由EntryAbility的onForeground/onBackground EV标记供PC侧脚本推算,见设计§4.1/§5）。
   */
  private buildEventCtx(): string {
    let rssMB = -1;
    try {
      const mem = hidebug.getAppNativeMemInfo();
      rssMB = Math.round(Number(mem.rss) / 1024);  // rss为bigint(KB) → MB
    } catch (e) {
      FileLogger.getInstance().log(TAG, `[buildEventCtx] getAppNativeMemInfo failed: ${String(e)}`);
    }
    return `chunk=${this.tts.getCurrentChunk()}/${this.tts.getTotalChunks()} bgTask=${this.isBgRunning ? 'OK' : 'NONE'} rss=${rssMB}`;
  }

  private async checkSessionAlive(): Promise<void> {
    // 每15秒心跳：检查AVSession + 重新确认长时任务
    if (!this.session) {
      FileLogger.getInstance().logCritical(TAG, 'checkSessionAlive: session null → reconnect');
      if (this.context) { try { await this.init(this.context); } catch (e) { hilog.error(DOMAIN, TAG, 'reconnect failed: %s', String(e)); } }
      return;
    }
    try {
      // 心跳瘦身: 只发state不发position, 避免position:0把进度条拉回起点(跳动); 其他字段保留
      // (2026-10-23 DUCK风暴32次实锤排查发现)
      if (this.tts.isCurrentlyListening()) {
        const state: avSession.AVPlaybackState = { state: avSession.PlaybackState.PLAYBACK_STATE_PLAY, speed: this.tts.getSpeed(), bufferedTime: 0 };
        await this.session.setAVPlaybackState(state);
      } else {
        // 2026-11-02审计C2：心跳只报"真在播"。TTS 哑死/已停却继续刷 PLAY，
        // 会让系统与通知栏长期谎报播放中（用户听不到、只能手动暂停再播放）。
        // 仍发一次 PAUSE 而不是直接跳过：这条调用同时充当"会话是否还活着"的探针。
        const idleState: avSession.AVPlaybackState = { state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE, speed: this.tts.getSpeed(), bufferedTime: 0 };
        await this.session.setAVPlaybackState(idleState);
        FileLogger.getInstance().log(TAG, 'checkSessionAlive: tts not listening → heartbeat reports PAUSE');
      }
      // 心跳重申长时任务: 用真实状态this.isBgRunning(9800005=已申请过≠失败)
      // 只有真实状态为false时才需要重新申请
      if (!this.isBgRunning) {
        const holder: BgStateHolder = { isBgRunning: false, context: this.context };
        const ok = await startBackground(holder);
        if (ok) {
          this.isBgRunning = true;
          FileLogger.getInstance().log(TAG, 'checkSessionAlive: background task restored');
        } else {
          FileLogger.getInstance().logCritical(TAG, 'checkSessionAlive: background task FAILED — app unprotected');
        }
      } else {
        FileLogger.getInstance().log(TAG, 'checkSessionAlive: alive, bgRunning=true (already held)');
      }
    } catch (e) {
      FileLogger.getInstance().logCritical(TAG, `checkSessionAlive: DEAD → reconnect: ${String(e)}`);
      // 死会话先 destroy 再丢弃，释放系统侧资源（destroy 抛错吞掉，不阻塞重连）
      const deadSession = this.session;
      if (deadSession) {
        try {
          await deadSession.destroy();
        } catch (e2) {
          hilog.warn(DOMAIN, TAG, 'dead session destroy failed: %s', String(e2));
        }
      }
      this.session = null;
      if (this.context) { try { await this.init(this.context); } catch (e2) { hilog.error(DOMAIN, TAG, 'reconnect failed: %s', String(e2)); } }
    }
  }

  getHeartbeatTimerId(): number { return this.timers.has('heartbeat') ? 1 : -1; }
  getSilenceBufferRef(): ArrayBuffer { return this.silenceBuffer; }

  onChapterNavigate(nextCb: () => void, prevCb: () => void): void {
    this.chapterNextCallback = nextCb;
    this.chapterPrevCallback = prevCb;
  }
}

