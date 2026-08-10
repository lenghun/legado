/**
 * TTSChunker — pure functions extracted from TTSManager for testable
 * text chunking, param building, and PCM duration estimation.
 * No side effects, no `this`, safe to call from tests.
 */
import { textToSpeech } from '@kit.CoreSpeechKit';

const PCM_BYTES_PER_MS = 32; // 16000Hz * 1ch * 2 bytes(S16LE) / 1000ms = 32 bytes/ms
const PLAYBACK_SAFETY_MS = 50;

export interface ChunkResult {
  chunks: string[];
  chunkParaMap: number[][];
}

/**
 * Split text into chunks — ONE paragraph per chunk.
 * Each paragraph gets its own chunk so onStart/onComplete fires per paragraph,
 * enabling accurate highlight sync. Paragraphs >maxLen are hard-split.
 */
export function splitTextIntoChunks(text: string, maxLen: number): ChunkResult {
  const paragraphs = text.split(/\n+/).filter(p => p.trim().length > 0);
  const chunks: string[] = [];
  const chunkParaMap: number[][] = [];
  const PAUSE_TAG = '[p300]';

  for (let i = 0; i < paragraphs.length; i++) {
    const para = paragraphs[i].trim();
    // 先切纯文本（预留标签空间），再对每个子块追加标签（修复标签被切断 bug）
    const maxTextLen = maxLen - PAUSE_TAG.length;
    const subChunks = para.length > maxTextLen ? hardSplit(para, maxTextLen) : [para];
    for (const sc of subChunks) {
      chunks.push(sc + PAUSE_TAG);
      chunkParaMap.push([i, i]);
    }
  }
  return { chunks: chunks, chunkParaMap: chunkParaMap };
}

// ponytail: char-boundary split — simplest guarantee no chunk exceeds limit.
// Ceiling: O(n) chars, no paragraph-aware boundary; upgrade to sentence-boundary if TTS cuts mid-sentence audibly.
export function hardSplit(text: string, maxLen: number): string[] {
  const chunks: string[] = [];
  let pos = 0;
  while (pos < text.length) {
    chunks.push(text.substring(pos, Math.min(pos + maxLen, text.length)));
    pos += maxLen;
  }
  return chunks.length > 0 ? chunks : [text];
}

/** Returns paragraph index for current chunk, or -1 if out of range. */
export function getParagraphIdx(chunkParaMap: number[][], currentChunkIndex: number): number {
  if (currentChunkIndex < 0 || currentChunkIndex >= chunkParaMap.length) return -1;
  return chunkParaMap[currentChunkIndex][0];
}

/** Estimate PCM playback duration in ms from byte count. 16000Hz/1ch/S16LE = 32 bytes/ms. */
export function estimatePcmDurationMs(pcmBytes: number): number {
  if (pcmBytes <= 0) return PLAYBACK_SAFETY_MS;
  return Math.ceil(pcmBytes / PCM_BYTES_PER_MS) + PLAYBACK_SAFETY_MS;
}

/** Build SpeakParams for a chunk. playType:1 = 系统播放（v2 事件驱动）。
 *  queueMode: 0=FLUSH(替换当前), 1=QUEUE(预热排队)
 */
export function buildSpeakParams(speed: number, volume: number, pitch: number, requestId: string, queueMode: number = 0): textToSpeech.SpeakParams {
  // 防御性 clamp — 调用方 setSpeed 已 clamp，但直接调用 buildSpeakParams 时需保护
  const safeSpeed = Math.max(0.5, Math.min(2.0, speed));
  const extraParam: Record<string, Object> = {
    'queueMode': queueMode,
    'speed': safeSpeed,
    'volume': volume,
    'pitch': pitch,
    'languageContext': 'zh-CN',
    'audioType': 'pcm',
    'soundChannel': 3,
    'playType': 1, // v2: 1 = 系统播放，onComplete type=1 = 朗读完成
  };
  const params: textToSpeech.SpeakParams = { requestId: requestId, extraParams: extraParam };
  return params;
}
