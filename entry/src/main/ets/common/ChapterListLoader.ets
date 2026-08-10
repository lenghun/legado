/**
 * ChapterListLoader — 章节列表加载（含自动换源回退）。
 * 从 ChapterListPage.loadChapters + ReaderPage.preloadAdjacent 提取。
 * 纯异步函数，不触碰 UI 状态，调用方处理 isAlive 和 state mutation。
 */
import { BookSourceEngine, BookInfo, ChapterItem } from './BookSourceEngine';
import { verifyAndLoadChapters } from './ChapterLoader';
import { BookshelfManager } from './BookshelfManager';
import { BookSourceManager } from './BookSourceManager';
import { ContentCache } from './ContentCache';
import { LocalBookManager } from './LocalBookManager';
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

/**
 * 加载章节列表：缓存 → 当前源 → 自动换源备选。
 * 成功时返回 chapters + 实际生效的 sourceCode/bookUrl（可能因换源而变）。
 */
export async function loadChapterListWithFallback(
  engine: BookSourceEngine,
  sourceCode: string,
  bookUrl: string,
  bookKey: string
): Promise<ChapterListLoadResult> {
  // Local book — synchronous load from LocalBookManager
  if (sourceCode === 'local') {
    const localKey = bookUrl || bookKey;
    const list = LocalBookManager.getInstance().getChapterList(localKey);
    if (list.length > 0) {
      return { ok: true, chapters: list, sourceCode, bookUrl, error: '' };
    }
    return { ok: false, chapters: [], sourceCode, bookUrl, error: '本地书籍数据损坏，请重新导入' };
  }

  // 缓存优先
  const cached = ContentCache.getInstance().getChapterList(bookKey);
  if (cached) {
    hilog.info(DOMAIN, TAG, 'loadChapterList: cached=%s', cached.substring(0, 100));
    try {
      const list = JSON.parse(cached) as ChapterItem[];
      if (list.length > 0) {
        hilog.info(DOMAIN, TAG, 'Cache hit: %d chapters, first=%s', list.length, list[0].name);
        return { ok: true, chapters: list, sourceCode, bookUrl, error: '' };
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'Cache corrupted, clearing: %s', String(e));
      ContentCache.getInstance().clearBook(bookKey);
    }
  } else {
    hilog.info(DOMAIN, TAG, 'loadChapterList: no cache, fetching from source');
  }

  // 尝试当前源
  let r = await verifyAndLoadChapters(engine, sourceCode, bookUrl);
  if (r.ok) {
    ContentCache.getInstance().putChapterList(bookKey, JSON.stringify(r.chapters));
    ContentCache.getInstance().putChapterContent(r.chapters[0].url, r.firstContent);
    return { ok: true, chapters: r.chapters, sourceCode, bookUrl, error: '' };
  }

  // 当前源失败 → 自动遍历备选源
  hilog.warn(DOMAIN, TAG, 'Primary source failed, trying alternatives');
  const item = BookshelfManager.getInstance().getItem(bookKey);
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
    }
  }

  hilog.error(DOMAIN, TAG, 'All sources failed for book: %s', bookKey);
  return { ok: false, chapters: [], sourceCode, bookUrl, error: '所有书源均无法加载章节' };
}

/**
 * 为指定源获取章节列表（换源时用）。不做验证、不回退。
 */
export async function fetchChapterListForSource(
  engine: BookSourceEngine,
  sourceCode: string,
  bookUrl: string
): Promise<ChapterListLoadResult> {
  try {
    const info: BookInfo = await engine.bookInfo(sourceCode, bookUrl);
    const tocUrl: string = (info && info.tocUrl) ? info.tocUrl : bookUrl;
    const list = await engine.chapterList(sourceCode, tocUrl);
    if (list.length > 0) {
      return { ok: true, chapters: list, sourceCode, bookUrl, error: '' };
    }
    return { ok: false, chapters: [], sourceCode, bookUrl, error: '该书源未返回章节' };
  } catch (e) {
    return { ok: false, chapters: [], sourceCode, bookUrl, error: '换源失败: ' + (e as Error).message };
  }
}

/**
 * 预加载相邻章节内容到缓存（方向感知：前方5章 + 后方1章）。
 * 从 ReaderPage.preloadAdjacent 提取。fire-and-forget，不阻塞调用方。
 */
export async function preloadAdjacentChapters(
  engine: BookSourceEngine,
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
