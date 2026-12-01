/**
 * TxtStreamFlow —— 本地 TXT 导入的纯逻辑：分块流式解码 + 行游标扫描。
 *
 * 为什么单独拆出这个文件：fileIo / util.TextDecoder 在 Node UT 环境不可用
 * （tests/node 的系统能力 stub 只会抛错），把不依赖任何系统能力的算法放这里，
 * Node 侧就能直接加载并针对"多字节字符跨块边界""尾部目录""几十万行"等边界做断言；
 * LocalBookImportController 只负责读字节和创建解码器，TxtParser 只负责按行切章节。
 */

/** 单块解码回调：stream=true 表示后面还有数据块，解码器需缓存不完整的多字节尾字节。 */
export type ChunkDecodeFn = (input: Uint8Array, stream: boolean) => string;

// 为什么做成模块级常量：finish() 需要一次 stream=false 的冲刷调用，
// 复用同一个 0 长度 Uint8Array，避免每次导入 TXT 都新建一个小对象。
const EMPTY_BYTES: Uint8Array = new Uint8Array(0);

/**
 * 分块解码累加器。
 *
 * 为什么先 push 到数组、最后 join('')：逐块 `content += piece` 在几十万字的长书上
 * 是 O(n²) 的字符串复制（每块都要重建整串）；数组收集 + 一次 join 是 O(n)。
 * 为什么 push 时就解码而不是缓存字节：读缓冲 ArrayBuffer 会被下一块覆盖，
 * 立即解码可以保证不拷贝字节、不回读文件，峰值只多一个固定大小的读缓冲。
 * 为什么每块都传 stream=true：UTF-8 中文 3 字节、GBK 中文 2 字节、emoji 4 字节，
 * 都可能正好被块边界切断；stream=true 会让解码器内部缓存不完整尾字节，等下一块拼上再输出。
 */
export class ChunkedTextDecoder {
  private pieces: string[] = [];
  private decode: ChunkDecodeFn;

  constructor(decode: ChunkDecodeFn) {
    this.decode = decode;
  }

  push(chunk: Uint8Array): void {
    if (chunk.length === 0) {
      return;
    }
    this.pieces.push(this.decode(chunk, true));
  }

  /**
   * 冲刷解码器内部残留的不完整字节并返回完整 content。
   * 为什么末尾必须用 stream=false 调一次：不完整字节序列（如被截断的半个汉字）
   * 在 stream=true 时会被缓存而不输出，只有非流式调用才会把它按替换字符吐出；
   * 这与旧实现"整文件一次性解码"的收尾语义一致。调用后本对象不可复用。
   */
  finish(): string {
    this.pieces.push(this.decode(EMPTY_BYTES, false));
    const content = this.pieces.join('');
    this.pieces = [];
    return content;
  }
}

/**
 * 旧的编码探测判定：把首块按 UTF-8 试解码，前 1000 个字符里 U+FFFD 超过 10 个就判为 GBK。
 * 为什么把它搬成纯函数：探测阈值是"行为契约"的一部分，Node UT 可以直接锁住它，
 * 避免以后调整分块大小/探测长度时悄悄改了编码判定。
 */
export function looksLikeGbk(probeText: string): boolean {
  let replacementCount = 0;
  const limit = probeText.length < 1000 ? probeText.length : 1000;
  for (let i = 0; i < limit; i++) {
    if (probeText.charCodeAt(i) === 0xFFFD) {
      replacementCount++;
    }
  }
  return replacementCount > 10;
}

// ---------------------------------------------------------------------------
// 行游标工具：用字符偏移代替"按换行符全量切分"产生的整份行数组。
// 语义必须与按换行符切分完全一致：行不含 '\n'，但保留行尾可能存在的 '\r'（调用方 trim 处理）。
// ---------------------------------------------------------------------------

/** 返回从 lineStart 开始的这一行结束位置（'\n' 的下标；无换行则为 content.length）。 */
export function lineEndAt(content: string, lineStart: number): number {
  const newlineIndex = content.indexOf('\n', lineStart);
  return newlineIndex < 0 ? content.length : newlineIndex;
}

/** 最后一行（可能是尾部空行）的起始偏移；空串返回 0。 */
export function lastLineStart(content: string): number {
  const newlineIndex = content.lastIndexOf('\n');
  return newlineIndex < 0 ? 0 : newlineIndex + 1;
}

/**
 * 上一行的起始偏移，没有上一行时返回 -1。
 * 注意搜索起点是 lineStart - 2：lineStart - 1 处是上一行的换行符本身，
 * 从那里往前找会命中同一个换行符，把"上一行"错算成自己。
 * 另外 lineStart === 1 时上一行必定是第 0 行（内容以 '\n' 开头），
 * 必须直接返回 0：lastIndexOf 的 position 取负数会被当成 0，
 * 那样会把索引 0 的换行符又匹配回来，导致游标原地打转。
 */
export function previousLineStart(content: string, lineStart: number): number {
  if (lineStart <= 0) {
    return -1;
  }
  if (lineStart === 1) {
    return 0;
  }
  const newlineIndex = content.lastIndexOf('\n', lineStart - 2);
  return newlineIndex < 0 ? 0 : newlineIndex + 1;
}

/**
 * 从 lineStart 往回数 back 行的起始偏移；不足 back 行时返回第 0 行（偏移 0）。
 * 对应旧实现里的 `i - 10 >= 0 ? i - 10 : 0`。
 */
export function lineStartBack(content: string, lineStart: number, back: number): number {
  let pos = lineStart;
  for (let i = 0; i < back; i++) {
    const prev = previousLineStart(content, pos);
    if (prev < 0) {
      return 0;
    }
    pos = prev;
  }
  return pos;
}
