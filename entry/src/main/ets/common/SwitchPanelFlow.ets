/**
 * SwitchPanelFlow.ets — 换源面板的行可见性策略（纯函数，可单测）
 *
 * 背景（2026-11-08 事故根因）：面板一行显示什么，之前是散在 UI 里的 filter 表达式。
 * 2026-11-07 把"未命中源删行"改成"标记保留"后，没有任何显示上限策略：
 * 一次刷新会把 194 个源里约 190 个未命中源全部铺成"本书未命中"行 → 面板看起来就是坏的。
 *
 * 现在把策略收敛到这里：
 *   主列表 = 当前源 + 已关联源 + 本次命中的新源（'刷新中'永不显示）
 *   未命中 = 只计数，默认折叠；用户手动展开才显示
 */
import { SourceOption } from './SwitchSourceManager';

export const STATUS_PENDING = '刷新中';
export const STATUS_MISS = '本书未命中';

export interface PanelRows {
  /** 主列表（当前源 / 已关联 / 命中新源） */
  visible: SourceOption[];
  /** 折叠区里的未命中源（仅在展开时由 UI 追加渲染） */
  missed: SourceOption[];
}

/**
 * 把全部候选源切成"可显示行 + 未命中区"。
 *
 * 2026-11-19 用户口径（取代 11-08 的折叠方案）：
 *   **只显示真正有结果的源** —— 必须同时拿到「章节数(≥0)」和「最后章节名」；
 *   正在探测（刷新中）/未命中/正文不可用的源**一律不显示**，改成底部一行计数说明。
 *   当前源是唯一例外：即使还没探测出章节数也要显示（否则用户不知道自己在哪个源上）。
 *
 * @param opts 面板持有的全量 SourceOption
 * @param includeMiss 保留参数：true 时把未命中行也放进来（调试/统计用，UI 默认 false）
 */
export function splitPanelRows(opts: SourceOption[], includeMiss: boolean = false): PanelRows {
  const visible: SourceOption[] = [];
  const missed: SourceOption[] = [];
  for (const o of opts) {
    const hasData: boolean = o.chapterCount >= 0 && !!o.lastChapter && o.lastChapter.trim().length > 0;
    if (o.isCurrent) {
      visible.push(o);        // 当前源永远显示（唯一例外：没有任何数据的"你正在用哪个源"更重要）
      continue;               // 不重复计入 missed，避免底部计数多 1
    }
    if (includeMiss) {
      visible.push(o);
      continue;
    }
    if (hasData && o.status !== STATUS_MISS) {
      visible.push(o);        // 唯一进主列表的条件：有章节数 + 有末章名
    } else {
      missed.push(o);         // 正在探测/未命中/数据不全：只在底部计数
    }
  }
  return { visible: visible, missed: missed };
}
