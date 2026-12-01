import type { IBookSourceEngine } from '@audiobook/source-core';
import { BookInfo, ChapterItem } from '../source/BookSourceEngine';
import { verifyAndLoadChapters } from './ChapterLoader';
import { BookshelfManager } from '../bookshelf/BookshelfManager';
import { BookSourceManager } from '../source/BookSourceManager';
import { ContentCache } from './ContentCache';
import { LocalBookManager } from '../bookshelf/LocalBookManager';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ChapterListLoader';
const DOMAIN = 0x9901;

export interface ChapterListLoadResult {
  ok: boolean;
  chapters: ChapterItem[];
  sourceCode: string;
  bookUrl: string;
  error: string;
}

export async function loadChapterListWithFallback(
  engine: IBookSourceEngine,
  sourceCode: string,
  bookUrl: string,
  bookKey: string
): Promise<ChapterListLoadResult> {
  if (sourceCode === 'local') {
    const localKey = bookUrl || bookKey;
    const list = LocalBookManager.getInstance().getChapterList(localKey);
    return { ok: true, chapters: list, sourceCode, bookUrl, error: '' };
  }
  const cached = ContentCache.getInstance().getChapterList(bookKey);
  if (cached) {
    try {
      const list = JSON.parse(cached) as ChapterItem[];
      if (list.length > 0) {
        hilog.info(DOMAIN, TAG, 'Cache hit: %d chapters', list.length);
        return { ok: true, chapters: list, sourceCode, bookUrl, error: '' };
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'Cache corrupted, clearing: %s', String(e));
      ContentCache.getInstance().clearBook(bookKey);
    }
  }
  let r = await verifyAndLoadChapters(engine, sourceCode, bookUrl);
  if (r.ok) {
    if (r.chapters.length > 0) {
      ContentCache.getInstance().putChapterList(bookKey, JSON.stringify(r.chapters));
      ContentCache.getInstance().putChapterContent(r.chapters[0].url, r.firstContent);
    }
    return { ok: true, chapters: r.chapters, sourceCode, bookUrl, error: '' };
  }
  // P0-2: 校验失败（可读性不过关/异常）→ 标记当前源不可用，再走备选源 fallback
  hilog.warn(DOMAIN, TAG, 'Primary source failed, trying alternatives');
  const item = BookshelfManager.getInstance().getItem(bookKey);
  if (item) {
    BookSourceManager.getInstance().markSourceUnavailable(item.activeSourceUrl);
  }
  if (item && item.sourceUrls.length > 1) {
    for (const altUrl of item.sourceUrls) {
      if (altUrl === item.activeSourceUrl) continue;
      const src = BookSourceManager.getInstance().getSource(altUrl);
      if (!src || !src.enabled) continue;
      const altBookUrl = BookshelfManager.getInstance().getBookUrl(bookKey, altUrl);
      const altCode = BookSourceManager.getInstance().getSourceCode(altUrl);
      if (!altCode || !altBookUrl) continue;
      r = await verifyAndLoadChapters(engine, altCode, altBookUrl);
      if (r.ok) {
        BookshelfManager.getInstance().switchSource(bookKey, altUrl);
        ContentCache.getInstance().putChapterList(bookKey, JSON.stringify(r.chapters));
        ContentCache.getInstance().putChapterContent(r.chapters[0].url, r.firstContent);
        hilog.info(DOMAIN, TAG, 'Auto-switched to: %s', src.name);
        return { ok: true, chapters: r.chapters, sourceCode: altCode, bookUrl: altBookUrl, error: '' };
      }
      // P0-2: 备选源也校验失败 → 标记不可用，不让垃圾文案进 UI/TTS
      BookSourceManager.getInstance().markSourceUnavailable(altUrl);
    }
  }
  hilog.warn(DOMAIN, TAG, 'All sources returned empty/failed for book: %s, showing empty TOC', bookKey);
  return { ok: true, chapters: [], sourceCode, bookUrl, error: '' };
}

export async function fetchChapterListForSource(
  engine: IBookSourceEngine,
  sourceCode: string,
  bookUrl: string
): Promise<ChapterListLoadResult> {
  try {
    const info: BookInfo = await engine.bookInfo(sourceCode, bookUrl);
    const tocUrl: string = (info && info.tocUrl) ? info.tocUrl : bookUrl;
    const list: ChapterItem[] = await engine.chapterList(sourceCode, tocUrl);
    return { ok: true, chapters: list, sourceCode, bookUrl, error: '' };
  } catch (e) {
    return { ok: false, chapters: [], sourceCode, bookUrl, error: '换源失败: ' + (e as Error).message };
  }
}

export async function preloadAdjacentChapters(
  engine: IBookSourceEngine,
  sourceCode: string,
  chapterList: ChapterItem[],
  currentIdx: number,
  total: number,
  preloadForward: boolean
): Promise<void> {
  if (sourceCode === 'local') return;
  const cache = ContentCache.getInstance();
  const offsets: number[] = preloadForward ? [1, 2, 3, 4, 5, -1] : [-1, -2, -3, -4, -5, 1];
  for (const offset of offsets) {
    const idx = currentIdx + offset;
    if (idx < 0 || idx >= total) continue;
    const url = chapterList[idx].url;
    if (!cache.getChapterContent(url)) {
      try {
        const text = await engine.chapterContent(sourceCode, url);
        if (text) cache.putChapterContent(url, text);
      } catch (e) {
        hilog.error(DOMAIN, TAG, 'preload failed: %s', (e as Error).message);
      }
    }
  }
}
