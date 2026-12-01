/**
 * PCM 播放队列与进度记账（纯逻辑，可离线 UT）。
 *
 * 为什么需要它：系统 TTS 的 onComplete(type=1) 只表示「播报结束」，在 stop()/被打断时也会提前到来，
 * 不能直接据此推进。自渲染后，「这段是否播完」由本类判定：
 *   合成已完成(markSynthesisComplete) + 队列里的 PCM 已被 renderer 全部取走 → 才允许推进。
 *
 * 单位统一用字节；时长换算用 bytesPerMs（采样率×声道×每样本字节/1000）。
 */
export class PcmPlaybackBuffer {
  private chunks: Uint8Array[] = [];
  private headOffset: number = 0;
  private queued: number = 0;
  private played: number = 0;
  private synthDone: boolean = false;
  /** 奇数字节残留：与下一块拼成完整样本 */
  private carry: number = -1;
  private finished: boolean = false;

  /** 合成侧送来一段 PCM；空块直接忽略（不会推进播放进度）。
   *  奇数字节会用 carry 暂存 1 字节，与下一块拼成完整 S16 样本，避免后续所有样本错位。 */
  push(data: ArrayBuffer): void {
    if (data.byteLength <= 0) return;
    const incoming = new Uint8Array(data);
    let merged: Uint8Array = incoming;
    if (this.carry >= 0) {
      merged = new Uint8Array(incoming.length + 1);
      merged[0] = this.carry;
      merged.set(incoming, 1);
      this.carry = -1;
    }
    if (merged.length % 2 === 1) {
      this.carry = merged[merged.length - 1];
      merged = merged.subarray(0, merged.length - 1);
    }
    if (merged.length === 0) return;
    this.chunks.push(merged);
    this.queued += merged.length;
  }

  /** renderer 要数据：最多给 max 字节；可能不足 max（背压由 renderer 决定） */
  take(max: number): Uint8Array {
    if (max <= 0 || this.chunks.length === 0) return new Uint8Array(0);
    const out = new Uint8Array(Math.min(max, this.queued));
    let written = 0;
    while (written < out.length && this.chunks.length > 0) {
      const head = this.chunks[0];
      const avail = head.length - this.headOffset;
      const n = Math.min(avail, out.length - written);
      out.set(head.subarray(this.headOffset, this.headOffset + n), written);
      this.headOffset += n;
      written += n;
      if (this.headOffset >= head.length) {
        this.chunks.shift();
        this.headOffset = 0;
      }
    }
    this.played += written;
    this.queued -= written;
    return out;
  }

  /** 合成侧宣布「这段文本已全部给完」。注意：这不是播放完成。 */
  markSynthesisComplete(): void { this.synthDone = true; }

  /**
   * 下一段开始：只清「本段完成」状态与进度计数，**保留已排队的 PCM**。
   * 连续播放（同一 AudioRenderer 跨段复用）时，上一段的尾音可能还在队列里，
   * 这时清队列会削尾音；清 flags 即可让 checkFinished 重新对下一段生效。
   */
  beginChunk(): void {
    this.synthDone = false;
    this.finished = false;
    this.played = 0;
  }

  /** 只有「合成完成 + 队列被取空」才算这段真正播完；只判一次（finished  latch） */
  checkFinished(): boolean {
    if (this.finished) return true;
    if (this.synthDone && this.queued === 0 && this.chunks.length === 0) {
      this.finished = true;
    }
    return this.finished;
  }

  getQueuedBytes(): number { return this.queued; }
  getPlayedBytes(): number { return this.played; }
  isSynthesisDone(): boolean { return this.synthDone; }
  isFinished(): boolean { return this.finished; }

  reset(): void {
    this.chunks = [];
    this.carry = -1;
    this.headOffset = 0;
    this.queued = 0;
    this.played = 0;
    this.synthDone = false;
    this.finished = false;
  }
}

/** 16kHz / 单声道 / S16LE 时的每毫秒字节数；其它格式用同一公式换算 */
export function pcmBytesPerMs(sampleRate: number, channels: number, bytesPerSample: number): number {
  if (sampleRate <= 0 || channels <= 0 || bytesPerSample <= 0) return 0;
  return (sampleRate * channels * bytesPerSample) / 1000;
}

/** 已播毫秒（按真实交给 renderer 的字节数算，不按文本长度估算） */
export function playedMs(playedBytes: number, bytesPerMs: number): number {
  if (bytesPerMs <= 0) return 0;
  return Math.floor(playedBytes / bytesPerMs);
}
