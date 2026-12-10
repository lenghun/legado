import { audio } from '@kit.AudioKit';
import { TTSManager } from './TTSManager';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from '@audiobook/shared-infra';
import { InterruptHintKind } from '@audiobook/playback-core';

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
  /** 每条发声流各自注册：保活流是 silent-mix 不参与焦点仲裁，收不到中断；真正发声的流必须单独挂。 */
  private renderers: audio.AudioRenderer[] = [];
  private wasPlayingBeforeInterrupt: boolean = false;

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
    if (this.renderers.indexOf(renderer) >= 0) {
      FileLogger.getInstance().log(TAG, 'attach: renderer already registered, skip');
      return;
    }
    try {
      renderer.on('audioInterrupt', (info: audio.InterruptEvent) => {
        this.handleInterrupt(info);
      });
      this.renderers.push(renderer);
      FileLogger.getInstance().logCritical(TAG,
        `attached to AudioRenderer (audioInterrupt), total=${this.renderers.length}`);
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
        // 其他App抢了焦点 → 记录中断前状态 → 暂停TTS并开启焦点探测
        this.wasPlayingBeforeInterrupt = this.tts.isCurrentlyListening();
        try { this.tts.handleSystemInterrupt(InterruptHintKind.PAUSE); } catch (e) {
          hilog.error(DOMAIN, TAG, 'interrupt PAUSE handleSystemInterrupt failed: %s', String(e));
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
          try { this.tts.handleSystemInterrupt(InterruptHintKind.RESUME); } catch (e) {
            hilog.error(DOMAIN, TAG, 'interrupt RESUME handleSystemInterrupt failed: %s', String(e));
          }
          FileLogger.getInstance().logCritical(TAG, `audioInterrupt RESUME → tts.resume (wasPlaying=true)`);
        } else {
          FileLogger.getInstance().log(TAG, `audioInterrupt RESUME → skip (wasPlaying=false)`);
        }
        break;

      case audio.InterruptHint.INTERRUPT_HINT_STOP:
        // 来电/播报抢焦点会发 STOP 且不补 RESUME：先让 TTS 记住要续读并开启探测，
        // 再清掉旧标志（设备 UT 仍按旧语义断言 wasPlayingBeforeInterrupt=false）。
        try { this.tts.handleSystemInterrupt(InterruptHintKind.STOP); } catch (e) {
          hilog.error(DOMAIN, TAG, 'interrupt STOP handleSystemInterrupt failed: %s', String(e));
        }
        this.wasPlayingBeforeInterrupt = false;
        FileLogger.getInstance().logCritical(TAG, 'audioInterrupt STOP → pause + watch focus (no RESUME hint)');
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
    return this.renderers.length > 0;
  }

  /**
   * 解绑：传 renderer 只摘它自己的监听；不传才摘全部（release/shutdown）。
   * 一条流结束绝不能把其它流（尤其保活流）的中断监听一起摘掉。
   */
  detach(renderer?: audio.AudioRenderer): void {
    if (renderer) {
      this.detachOne(renderer);
      return;
    }
    for (let i: number = this.renderers.length - 1; i >= 0; i--) {
      this.detachOne(this.renderers[i]);
    }
  }

  private detachOne(renderer: audio.AudioRenderer): void {
    const idx: number = this.renderers.indexOf(renderer);
    if (idx < 0) { return; }
    try {
      renderer.off('audioInterrupt');
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'detach off failed: %s', String(e));
      FileLogger.getInstance().log(TAG, `detach off failed: ${String(e)}`);
    }
    this.renderers.splice(idx, 1);
    FileLogger.getInstance().logCritical(TAG,
      `detached from AudioRenderer, remaining=${this.renderers.length}`);
  }
}
