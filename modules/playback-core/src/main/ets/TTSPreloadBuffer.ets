import { splitTextIntoChunks } from './TTSChunker';
import { SpeechUnitPlan } from './SpeechUnits';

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

  /**
   * @param minChars 必须与 `TTSManager.speak` 用的合并阈值一致。
   *   不一致的后果很隐蔽：预读队列按「逐段切」、speak 按「攒到 60 字切」，
   *   同一页文本切出来的首段文本不同 → 缓存键不同 → 预热全部落空，翻页照样等一次合成。
   */
  load(text: string, token: string, maxChunkLength: number, minChars: number = 0): void {
    if (!text || text.length === 0) { this.clear(); return; }
    const r = splitTextIntoChunks(text, maxChunkLength, minChars);
    this.chunks = r.chunks;
    this.chunkParaMap = r.chunkParaMap;
    this.token = token;
  }

  /**
   * 用「完整段落单元」装填（当前主路径）：单元已由 SpeechUnits 还原成整段，
   * 这里不再做任何切分，只需把行号映射搬过来供高亮换算。
   */
  loadPlan(plan: SpeechUnitPlan, token: string): void {
    if (plan.units.length === 0) { this.clear(); return; }
    this.chunks = plan.units;
    this.chunkParaMap = plan.unitLines.map((line: number): number[] => [line, line]);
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

  /**
   * 非消费读取队首若干段：给「本页最后几段播的时候顺手把下一页首段音频也预取」用。
   * 不消费是为了保持 take(token) 的语义不变——翻页时那批段仍要整批交给下一页朗读。
   */
  peek(maxCount: number): string[] {
    if (maxCount <= 0 || this.chunks.length === 0) { return []; }
    return this.chunks.slice(0, Math.min(maxCount, this.chunks.length));
  }

  size(): number { return this.chunks.length; }
}
