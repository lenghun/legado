import { avSession } from '@kit.AVSessionKit';
import { common, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { TTSManager } from './TTSManager';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { audio } from '@kit.AudioKit';
import { FileLogger } from './FileLogger';
import { shouldIgnoreStopEvent } from './AVSessionFlow';

const TAG = 'AVSessionManager';
const DOMAIN = 0x9902;

/**
 * AVSessionManager — singleton wrapping HarmonyOS AVSession + background task.
 * Lock-screen controls, background playback, bluetooth headset buttons.
 * Play/pause wired to TTSManager. Next/previous wired to TTS chunk skip.
 */
export class AVSessionManager {
  private static instance: AVSessionManager | null = null;
  private session: avSession.AVSession | null = null;
  private tts: TTSManager = TTSManager.getInstance();
  private context: common.UIAbilityContext | null = null;
  private isBgRunning: boolean = false;
  private focusRenderer: audio.AudioRenderer | null = null;
  private silenceWriter: ((data: ArrayBuffer) => void) | null = null;
  private playStartTime: number = 0;
  private lastPauseTime: number = 0;
  private totalChars: number = 1;
  private chapterNextCallback: (() => void) | null = null;
  private chapterPrevCallback: (() => void) | null = null;
  // 预分配静音缓冲，复用而非每次writeData回调分配新ArrayBuffer（10分钟12600次分配→0次）
  private static readonly SILENCE_BUFFER_SIZE: number = 4096;
  private silenceBuffer: ArrayBuffer = new ArrayBuffer(AVSessionManager.SILENCE_BUFFER_SIZE);
  // 保活心跳：每60秒检查AVSession是否存活，断了重连
  private heartbeatTimerId: number = -1;
  private static readonly HEARTBEAT_INTERVAL_MS: number = 60000;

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
      this.session = await avSession.createAVSession(context, '开源听书', 'audio');
      hilog.info(DOMAIN, TAG, 'AVSession created: session=%s', this.session !== null ? 'OK' : 'NULL');

      this.session.on('play', () => {
        hilog.info(DOMAIN, TAG, 'AVSession: play → resume');
        try {
          this.tts.resume();
          this.setPlaying(true);
        } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession play callback: %s', String(e)); }
      });
      this.session.on('pause', () => {
        // 锁屏时系统会连续发多个 pause 事件 — 用时间窗口去抖
        // 用户手动点通知栏暂停只会发一次
        const now = Date.now();
        if (now - this.lastPauseTime < 3000) {
          hilog.info(DOMAIN, TAG, 'AVSession: pause (ignored — debounce, lockscreen auto-pause)');
          return;
        }
        this.lastPauseTime = now;
        hilog.info(DOMAIN, TAG, 'AVSession: pause → tts.pause()');
        try { this.tts.pause(); this.setPlaying(false); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession pause callback: %s', String(e)); }
      });
      this.session.on('playNext', () => {
        hilog.info(DOMAIN, TAG, 'AVSession: next → next chapter');
        try { if (this.chapterNextCallback) this.chapterNextCallback(); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession next callback: %s', String(e)); }
      });
      this.session.on('playPrevious', () => {
        hilog.info(DOMAIN, TAG, 'AVSession: previous → prev chapter');
        try { if (this.chapterPrevCallback) this.chapterPrevCallback(); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession previous callback: %s', String(e)); }
      });
      this.session.on('stop', () => {
        // 通知栏暂停/播放按钮（系统把 toggle 映射到 stop）
        // 防抖：TTS 朗读自然完成时，系统在 onComplete(type=1) 后约 17ms 触发 stop 事件。
        // 这是系统自然播放结束信号，不是用户操作。如果在 3 秒窗口内刚发生过 onComplete，忽略 stop 事件。
        // 否则会：setPlaying(false) → 清除 pendingCompleteTimer → engine.stop() → 朗读无声。
        const stopTime = Date.now();
        const lastCompleteTime = this.tts.getLastCompleteTime();
        if (shouldIgnoreStopEvent(lastCompleteTime, stopTime)) {
          hilog.info(DOMAIN, TAG, 'AVSession: stop (ignored — debounce, %dms after onComplete)', stopTime - lastCompleteTime);
          FileLogger.getInstance().log(TAG, `stop ignored (debounce ${stopTime - lastCompleteTime}ms after onComplete)`);
          return;
        }
        hilog.info(DOMAIN, TAG, 'AVSession: stop → toggle pause/play (user action, %dms after onComplete)', lastCompleteTime > 0 ? stopTime - lastCompleteTime : -1);
        try {
          if (this.tts.hasContent() && this.tts.isCurrentlyPlaying()) {
            this.tts.pause();
            this.setPlaying(false);
          } else if (this.tts.hasContent()) {
            this.tts.resume();
            this.setPlaying(true);
          }
        } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession stop callback: %s', String(e)); }
      });

      // Set initial metadata + playback state BEFORE activate (required by docs)
      const initialMetadata: avSession.AVMetadata = {
        assetId: '0', title: '准备中', artist: '开源听书', album: '开源听书',
        duration: 999999, // positive placeholder so system renders notification card; -1 causes skip
      };
      await this.session.setAVMetadata(initialMetadata);
      hilog.info(DOMAIN, TAG, 'AVSession: setAVMetadata(initial) OK');

      const initialState: avSession.AVPlaybackState = {
        state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        position: { elapsedTime: 0, updateTime: new Date().getTime() },
        speed: 1.0, bufferedTime: 0, loopMode: avSession.LoopMode.LOOP_MODE_SINGLE,
      };
      await this.session.setAVPlaybackState(initialState);
      hilog.info(DOMAIN, TAG, 'AVSession: setAVPlaybackState(initial PAUSE) OK');

      await this.session.activate();
      hilog.info(DOMAIN, TAG, 'AVSession activated OK — session is now live');
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'AVSession init failed: code=%d msg=%s', err.code, err.message);
    }
  }

  async setMetadata(bookName: string, chapterName: string, totalChars: number = 1000): Promise<void> {
    if (!this.session) return;
    this.totalChars = Math.max(1, totalChars);
    // 系统把 duration/elapsedTime 当毫秒处理 → 用字数×300ms 估算（每字约300ms朗读）
    // 进度条比例 = elapsedTime/duration = 已读字数/总字数
    try {
      const metadata: avSession.AVMetadata = {
        assetId: '1', title: chapterName, artist: bookName, album: '开源听书',
        duration: this.totalChars * 300, // 字数×300ms，进度条按比例显示
      };
      await this.session.setAVMetadata(metadata);
      hilog.info(DOMAIN, TAG, 'setMetadata: chapter=%s book=%s duration=%d OK', chapterName, bookName, this.totalChars * 300);
    } catch (e) { hilog.error(DOMAIN, TAG, 'setMetadata failed: %s', String(e)); }
  }

  // 持续写入静音 PCM 数据，让系统后台音频检测到活动，防止 DOZE 冻结应用
  private async holdFocus(hold: boolean): Promise<void> {
    try {
      if (hold) {
        if (!this.focusRenderer) {
          const r = await audio.createAudioRenderer({ streamInfo: { samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_44100, channels: audio.AudioChannel.CHANNEL_1, sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE, encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW }, rendererInfo: { usage: audio.StreamUsage.STREAM_USAGE_AUDIOBOOK, rendererFlags: 0 } });
          this.focusRenderer = r;
        }
        // 系统需要音频数据时回调 — 填充全 0 静音 PCM，让系统检测到音频活动
        // 使用预分配的silenceBuffer（已在构造时分配），避免每次writeData回调分配新ArrayBuffer
        const writer = (data: ArrayBuffer) => {
          const view = new Uint8Array(data);
          view.fill(0);
        };
        this.silenceWriter = writer;
        this.focusRenderer.on('writeData', writer);
        await this.focusRenderer.start();
      } else {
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
      return;
    }
    try {
      // 播放时重新激活 AVSession，抢占其他音频应用的 session
      if (isPlaying) {
        await this.session.activate();
        hilog.info(DOMAIN, TAG, 'setPlaying: session re-activated to grab audio focus');
        this.startHeartbeat();  // 启动保活心跳
      } else {
        this.stopHeartbeat();  // 停止保活心跳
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
      hilog.info(DOMAIN, TAG, 'setPlaying: %s readChars=%d/%d isBgRunning=%s', isPlaying ? 'PLAY' : 'PAUSE', readChars, this.totalChars, String(this.isBgRunning));
      FileLogger.getInstance().log(TAG, `setPlaying ${isPlaying ? 'PLAY' : 'PAUSE'} readChars=${readChars}/${this.totalChars}`);
      if (isPlaying) {
        this.playStartTime = now;
        await this.startBackground();
        if (!this.isBgRunning) {
          hilog.error(DOMAIN, TAG, 'startBackground failed — rolling back to PAUSE');
          const rollback: avSession.AVPlaybackState = { state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE, position: { elapsedTime: 0, updateTime: now }, speed: this.tts.getSpeed(), bufferedTime: 0 };
          await this.session.setAVPlaybackState(rollback);
        }
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'setPlaying: %s', String(e));
    }
  }

  private async startBackground(): Promise<void> {
    if (this.isBgRunning || !this.context) return;
    try {
      const wantAgentInfo: wantAgent.WantAgentInfo = {
        wants: [{
          bundleName: 'com.opensource.audiobook',
          abilityName: 'EntryAbility',
        }],
        operationType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
      };
      const agent = await wantAgent.getWantAgent(wantAgentInfo);
      await backgroundTaskManager.startBackgroundRunning(
        this.context, backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, agent
      );
      this.isBgRunning = true;
      hilog.info(DOMAIN, TAG, 'startBackground: AUDIO_PLAYBACK OK — isBgRunning=true');
      FileLogger.getInstance().log(TAG, 'startBackground OK');
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, 'startBackground failed: code=%d msg=%s', err.code, err.message);
      this.isBgRunning = false;
    }
  }

  private async stopBackground(): Promise<void> {
    if (!this.isBgRunning || !this.context) return;
    try {
      await backgroundTaskManager.stopBackgroundRunning(this.context);
      this.isBgRunning = false;
      hilog.info(DOMAIN, TAG, 'Background running stopped');
      FileLogger.getInstance().log(TAG, 'stopBackground OK');
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'stopBackground failed: %s', String(e));
    }
  }

  async deactivate(): Promise<void> {
    this.stopHeartbeat();  // 停止保活心跳
    if (this.session) {
      try {
        const state: avSession.AVPlaybackState = {
          state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        };
        await this.session.setAVPlaybackState(state);
        // 显式取消所有事件监听
        this.session.off('play');
        this.session.off('pause');
        this.session.off('playNext');
        this.session.off('playPrevious');
        this.session.off('stop');
        await this.holdFocus(false);
        await this.stopBackground();
        await this.session.deactivate();
        hilog.info(DOMAIN, TAG, 'AVSession deactivated + listeners off');
      } catch (e) {
        hilog.error(DOMAIN, TAG, 'deactivate: %s', String(e));
      }
    }
  }

  /** 保活心跳：每60秒检查AVSession是否存活，断了重连 */
  private startHeartbeat(): void {
    this.stopHeartbeat();
    this.heartbeatTimerId = setInterval(() => { this.checkSessionAlive(); }, AVSessionManager.HEARTBEAT_INTERVAL_MS) as number;
    FileLogger.getInstance().log(TAG, 'startHeartbeat');
  }

  private stopHeartbeat(): void {
    if (this.heartbeatTimerId !== -1) { clearInterval(this.heartbeatTimerId); this.heartbeatTimerId = -1; FileLogger.getInstance().log(TAG, 'stopHeartbeat'); }
  }

  private async checkSessionAlive(): Promise<void> {
    if (!this.session) {
      hilog.warn(DOMAIN, TAG, 'checkSessionAlive: session null → reconnect');
      if (this.context) { try { await this.init(this.context); } catch (e) { hilog.error(DOMAIN, TAG, 'reconnect failed: %s', String(e)); } }
      return;
    }
    try {
      const state: avSession.AVPlaybackState = { state: avSession.PlaybackState.PLAYBACK_STATE_PLAY, position: { elapsedTime: 0, updateTime: new Date().getTime() }, speed: this.tts.getSpeed(), bufferedTime: 0 };
      await this.session.setAVPlaybackState(state);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'checkSessionAlive: DEAD → reconnect: %s', String(e));
      FileLogger.getInstance().logCritical(TAG, `checkSessionAlive: DEAD reconnect`);
      this.session = null;
      if (this.context) { try { await this.init(this.context); } catch (e2) { hilog.error(DOMAIN, TAG, 'reconnect failed: %s', String(e2)); } }
    }
  }

  getHeartbeatTimerId(): number { return this.heartbeatTimerId; }
  getSilenceBufferRef(): ArrayBuffer { return this.silenceBuffer; }

  onChapterNavigate(nextCb: () => void, prevCb: () => void): void {
    this.chapterNextCallback = nextCb;
    this.chapterPrevCallback = prevCb;
  }
}
