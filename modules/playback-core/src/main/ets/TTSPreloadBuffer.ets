import { splitTextIntoChunks } from './TTSChunker';

export interface PreloadTake {
  status: 'empty' | 'mismatch' | 'ok';
  chunks: string[];
  chunkParaMap: number[][];
}

/** 下一页预加载缓冲：token 不匹配时整批丢弃，避免页码错位读到上一页。 */
export class TTSPreloadBuffer {
  private chunks: string[] = [];
  private chunkParaMap: number[][] = [];
  private token: string = '';

  load(text: string, token: string, maxChunkLength: number): void {
    if (!text || text.length === 0) { this.clear(); return; }
    const r = splitTextIntoChunks(text, maxChunkLength);
    this.chunks = r.chunks;
    this.chunkParaMap = r.chunkParaMap;
    this.token = token;
  }

  clear(): void {
    this.chunks = [];
    this.chunkParaMap = [];
    this.token = '';
  }

  take(token: string): PreloadTake {
    if (this.chunks.length === 0) { return { status: 'empty', chunks: [], chunkParaMap: [] }; }
    if (token !== '' && this.token !== '' && token !== this.token) {
      const out: PreloadTake = { status: 'mismatch', chunks: [], chunkParaMap: [] };
      this.clear();
      return out;
    }
    const out: PreloadTake = { status: 'ok', chunks: this.chunks, chunkParaMap: this.chunkParaMap };
    this.clear();
    return out;
  }
}
