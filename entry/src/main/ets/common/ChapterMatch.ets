import { ChapterItem } from './BookSourceEngine';

export function findChapterByName(chapters: ChapterItem[], name: string): number {
  if (!chapters || chapters.length === 0) return -1;
  if (!name || name.trim().length === 0) return -1;
  const trimmedName = name.trim();
  for (let i = 0; i < chapters.length; i++) {
    if (chapters[i].name.trim() === trimmedName) return i;
  }
  return -1;
}

/** LazyForEach 稳定 key：优先 url（唯一），缺失时退回 name。
 *  同名章节（分卷/重复标题）用 name 会 key 冲突，导致列表复用错行。 */
export function chapterKey(item: ChapterItem): string {
  if (item.url && item.url.length > 0) { return item.url; }
  return item.name;
}
