import { textToSpeech } from '@kit.CoreSpeechKit';

const PCM_BYTES_PER_MS = 32; // 16000Hz * 1ch * 2 bytes(S16LE) / 1000ms = 32 bytes/ms
const PLAYBACK_SAFETY_MS = 50;

export interface ChunkResult {
  chunks: string[];
  chunkParaMap: number[][];
}

export function splitTextIntoChunks(text: string, maxLen: number): ChunkResult {
  if (maxLen <= 0) return { chunks: [], chunkParaMap: [] };
  const paragraphs = text.split(/\n+/).filter(p => p.trim().length > 0);
  const chunks: string[] = [];
  const chunkParaMap: number[][] = [];

  for (let i = 0; i < paragraphs.length; i++) {
    const para = paragraphs[i].trim();
    const subChunks = para.length > maxLen ? hardSplit(para, maxLen) : [para];
    for (const sc of subChunks) {
      chunks.push(sc);
      chunkParaMap.push([i, i]);
    }
  }
  return { chunks: chunks, chunkParaMap: chunkParaMap };
}
export function hardSplit(text: string, maxLen: number): string[] {
  if (maxLen <= 0) return [text];
  const chunks: string[] = [];
  let pos = 0;
  while (pos < text.length) {
    chunks.push(text.substring(pos, Math.min(pos + maxLen, text.length)));
    pos += maxLen;
  }
  return chunks.length > 0 ? chunks : [text];
}

export function getParagraphIdx(chunkParaMap: number[][], currentChunkIndex: number): number {
  if (currentChunkIndex < 0 || currentChunkIndex >= chunkParaMap.length) return -1;
  return chunkParaMap[currentChunkIndex][0];
}

export function estimatePcmDurationMs(pcmBytes: number): number {
  if (pcmBytes <= 0) return PLAYBACK_SAFETY_MS;
  return Math.ceil(pcmBytes / PCM_BYTES_PER_MS) + PLAYBACK_SAFETY_MS;
}

export function buildSpeakParams(speed: number, volume: number, pitch: number, requestId: string, queueMode: number = 0): textToSpeech.SpeakParams {
  const safeSpeed = Math.max(0.5, Math.min(2.0, speed));
  const extraParam: Record<string, Object> = {
    'queueMode': queueMode,
    'speed': safeSpeed,
    'volume': volume,
    'pitch': pitch,
    'languageContext': 'zh-CN',
    'audioType': 'pcm',
    'soundChannel': 3,
    // 只合成不播报、返回 PCM 流；播放由 PcmAudioRenderer 负责，完成由 PCM 队列判定
    'playType': 0,
  };
  const params: textToSpeech.SpeakParams = { requestId: requestId, extraParams: extraParam };
  return params;
}
