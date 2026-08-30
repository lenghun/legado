import { avSession } from '@kit.AVSessionKit';
import { common, wantAgent } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { TTSManager } from './TTSManager';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { audio } from '@kit.AudioKit';
import { FileLogger } from './FileLogger';
import { shouldIgnoreStopEvent } from './AVSessionFlow';
import { startBackground as startBg, stopBackground, BgStateHolder } from './AVSessionBg';
import { hidebug } from '@kit.PerformanceAnalysisKit';
import { AudioInterruptHandler } from './AudioInterruptHandler';
import { window } from '@kit.ArkUI';

const TAG = 'AVSessionManager';
const DOMAIN = 0x9902;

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
  private static readonly SILENCE_BUFFER_SIZE: number = 4096;
  private silenceBuffer: ArrayBuffer = new ArrayBuffer(AVSessionManager.SILENCE_BUFFER_SIZE);
  private heartbeatTimerId: number = -1;
  private static readonly HEARTBEAT_INTERVAL_MS: number = 15000;
  private memMonitorTimerId: number = -1;
  private static readonly MEM_MONITOR_INTERVAL_MS: number = 15000;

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

      // setLaunchAbility: 点击通知栏可拉起 EntryAbility
      try {
        const wantAgentInfo: wantAgent.WantAgentInfo = {
          wants: [{ bundleName: 'com.opensource.audiobook', abilityName: 'EntryAbility' }],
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
          this.tts.resume();
          this.setPlaying(true);
          FileLogger.getInstance().log(TAG, 'AVSession play callback');
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'AVSession play callback: %s', String(e));
          FileLogger.getInstance().logCritical(TAG, `play callback error: ${String(e)}`);
        }
      });
      this.session.on('pause', () => {
              const now = Date.now();
        if (now - this.lastPauseTime < 3000) {
          return;
        }
        this.lastPauseTime = now;
        try { this.tts.pause(); this.setPlaying(false); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession pause callback: %s', String(e)); }
        FileLogger.getInstance().logCritical(TAG, 'AVSession pause callback');
      });
      this.session.on('playNext', () => {
        try { if (this.chapterNextCallback) this.chapterNextCallback(); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession next callback: %s', String(e)); }
      });
      this.session.on('playPrevious', () => {
        try { if (this.chapterPrevCallback) this.chapterPrevCallback(); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession previous callback: %s', String(e)); }
      });
      this.session.on('stop', () => {
              const stopTime = Date.now();
        const lastCompleteTime = this.tts.getLastCompleteTime();
        if (shouldIgnoreStopEvent(lastCompleteTime, stopTime)) {
          return;
        }
        try {
          if (this.tts.hasContent() && this.tts.isCurrentlyPlaying()) {
            this.tts.pause();
            this.setPlaying(false);
          } else if (this.tts.hasContent()) {
            this.tts.resume();
            this.setPlaying(true);
          }
        } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession stop callback: %s', String(e)); }
        FileLogger.getInstance().logCritical(TAG, 'AVSession stop callback');
      });

      // Set initial metadata + playback state BEFORE activate (required by docs)
      const initialMetadata: avSession.AVMetadata = {
        assetId: '0', title: '准备中', artist: '开源听书', album: '开源听书',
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
        assetId: '1', title: chapterName, artist: bookName, album: '开源听书',
        duration: this.totalChars * 300, // 字数×300ms，进度条按比例显示
      };
      await this.session.setAVMetadata(metadata);
    } catch (e) { hilog.error(DOMAIN, TAG, 'setMetadata failed: %s', String(e)); }
  }

  private async holdFocus(hold: boolean): Promise<void> {
    try {
      if (hold) {
        if (!this.focusRenderer) {
          const r = await audio.createAudioRenderer({ streamInfo: { samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_44100, channels: audio.AudioChannel.CHANNEL_1, sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE, encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW }, rendererInfo: { usage: audio.StreamUsage.STREAM_USAGE_AUDIOBOOK, rendererFlags: 0 } });
          this.focusRenderer = r;
        }
        // setSilentModeAndMixWithOthers: 静音混音，不影响其他音频播放
        try {
          await this.focusRenderer.setSilentModeAndMixWithOthers(true);
          FileLogger.getInstance().log(TAG, 'setSilentModeAndMixWithOthers(true) OK');
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'setSilentModeAndMixWithOthers failed: %s', String(e));
          FileLogger.getInstance().logCritical(TAG, `setSilentModeAndMixWithOthers failed: ${String(e)}`);
        }
        const writer = (data: ArrayBuffer) => {
          const view = new Uint8Array(data);
          view.fill(0);
        };
        this.silenceWriter = writer;
        this.focusRenderer.on('writeData', writer);
        await this.focusRenderer.start();
        // Attach audio interrupt handler to this renderer for audio focus monitoring
        AudioInterruptHandler.getInstance().attach(this.focusRenderer);
      } else {
        // Detach audio interrupt handler before releasing renderer
        AudioInterruptHandler.getInstance().detach();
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
        await this.session.activate();
        this.startHeartbeat();  // 启动保活心跳
      } else {
        this.stopHeartbeat();  // 停止保活心跳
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
        this.playStartTime = now;
        const bgHolder: BgStateHolder = { isBgRunning: this.isBgRunning, context: this.context };
        this.isBgRunning = await startBg(bgHolder);
        if (!this.isBgRunning) {
          hilog.error(DOMAIN, TAG, 'startBackground failed — rolling back to PAUSE');
          FileLogger.getInstance().logCritical(TAG, 'startBackground failed — rolling back to PAUSE');
          const rollback: avSession.AVPlaybackState = { state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE, position: { elapsedTime: 0, updateTime: now }, speed: this.tts.getSpeed(), bufferedTime: 0 };
          await this.session.setAVPlaybackState(rollback);
        }
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'setPlaying: %s', String(e));
    }
  }

  async deactivate(): Promise<void> {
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
    }
  }

  private startHeartbeat(): void {
    this.stopHeartbeat();
    this.heartbeatTimerId = setInterval(() => { this.checkSessionAlive(); }, AVSessionManager.HEARTBEAT_INTERVAL_MS) as number;
    this.startMemMonitor();
  }

  private stopHeartbeat(): void {
    if (this.heartbeatTimerId !== -1) { clearInterval(this.heartbeatTimerId); this.heartbeatTimerId = -1; }
    this.stopMemMonitor();
  }

  private startMemMonitor(): void {
    if (this.memMonitorTimerId !== -1) return;
    this.memMonitorTimerId = setInterval(() => { this.logMemoryWatermark(); }, AVSessionManager.MEM_MONITOR_INTERVAL_MS) as number;
    this.logMemoryWatermark();
  }

  private stopMemMonitor(): void {
    if (this.memMonitorTimerId !== -1) { clearInterval(this.memMonitorTimerId); this.memMonitorTimerId = -1; }
  }

  private logMemoryWatermark(): void {
    try {
      const memInfo = hidebug.getAppNativeMemInfo();
      FileLogger.getInstance().log(TAG, `[mem] rss=${memInfo.rss}KB pss=${memInfo.pss}KB vss=${memInfo.vss}KB`);
    } catch (e) {
      FileLogger.getInstance().log(TAG, `[mem] getAppNativeMemInfo failed: ${String(e)}`);
    }
  }

  private async checkSessionAlive(): Promise<void> {
    // 每15秒心跳：检查AVSession + 重新确认长时任务
    if (!this.session) {
      FileLogger.getInstance().logCritical(TAG, 'checkSessionAlive: session null → reconnect');
      if (this.context) { try { await this.init(this.context); } catch (e) { hilog.error(DOMAIN, TAG, 'reconnect failed: %s', String(e)); } }
      return;
    }
    try {
      const state: avSession.AVPlaybackState = { state: avSession.PlaybackState.PLAYBACK_STATE_PLAY, position: { elapsedTime: 0, updateTime: new Date().getTime() }, speed: this.tts.getSpeed(), bufferedTime: 0 };
      await this.session.setAVPlaybackState(state);
      // 重新确认长时任务——idempotent，如果已活着系统返回success
      const holder: BgStateHolder = { isBgRunning: false, context: this.context };
      const ok = await startBg(holder);
      FileLogger.getInstance().log(TAG, `checkSessionAlive: alive, bgRunning=${ok}`);
    } catch (e) {
      FileLogger.getInstance().logCritical(TAG, `checkSessionAlive: DEAD → reconnect: ${String(e)}`);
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
