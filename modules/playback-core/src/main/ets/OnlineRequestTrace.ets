/**
 * OnlineRequestTrace.ets — 在线 TTS 的「接口请求记录」。
 *
 * 为什么需要（真机 2026-12-10）：主地址 `tts.coldsoul.net` 连续超时，但日志里
 * 只有 `[http] fail code=2300028 ... chars=43`，成功行连 reqId 都没有——
 * 事后只能反推「这几段到底发了几次、每次等了多久、最后是成功还是放弃」。
 *
 * 每次请求都留一条：序号、时刻、端点（主/备）、字数、耗时、结果。
 * 一份进日志（`[req#N] start` / `[req#N] done`），一份留在环形缓冲里给设置页看。
 * 纯逻辑，无 ohos 依赖，可被 node UT 直接加载。
 */

/** 环形缓冲容量：够看清「最近这几次到底怎么了」，又不至于占内存。 */
export const REQUEST_TRACE_CAPACITY: number = 24;

export interface TtsRequestEntry {
  /** 自增序号，与日志里的 `[req#N]` 对齐。 */
  seq: number;
  /** 发起时刻（HH:MM:SS）。 */
  clock: string;
  /** 目标 host（不带路径，避免记录被长 URL 撑爆）。 */
  host: string;
  chars: number;
  costMs: number;
  ok: boolean;
  /** 成功时为 0；失败是 http 错误码或 HTTP 状态码。 */
  code: number;
  /** 预取请求（成功只写日志，失败不打断当前段）。 */
  prefetch: boolean;
  /** 走的备用地址。 */
  backup: boolean;
}

/** 时刻口径与日志一致：HH:MM:SS。 */
export function traceClock(d: Date): string {
  const h = String(d.getHours()).padStart(2, '0');
  const m = String(d.getMinutes()).padStart(2, '0');
  const s = String(d.getSeconds()).padStart(2, '0');
  return `${h}:${m}:${s}`;
}

/** 耗时口径：1 秒以内报毫秒，超过报一位小数的秒（服务端正常时是 2~6 秒）。 */
export function formatCost(costMs: number): string {
  if (!(costMs > 0)) { return '0ms'; }
  if (costMs < 1000) { return `${Math.round(costMs)}ms`; }
  return `${(costMs / 1000).toFixed(1)}s`;
}

/** 设置页一行：`15:23:57 主 43字 4.9s 失败 2300028`。 */
export function describeRequestEntry(e: TtsRequestEntry): string {
  const side: string = e.backup ? '备' : '主';
  const tag: string = e.prefetch ? '预取' : '当前';
  const result: string = e.ok ? '成功' : `失败 ${e.code}`;
  return `${e.clock} ${side} ${tag} ${e.chars}字 ${formatCost(e.costMs)} ${result}`;
}

/** 最近 N 次的一句话概览（成功率），设置页标题旁边用。 */
export function requestTraceSummary(entries: TtsRequestEntry[]): string {
  if (entries.length === 0) { return '还没有请求'; }
  let ok: number = 0;
  for (let i: number = 0; i < entries.length; i++) {
    if (entries[i].ok) { ok++; }
  }
  const rate: number = Math.round((ok / entries.length) * 100);
  return `最近 ${entries.length} 次：${ok} 成功 / ${entries.length - ok} 失败（${rate}%）`;
}

/** 只留最近 capacity 条，满了从最旧的丢。 */
export class TtsRequestTrace {
  private items: TtsRequestEntry[] = [];
  private seq: number = 0;
  private capacity: number;

  constructor(capacity: number = REQUEST_TRACE_CAPACITY) {
    this.capacity = capacity > 0 ? capacity : REQUEST_TRACE_CAPACITY;
  }

  /** 发起时就取号：序号与日志 `[req#N]` 必须一致，否则对不上账。 */
  nextSeq(): number {
    this.seq++;
    return this.seq;
  }

  push(e: TtsRequestEntry): void {
    this.items.push(e);
    while (this.items.length > this.capacity) { this.items.shift(); }
  }

  list(): TtsRequestEntry[] { return this.items; }

  /** 最新的在前（设置页直接从上往下读）。 */
  lines(max: number = this.capacity): string[] {
    const out: string[] = [];
    for (let i: number = this.items.length - 1; i >= 0 && out.length < max; i--) {
      out.push(describeRequestEntry(this.items[i]));
    }
    return out;
  }

  summary(): string { return requestTraceSummary(this.items); }

  size(): number { return this.items.length; }

  clear(): void { this.items = []; }
}

/** 进程内唯一实例：引擎写、设置页读（诊断数据，不参与播放状态）。 */
export const onlineRequestTrace: TtsRequestTrace = new TtsRequestTrace();
