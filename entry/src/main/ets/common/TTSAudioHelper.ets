/**
 * TTSAudioHelper — AudioRenderer setup for TTS playback.
 * Extracted from TTSManager: distinct responsibility (audio output config) vs
 * TTS engine management. Keeps STREAM_USAGE_AUDIOBOOK config isolated.
 */
import { audio } from '@kit.AudioKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'TTSAudioHelper';
const DOMAIN = 0x9902;

/** Build AudioRendererOptions for AUDIOBOOK stream. Pure function for testability. */
export function buildAudioRendererOptions(): audio.AudioRendererOptions {
  return {
    streamInfo: {
      samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
      channels: audio.AudioChannel.CHANNEL_1,
      sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
      encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW,
    },
    rendererInfo: { usage: audio.StreamUsage.STREAM_USAGE_AUDIOBOOK, rendererFlags: 0 },
  };
}

/**
 * Create AudioRenderer for AUDIOBOOK stream + attach stateChange listener + start.
 * Returns the started renderer. Caller owns lifecycle (pause/stop/release).
 */
export async function createAudiobookRenderer(onStateChange: (state: audio.AudioState) => void): Promise<audio.AudioRenderer> {
  const options = buildAudioRendererOptions();
  const renderer = await audio.createAudioRenderer(options);
  renderer.on('stateChange', onStateChange);
  await renderer.start();
  hilog.info(DOMAIN, TAG, 'AudioRenderer(AUDIOBOOK) created + started');
  return renderer;
}
