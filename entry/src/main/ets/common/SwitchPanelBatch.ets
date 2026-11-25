/**
 * SwitchPanelBatch.ets — 换源面板「逐源回调 → 批量落表」的攒批与写回（纯逻辑，可离线单测）
 *
 * 为什么独立：换源/刷新按源逐个回调（真机实测一次刷新 249 次），逐条 setState 会把 UI 卡住，
 * 所以页面用 120ms 窗口把散落回调合并成一次整表重建。**窗口本身仍归页面的 TimerRegistry**
 * （时序不动），这里只负责「窗口里攒了什么、怎么落到 sourceOptions」——以前这段是
 * Map<string, string[]> 手工编码（'1'/'0'/String(n)/parseInt）且和 UI 混在一起，离线无从回归。
 */
import { SourceOption, SwitchSourceManager, sortSourceOptionsFlocked } from './SwitchSourceManager';

/** 一次逐源回调的结果（字段顺序与 SwitchSourceManager 的 onUpdate 回调一致） */
export interface SwitchUpdate {
  url: string;
  status: string;
  isAssociated: boolean;
  chapterCount: number;
  lastChapter: string;
}

/**
 * 攒批缓冲：同一 url 在窗口内多次回调**后者覆盖前者**（只留最终态）；
 * 条目顺序 = 首次入队顺序（与旧 Map 实现一致；落表后还会重排序，顺序只影响同一帧的写入次数）。
 */
export class SwitchUpdateBuffer {
  private pending: Map<string, SwitchUpdate> = new Map<string, SwitchUpdate>();

  enqueue(u: SwitchUpdate): void {
    this.pending.set(u.url, u);
  }

  size(): number {
    return this.pending.size;
  }

  /** 取出并清空：返回快照，窗口内新到的回调留到下一轮，不会被这次清掉 */
  drain(): SwitchUpdate[] {
    if (this.pending.size === 0) { return []; }
    const out: SwitchUpdate[] = [];
    this.pending.forEach((u: SwitchUpdate): void => { out.push(u); });
    this.pending = new Map<string, SwitchUpdate>();
    return out;
  }
}

/**
 * 把一条逐源结果写回面板源行：按 url 定位（回调可能因重排序漂移，不能用下标），
 * 更新状态后重排序。url 不在表里返回**原数组**（同一引用），调用方可以直接赋值而不触发重渲染。
 * 未传的字段保留旧值（「命中」与「未命中」两种回调的字段粒度不同）。
 */
export function applySwitchRow(options: SourceOption[], url: string, status: string,
  isAssociated?: boolean, chapterCount?: number, lastChapter?: string): SourceOption[] {
  const idx: number = options.findIndex((o: SourceOption): boolean => o.url === url);
  if (idx < 0) { return options; }
  return sortSourceOptionsFlocked(
    SwitchSourceManager.updateSourceStatus(options, idx, status, isAssociated, chapterCount, lastChapter));
}
