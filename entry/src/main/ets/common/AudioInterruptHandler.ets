import { avSession } from '@kit.AVSessionKit';
import { TTSManager } from './TTSManager';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from './FileLogger';

/**
 * AudioInterruptHandler — 来电/音频中断处理器
 *
 * 业界最佳实践：监听 AVSession interrupt 事件，
 * 来电时暂停 TTS 播放，通话结束后用户可手动恢复。
 */

const TAG = 'AudioInterruptHandler';
const DOMAIN = 0x9902;

export class AudioInterruptHandler {
  private static instance: AudioInterruptHandler | null = null;
  private tts: TTSManager = TTSManager.getInstance();
  private session: avSession.AVSession | null = null;
  private wasPlayingBeforeInterrupt: boolean = false;

  private constructor() {}

  static getInstance(): AudioInterruptHandler {
    if (!AudioInterruptHandler.instance) {
      AudioInterruptHandler.instance = new AudioInterruptHandler();
    }
    return AudioInterruptHandler.instance;
  }

  /**
   * 绑定 AVSession，注册 interrupt 事件监听。
   * 来电时调用 TTSManager.pause() 暂停播放。
   */
  attach(session: avSession.AVSession): void {
    this.session = session;
    try {
      session.on('play', () => {
        // 系统恢复播放信号（如蓝牙耳机重连）
        try { this.tts.resume(); } catch (e) {
          hilog.error(DOMAIN, TAG, 'play resume failed: %s', String(e));
        }
      });
      session.on('pause', () => {
        // 来电或系统暂停信号
        this.wasPlayingBeforeInterrupt = this.tts.isCurrentlyPlaying();
        try { this.tts.pause(); } catch (e) {
          hilog.error(DOMAIN, TAG, 'interrupt pause failed: %s', String(e));
        }
        FileLogger.getInstance().log(TAG, `interrupt → pause (wasPlaying=${this.wasPlayingBeforeInterrupt})`);
      });
      FileLogger.getInstance().log(TAG, 'attached to AVSession');
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'attach failed: %s', String(e));
    }
  }

  /**
   * 查询中断前是否正在播放（供 UI 决定是否自动恢复）。
   */
  wasPlayingBeforeInterruptEvent(): boolean {
    return this.wasPlayingBeforeInterrupt;
  }

  /**
   * 重置中断状态记录（用于测试）。
   */
  resetInterruptState(): void {
    this.wasPlayingBeforeInterrupt = false;
  }

  /**
   * 解绑，移除事件监听。
   */
  detach(): void {
    if (this.session) {
      try {
        this.session.off('play');
        this.session.off('pause');
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'detach off failed: %s', String(e));
      }
      this.session = null;
    }
  }
}
