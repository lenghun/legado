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
 * 把全部候选源切成"主列表 + 未命中折叠区"。
 * @param opts 面板持有的全量 SourceOption
 * @param includeMiss 是否把未命中行放进主列表（默认 false = 折叠）
 */
export function splitPanelRows(opts: SourceOption[], includeMiss: boolean = false): PanelRows {
  const visible: SourceOption[] = [];
  const missed: SourceOption[] = [];
  for (const o of opts) {
    if (o.isCurrent) {
      visible.push(o);        // 当前源永远在主列表（唯一例外）
      continue;
    }
    if (o.status === STATUS_PENDING) {
      continue;               // 还没判定的源：不显示（全或无制的"未知态"）
    }
    if (o.status === STATUS_MISS) {
      // 未命中一律进折叠区（**含已关联源**：真机实测 50 个已关联源全未命中时，主列表会被刷满）
      if (includeMiss) { visible.push(o); } else { missed.push(o); }
      continue;
    }
    visible.push(o);          // 已关联且命中 / 本次命中的新源
  }
  return { visible: visible, missed: missed };
}
