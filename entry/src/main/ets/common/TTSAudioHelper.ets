/**
 * TTSAudioHelper — Audio renderer configuration for TTS playback.
 * Extracted from AVSessionManager for testable pure functions.
 */
import { audio } from '@kit.AudioKit';

/** Stream info configuration for TTS audio rendering. */
export interface TTSRendererStreamInfo {
  samplingRate: audio.AudioSamplingRate;
  channels: audio.AudioChannel;
  sampleFormat: audio.AudioSampleFormat;
  encodingType: audio.AudioEncodingType;
}

/** Renderer info configuration for TTS audio rendering. */
export interface TTSRendererInfo {
  usage: audio.StreamUsage;
  rendererFlags: number;
}

/** Combined audio renderer options for TTS. */
export interface TTSRendererOptions {
  streamInfo: TTSRendererStreamInfo;
  rendererInfo: TTSRendererInfo;
}

/**
 * Build audio renderer options for TTS audiobook playback.
 * Uses 16kHz mono S16LE PCM, STREAM_USAGE_AUDIOBOOK.
 */
export function buildAudioRendererOptions(): TTSRendererOptions {
  const streamInfo: TTSRendererStreamInfo = {
    samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
    channels: audio.AudioChannel.CHANNEL_1,
    sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
    encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW,
  };
  const rendererInfo: TTSRendererInfo = {
    usage: audio.StreamUsage.STREAM_USAGE_AUDIOBOOK,
    rendererFlags: 0,
  };
  return { streamInfo: streamInfo, rendererInfo: rendererInfo };
}
