import { audio } from '@kit.AudioKit';

export interface TTSRendererStreamInfo {
  samplingRate: audio.AudioSamplingRate;
  channels: audio.AudioChannel;
  sampleFormat: audio.AudioSampleFormat;
  encodingType: audio.AudioEncodingType;
}

export interface TTSRendererInfo {
  usage: audio.StreamUsage;
  rendererFlags: number;
}

export interface TTSRendererOptions {
  streamInfo: TTSRendererStreamInfo;
  rendererInfo: TTSRendererInfo;
}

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
