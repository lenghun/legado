import { audio } from '@kit.AudioKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from '@audiobook/shared-infra';

const TAG = 'AudioFocusProbe';
const DOMAIN = 0x9902;
/** 拿到焦点后观察一小会儿：STOP/PAUSE/DUCK 都说明还有别的语音在用，不能抢读。 */
const OBSERVE_MS: number = 250;
const PROBE_VOLUME: number = 0.001;

/** 焦点探测端口：UT 可注入假实现，生产走临时静音 AudioRenderer。 */
export interface FocusProbe {
  probe(): Promise<boolean>;
}

function busyHint(hint: audio.InterruptHint): boolean {
  return hint === audio.InterruptHint.INTERRUPT_HINT_PAUSE
    || hint === audio.InterruptHint.INTERRUPT_HINT_STOP
    || hint === audio.InterruptHint.INTERRUPT_HINT_DUCK;
}

/**
 * 被来电/语音播报打断后，系统不会给 STOP 后的流补 RESUME。
 * 这里临时起一条静音 AUDIOBOOK 流试探焦点：start 成功且观察期无打断 = 对方已说完；
 * 用完立刻释放，真正的朗读仍走 TTSManager 的整链全量重置。
 */
export class AudioFocusProbe implements FocusProbe {
  async probe(): Promise<boolean> {
    let renderer: audio.AudioRenderer | null = null;
    let busy: boolean = false;
    let writer: ((data: ArrayBuffer) => void) | null = null;
    try {
      renderer = await audio.createAudioRenderer({
        streamInfo: {
          samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
          channels: audio.AudioChannel.CHANNEL_1,
          sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
          encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW,
        },
        rendererInfo: { usage: audio.StreamUsage.STREAM_USAGE_AUDIOBOOK, rendererFlags: 0 },
      });
      renderer.on('audioInterrupt', (info: audio.InterruptEvent): void => {
        if (busyHint(info.hintType)) { busy = true; }
      });
      writer = (data: ArrayBuffer): void => { new Uint8Array(data).fill(0); };
      renderer.on('writeData', writer);
      await renderer.setVolume(PROBE_VOLUME);
      await renderer.start();
      await new Promise<void>((resolve: () => void): void => {
        setTimeout((): void => { resolve(); }, OBSERVE_MS);
      });
      return !busy;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'probe failed (focus busy): %s', String(e));
      return false;
    } finally {
      if (renderer) {
        try { renderer.off('audioInterrupt'); } catch (e) { hilog.warn(DOMAIN, TAG, 'off interrupt: %s', String(e)); }
        if (writer) {
          try { renderer.off('writeData', writer); } catch (e) { hilog.warn(DOMAIN, TAG, 'off writeData: %s', String(e)); }
        }
        try {
          await renderer.stop();
          await renderer.release();
        } catch (e) {
          // STOP 期间系统可能已经停掉这条试探流，stop/release 拒绝属正常路径。
          FileLogger.getInstance().log(TAG, `probe release: ${String(e)}`);
        }
      }
    }
  }
}
