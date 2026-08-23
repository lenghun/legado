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
