import { avSession } from '@kit.AVSessionKit';
import { common, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { TTSManager } from './TTSManager';
import { hilog } from '@kit.PerformanceAnalysisKit';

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
      this.session = await avSession.createAVSession(context, '听书', 'audio');

      this.session.on('play', () => {
        hilog.info(DOMAIN, TAG, 'AVSession: play');
        try { this.tts.resume(); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession play callback: %s', String(e)); }
      });
      this.session.on('pause', () => {
        hilog.info(DOMAIN, TAG, 'AVSession: pause');
        try { this.tts.pause(); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession pause callback: %s', String(e)); }
      });
      this.session.on('playNext', () => {
        hilog.info(DOMAIN, TAG, 'AVSession: next');
        try { this.tts.next(); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession next callback: %s', String(e)); }
      });
      this.session.on('playPrevious', () => {
        hilog.info(DOMAIN, TAG, 'AVSession: previous');
        try { this.tts.previous(); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession previous callback: %s', String(e)); }
      });
      this.session.on('stop', () => {
        hilog.info(DOMAIN, TAG, 'AVSession: stop');
        try { this.tts.pause(); } catch (e) { hilog.error(DOMAIN, TAG, 'AVSession stop callback: %s', String(e)); }
      });

      await this.session.activate();
      hilog.info(DOMAIN, TAG, 'AVSession created + activated');
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'AVSession init failed: %s', String(e));
    }
  }

  async setMetadata(bookName: string, chapterName: string): Promise<void> {
    if (!this.session) return;
    try {
      const metadata: avSession.AVMetadata = {
        assetId: '1',
        title: chapterName,
        artist: bookName,
        album: '听书',
      };
      await this.session.setAVMetadata(metadata);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'setMetadata: %s', String(e));
    }
  }

  async setPlaying(isPlaying: boolean): Promise<void> {
    if (!this.session) return;
    try {
      const state: avSession.AVPlaybackState = {
        state: isPlaying ? avSession.PlaybackState.PLAYBACK_STATE_PLAY : avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
      };
      await this.session.setAVPlaybackState(state);
      if (isPlaying) {
        await this.startBackground();
        if (!this.isBgRunning) {
          hilog.error(DOMAIN, TAG, 'startBackground failed — rolling back to PAUSE');
          const rollback: avSession.AVPlaybackState = { state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE };
          await this.session.setAVPlaybackState(rollback);
        }
      }
      // ponytail: don't stopBackground on pause — keep notification alive like music apps
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'setPlaying: %s', String(e));
    }
  }

  private async startBackground(): Promise<void> {
    if (this.isBgRunning || !this.context) return;
    try {
      const wantAgentInfo: wantAgent.WantAgentInfo = {
        wants: [{
          bundleName: 'com.legadoTeam.app',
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
      hilog.info(DOMAIN, TAG, 'Background running started (AUDIO_PLAYBACK)');
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'startBackground failed: %s', String(e));
    }
  }

  private async stopBackground(): Promise<void> {
    if (!this.isBgRunning || !this.context) return;
    try {
      await backgroundTaskManager.stopBackgroundRunning(this.context);
      this.isBgRunning = false;
      hilog.info(DOMAIN, TAG, 'Background running stopped');
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'stopBackground failed: %s', String(e));
    }
  }

  async deactivate(): Promise<void> {
    if (this.session) {
      try {
        const state: avSession.AVPlaybackState = {
          state: avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        };
        await this.session.setAVPlaybackState(state);
        await this.stopBackground();
        await this.session.deactivate();
        hilog.info(DOMAIN, TAG, 'AVSession deactivated');
      } catch (e) {
        hilog.error(DOMAIN, TAG, 'deactivate: %s', String(e));
      }
    }
  }
}
