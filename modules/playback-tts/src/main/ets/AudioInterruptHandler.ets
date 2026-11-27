import { audio } from '@kit.AudioKit';
import { TTSManager } from './TTSManager';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from '@audiobook/shared-infra';

/**
 * AudioInterruptHandler — 系统级音频焦点中断处理器
 *
 * 监听 AudioRenderer.on('audioInterrupt') 事件，
 * 其他App（抖音/网易云）抢音频焦点时暂停TTS，
 * 焦点恢复时只有中断前在播放才恢复。
 */

const TAG = 'AudioInterruptHandler';
const DOMAIN = 0x9902;

export class AudioInterruptHandler {
  private static instance: AudioInterruptHandler | null = null;
  private tts: TTSManager = TTSManager.getInstance();
  private renderer: audio.AudioRenderer | null = null;
  private wasPlayingBeforeInterrupt: boolean = false;
  private isAttached: boolean = false;

  private constructor() {}

  static getInstance(): AudioInterruptHandler {
    if (!AudioInterruptHandler.instance) {
      AudioInterruptHandler.instance = new AudioInterruptHandler();
    }
    return AudioInterruptHandler.instance;
  }

  /**
   * 绑定 AudioRenderer，注册 audioInterrupt 事件监听。
   * 其他App抢焦点时暂停TTS，焦点恢复时恢复（仅当中断前在播放）。
   */
  attach(renderer: audio.AudioRenderer): void {
    if (this.isAttached) {
      FileLogger.getInstance().log(TAG, 'attach: already attached, skip');
      return;
    }
    this.renderer = renderer;
    try {
      renderer.on('audioInterrupt', (info: audio.InterruptEvent) => {
        this.handleInterrupt(info);
      });
      this.isAttached = true;
      FileLogger.getInstance().logCritical(TAG, 'attached to AudioRenderer (audioInterrupt)');
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'attach failed: %s', String(e));
      FileLogger.getInstance().logCritical(TAG, `attach failed: ${String(e)}`);
    }
  }

  /**
   * 处理音频中断事件。
   */
  private handleInterrupt(info: audio.InterruptEvent): void {
    switch (info.hintType) {
      case audio.InterruptHint.INTERRUPT_HINT_PAUSE:
        // 其他App抢了焦点 → 记录中断前状态 → 暂停TTS
        this.wasPlayingBeforeInterrupt = this.tts.isCurrentlyListening();
        try { this.tts.pause(); } catch (e) {
          hilog.error(DOMAIN, TAG, 'interrupt PAUSE tts.pause failed: %s', String(e));
        }
        FileLogger.getInstance().logCritical(TAG,
          `audioInterrupt PAUSE (wasListening=${this.wasPlayingBeforeInterrupt})`);
        FileLogger.getInstance().logEvent('ST', 'PLAYING', 'PAUSED_SYSTEM', 'SYSTEM', 'interrupt_Pause',
          `wasListening=${this.wasPlayingBeforeInterrupt}`);
        break;

      case audio.InterruptHint.INTERRUPT_HINT_RESUME:
        // 焦点恢复 → 从暂停位置继续播放（走resume）
        if (this.wasPlayingBeforeInterrupt) {
          FileLogger.getInstance().logEvent('ST', 'PAUSED_SYSTEM', 'PLAYING', 'SYSTEM', 'interrupt_Resume',
            'wasPlaying=true');
          try { this.tts.resume(); } catch (e) {
            hilog.error(DOMAIN, TAG, 'interrupt RESUME tts.resume failed: %s', String(e));
          }
          FileLogger.getInstance().logCritical(TAG, `audioInterrupt RESUME → tts.resume (wasPlaying=true)`);
        } else {
          FileLogger.getInstance().log(TAG, `audioInterrupt RESUME → skip (wasPlaying=false)`);
        }
        break;

      case audio.InterruptHint.INTERRUPT_HINT_STOP:
        // 强制停止 → 暂停TTS，不记录恢复
        this.wasPlayingBeforeInterrupt = false;
        try { this.tts.pause(); } catch (e) {
          hilog.error(DOMAIN, TAG, 'interrupt STOP tts.pause failed: %s', String(e));
        }
        FileLogger.getInstance().logCritical(TAG, 'audioInterrupt STOP → tts.pause');
        break;

      case audio.InterruptHint.INTERRUPT_HINT_DUCK: {
        // 系统压低音量(锁屏省电策略主嫌疑)——取证日志Critical级,带激活session状态
        const duckWasPlaying = this.tts.isCurrentlyListening();
        FileLogger.getInstance().logCritical(TAG,
          `audioInterrupt DUCK received (wasListening=${duckWasPlaying}) — system ducking our stream`);
        // 事件溯源: DUCK只压音量不播停（EV留痕 + wasPlaying时ST记DUCKED，不误报暂停）
        FileLogger.getInstance().logEvent('EV', 'interruptHint_DUCK', '', 'SYSTEM', 'interrupt_Duck',
          `wasPlaying=${duckWasPlaying} 保持播放只压音量`);
        if (duckWasPlaying) {
          FileLogger.getInstance().logEvent('ST', 'PLAYING', 'DUCKED', 'SYSTEM', 'interrupt_Duck',
            `wasPlaying=${duckWasPlaying}`);
        }
        break;
      }

      case audio.InterruptHint.INTERRUPT_HINT_UNDUCK: {
        // 系统恢复音量——只记录不恢复播放（duck只影响音量）
        const unduckWasPlaying = this.tts.isCurrentlyListening();
        FileLogger.getInstance().logCritical(TAG,
          `audioInterrupt UNDUCK received — count-only (no resume: duck only affects volume)`);
        FileLogger.getInstance().logEvent('EV', 'interruptHint_UNDUCK', '', 'SYSTEM', 'interrupt_UnDuck',
          `wasPlaying=${unduckWasPlaying} 音量恢复仅取证`);
        if (unduckWasPlaying) {
          FileLogger.getInstance().logEvent('ST', 'DUCKED', 'PLAYING', 'SYSTEM', 'interrupt_UnDuck',
            `wasPlaying=${unduckWasPlaying}`);
        }
        break;
      }

      default:
        FileLogger.getInstance().log(TAG, `audioInterrupt hintType=${info.hintType} (unhandled)`);
        break;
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
   * 设置中断前播放状态（用于测试模拟）。
   */
  setWasPlayingForTest(value: boolean): void {
    this.wasPlayingBeforeInterrupt = value;
  }

  /**
   * 测试用：直接调用中断处理逻辑（绕过AudioRenderer事件监听）。
   * 用于UT验证PAUSE/RESUME/STOP行为。
   */
  handleInterruptForTest(info: audio.InterruptEvent): void {
    this.handleInterrupt(info);
  }

  /**
   * 查询是否已绑定（用于测试）。
   */
  isHandlerAttached(): boolean {
    return this.isAttached;
  }

  /**
   * 解绑，移除 audioInterrupt 事件监听。
   */
  detach(): void {
    if (this.renderer && this.isAttached) {
      try {
        this.renderer.off('audioInterrupt');
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'detach off failed: %s', String(e));
        FileLogger.getInstance().log(TAG, `detach off failed: ${String(e)}`);
      }
      this.renderer = null;
      this.isAttached = false;
      FileLogger.getInstance().logCritical(TAG, 'detached from AudioRenderer');
    }
  }
}
