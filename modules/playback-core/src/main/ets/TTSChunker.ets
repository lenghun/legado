import { textToSpeech } from '@kit.CoreSpeechKit';

const PCM_BYTES_PER_MS = 32; // 16000Hz * 1ch * 2 bytes(S16LE) / 1000ms = 32 bytes/ms
const PLAYBACK_SAFETY_MS = 50;

export interface ChunkResult {
  chunks: string[];
  chunkParaMap: number[][];
}

/** 合并阈值：连续短段落攒到这个字数才切一段。只对真实章节（长文本）启用。 */
export const MIN_CHUNK_CHARS = 60;

/**
 * @param minChars 0 = 逐段切（旧契约，单元测试与小文本）；>0 时把连续短段落攒到该字数再切。
 *   TTSManager 对真实章节（>=300 字）传 MIN_CHUNK_CHARS：对白密集的短段落不再各自重建一次合成请求。
 */
export function splitTextIntoChunks(text: string, maxLen: number, minChars: number = 0): ChunkResult {
  if (maxLen <= 0) return { chunks: [], chunkParaMap: [] };
  const paragraphs = text.split(/\n+/).filter(p => p.trim().length > 0);
  const chunks: string[] = [];
  const chunkParaMap: number[][] = [];
  if (minChars <= 0) {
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

  let pending: string[] = [];
  let pendingLen = 0;
  let startPara = 0;
  let endPara = 0;
  const flush = (): void => {
    if (pending.length === 0) return;
    chunks.push(pending.join('\n'));
    chunkParaMap.push([startPara, endPara]);
    pending = [];
    pendingLen = 0;
  };

  for (let i = 0; i < paragraphs.length; i++) {
    const para = paragraphs[i].trim();
    if (para.length > maxLen) {
      flush();
      for (const sc of hardSplit(para, maxLen)) {
        chunks.push(sc);
        chunkParaMap.push([i, i]);
      }
      continue;
    }
    if (pending.length > 0 && pendingLen + 1 + para.length > maxLen) { flush(); }
    if (pending.length === 0) { startPara = i; }
    pendingLen += (pending.length > 0 ? 1 : 0) + para.length;
    pending.push(para);
    endPara = i;
    if (pendingLen >= minChars) { flush(); }
  }
  flush();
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
