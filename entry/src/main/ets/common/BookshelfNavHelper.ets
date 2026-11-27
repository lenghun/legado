
import { router } from '@kit.ArkUI';
import { BookshelfManager, BookshelfItem } from './BookshelfManager';
import { BookSourceManager } from './BookSourceManager';
import { BookSource, ChapterItem } from '@audiobook/source-core';
import { SearchResult } from '@audiobook/source-core';
import { showAlert } from './AlertDialogHelper';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'BookshelfNavHelper';

export interface SourceInfo {
  code: string;
  name: string;
}

export interface OpenTarget {
  ok: boolean;
  sourceUrl: string;
  sourceCode: string;
  bookUrl: string;
  error: string;
  chapterIndex: number;
  startChunk: number;
  startPage: number;
}

/**
 * 打开搜索结果的目标解析（纯函数）。
 * 已有书用书架记录的当前书源；新书必须有可解析的 sourceUrl，禁止回退到 sources[0]。
 */
export function resolveOpenTarget(item: SearchResult, resultSourceMap: Map<string, SourceInfo>,
  allSources: BookSource[], existing: BookshelfItem | null): OpenTarget {
  if (existing !== null) {
    const active: string = existing.activeSourceUrl;
    if (active === 'local') {
      const localUrl: string | undefined = existing.bookUrls['local'];
      return { ok: true, sourceUrl: 'local', sourceCode: 'local',
        bookUrl: localUrl === undefined ? item.bookUrl : localUrl, error: '',
        chapterIndex: existing.lastChapterIndex, startChunk: existing.lastChunkIndex, startPage: existing.lastPageIndex };
    }
    const src = allSources.find((s: BookSource) => s.url === active);
    if (src === undefined) {
      return { ok: false, sourceUrl: '', sourceCode: '', bookUrl: '',
        error: '当前书源已被移除，请重新选择书源', chapterIndex: 0, startChunk: 0, startPage: 0 };
    }
    const savedUrl: string | undefined = existing.bookUrls[active];
    const bookUrl: string = savedUrl === undefined || savedUrl.length === 0 ? item.bookUrl : savedUrl;
    return { ok: true, sourceUrl: active, sourceCode: src.code, bookUrl: bookUrl, error: '',
      chapterIndex: existing.lastChapterIndex, startChunk: existing.lastChunkIndex, startPage: existing.lastPageIndex };
  }
  const cached = resultSourceMap.get(item.bookUrl);
  if (item.isLocal) {
    return { ok: true, sourceUrl: 'local', sourceCode: 'local', bookUrl: item.bookUrl, error: '',
      chapterIndex: 0, startChunk: 0, startPage: 0 };
  }
  let sourceUrl: string = item.sourceUrl === undefined ? '' : item.sourceUrl;
  if (sourceUrl.length === 0 && cached !== undefined) {
    const hit = allSources.find((s: BookSource) => s.code === cached.code);
    if (hit !== undefined) { sourceUrl = hit.url; }
  }
  if (sourceUrl.length === 0) {
    return { ok: false, sourceUrl: '', sourceCode: '', bookUrl: '',
      error: '缺少书源信息，请重新搜索后再打开', chapterIndex: 0, startChunk: 0, startPage: 0 };
  }
  const src = allSources.find((s: BookSource) => s.url === sourceUrl);
  if (src === undefined) {
    return { ok: false, sourceUrl: '', sourceCode: '', bookUrl: '',
      error: '书源已被移除，请重新搜索', chapterIndex: 0, startChunk: 0, startPage: 0 };
  }
  return { ok: true, sourceUrl: sourceUrl, sourceCode: src.code, bookUrl: item.bookUrl, error: '',
    chapterIndex: 0, startChunk: 0, startPage: 0 };
}

export class BookshelfNavHelper {
    static buildReaderParams(bookUrl: string, bookName: string, bookKey: string, sourceCode: string,
    chapterIndex: number, chapterName: string, startChunk: number, startPage: number): Record<string, Object> {
    return {
      'bookUrl': bookUrl, 'bookName': bookName, 'bookKey': bookKey,
      'sourceCode': sourceCode, 'chapterIndex': chapterIndex,
      'chapterName': chapterName, 'chapterUrl': '',
      'totalChapters': 0, 'chapterList': [] as ChapterItem[],
      'startChunk': startChunk, 'startPage': startPage,
    };
  }

    static openSearchResult(item: SearchResult, resultSourceMap: Map<string, SourceInfo>,
    sources: BookSource[], onBookshelfChanged: () => void): void {
    const bookKey = BookshelfManager.makeBookKey(item.name, item.author);
    const existing = BookshelfManager.getInstance().getBookshelf().find((b: BookshelfItem) => b.bookKey === bookKey);
    const all = BookSourceManager.getInstance().getAllSources();
    const allSources: BookSource[] = all.length > 0 ? all : sources;

    if (existing !== undefined) {
      hilog.info(0x9901, TAG, 'openSearchResult: book already in shelf, preserving progress');
      const target = resolveOpenTarget(item, resultSourceMap, allSources, existing);
      if (!target.ok) { showAlert('无法打开', target.error, '知道了', () => {}); return; }
      router.pushUrl({ url: 'pages/ReaderPage', params: BookshelfNavHelper.buildReaderParams(
        target.bookUrl, item.name, bookKey, target.sourceCode,
        target.chapterIndex, '', target.startChunk, target.startPage) });
      return;
    }

    const target = resolveOpenTarget(item, resultSourceMap, allSources, null);
    if (!target.ok) { showAlert('无法打开', target.error, '知道了', () => {}); return; }
    BookshelfManager.getInstance().addBook(item.name, item.author, target.sourceUrl, target.bookUrl, item.coverUrl);
    onBookshelfChanged();
    resultSourceMap.forEach((info: SourceInfo, url: string) => {
      if (url === item.bookUrl) return;
      const hit = allSources.find((s: BookSource) => s.code === info.code);
      if (hit !== undefined && hit.url !== target.sourceUrl) {
        BookshelfManager.getInstance().addBook(item.name, item.author, hit.url, url, item.coverUrl);
        hilog.info(0x9901, TAG, 'Auto-associated source: %s for book: %s', hit.url, item.name);
      }
    });

    router.pushUrl({ url: 'pages/ReaderPage', params: BookshelfNavHelper.buildReaderParams(
      target.bookUrl, item.name, bookKey, target.sourceCode, 0, '', 0, 0) });
  }
}
