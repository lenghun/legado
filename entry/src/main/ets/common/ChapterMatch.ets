/**
 * ChapterMatch — 章节匹配纯函数。
 * 从 SwitchSourceManager 提取（P2 拆分），无副作用可独立测试。
 */
import { ChapterItem } from './BookSourceEngine';

/**
 * 在章节列表中按名匹配，返回索引。
 * 换源后保持阅读位置：同名章节 → 匹配索引；未找到 → -1（调用方回退到 0）。
 */
export function findChapterByName(chapters: ChapterItem[], name: string): number {
  if (!name || name.length === 0) return -1;
  const trimmedName = name.trim();
  for (let i = 0; i < chapters.length; i++) {
    if (chapters[i].name.trim() === trimmedName) return i;
  }
  return -1;
}
