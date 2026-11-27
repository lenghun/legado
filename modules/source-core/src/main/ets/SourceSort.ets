import { BookSource } from './BookSourceTypes';

/**
 * SourceSort — 书源智能排序纯函数模块
 *
 * 业界最佳实践：书源按响应时间升序排列，优先使用最快的源，
 * 提升用户体验和整体搜索效率。
 */

/**
 * 按 respondTime 升序排序书源列表（稳定排序，保持相同时间的原始顺序）。
 *
 * @param sources 书源数组
 * @returns 新数组（不修改原数组），按 respondTime 升序排列
 */
export function sortByRespondTime(sources: BookSource[]): BookSource[] {
  const arr: BookSource[] = [...sources];
  // 稳定排序：sort 在 ArkTS 中是稳定的，相同 respondTime 保持原序
  arr.sort((a: BookSource, b: BookSource) => {
    return a.respondTime - b.respondTime;
  });
  return arr;
}

/**
 * 按 weight 降序 + respondTime 升序的复合排序。
 * weight 高的优先；weight 相同时 respondTime 快的优先。
 *
 * @param sources 书源数组
 * @returns 新数组（不修改原数组）
 */
export function sortByWeightAndTime(sources: BookSource[]): BookSource[] {
  const arr: BookSource[] = [...sources];
  arr.sort((a: BookSource, b: BookSource) => {
    if (a.weight !== b.weight) {
      return b.weight - a.weight; // weight 降序
    }
    return a.respondTime - b.respondTime; // respondTime 升序
  });
  return arr;
}
