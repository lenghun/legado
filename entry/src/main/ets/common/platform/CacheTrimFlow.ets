/**
 * CacheTrimFlow.ets — 缓存上限裁剪的纯函数层（C1: 内存告警时真去处置）。
 *
 * 为什么单独抽成文件：LocalBookManager 依赖 @kit.CoreFileKit（fileIo），在 node 下加载不了；
 * 把"上限判定 + 该删哪些 key"这类无副作用逻辑放这里，tests/node 才能直接 import 回归。
 * 内存告警处置是救命路径，不能只靠人肉 review 保证"删最旧而不是删最新"。
 *
 * 语义约定：入参 keys 按 Map 的插入序（旧 → 新）排列。Map.set 新 key 是追加到尾部，
 * 已有 key 再 set 不改变位置，所以前缀永远是最旧的，"保留最近写入的" = 保留尾部 max 个。
 */

/** 章节内容缓存默认上限（条）。一章正文几 KB，40 章合计几十 KB 级：够滚动预读，又不至于在内存告警时拖后腿。 */
export const CHAPTER_CACHE_MAX: number = 40;

/** 章节目录（章节名列表）缓存默认上限（本）。目录 JSON 比单章正文大一个量级，按本卡 5。 */
export const INDEX_CACHE_MAX: number = 5;

/**
 * 算出需要移除的 key（按旧 → 新返回，调用方按序移除）。
 *
 * 为什么 max<=0 直接返回空数组而不是"全删"：这个上限只可能来自配置笔误/调用笔误，
 * 这种时候正确的自保是"什么都不做"——宁可这一轮没省下内存，也不能因为一个坏参数
 * 把正在阅读的书的缓存清空（内存告警时用户很可能正听到一半，清缓存会变成明显的卡顿）。
 */
export function keysToTrim(keysInInsertOrder: string[], max: number): string[] {
  if (max <= 0) return [];
  const over: number = keysInInsertOrder.length - max;
  if (over <= 0) return [];
  const doomed: string[] = [];
  for (let i = 0; i < over; i++) {
    doomed.push(keysInInsertOrder[i]);
  }
  return doomed;
}

/**
 * 算出裁剪后应保留的 key（保持原有插入序，旧 → 新）。
 * 与 keysToTrim 互补：两者长度之和等于 keys.length，UT 里可交叉验证；
 * 调用方需要"保留清单"（如整体重建 Map）时用这个，需要"删除清单"时用 keysToTrim。
 */
export function trimPlan(keys: string[], max: number): string[] {
  if (max <= 0) return [];
  if (keys.length <= max) {
    const kept: string[] = [];
    for (let i = 0; i < keys.length; i++) {
      kept.push(keys[i]);
    }
    return kept;
  }
  const kept: string[] = [];
  for (let i = keys.length - max; i < keys.length; i++) {
    kept.push(keys[i]);
  }
  return kept;
}
