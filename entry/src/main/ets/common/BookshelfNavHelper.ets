
import { router } from '@kit.ArkUI';
import { BookshelfManager, BookshelfItem } from './BookshelfManager';
import { BookSourceManager } from './BookSourceManager';
import { BookSource, ChapterItem } from './BookSourceTypes';
import { SearchResult } from './SearchSort';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'BookshelfNavHelper';

export interface SourceInfo {
  code: string;
  name: string;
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

    if (existing) {
      hilog.info(0x9901, TAG, 'openSearchResult: book already in shelf, preserving progress');
      const cached = resultSourceMap.get(item.bookUrl);
      const sourceCode = cached ? cached.code : (sources.length > 0 ? sources[0].code : '');
      router.pushUrl({ url: 'pages/ReaderPage', params: BookshelfNavHelper.buildReaderParams(
        item.bookUrl, item.name, bookKey, sourceCode, existing.lastChapterIndex, '', existing.lastChunkIndex, existing.lastPageIndex) });
      return;
    }

    const cached = resultSourceMap.get(item.bookUrl);
    const srcMgr = BookSourceManager.getInstance();
    const sourceUrl = cached ? (srcMgr.getAllSources().find(s => s.code === cached.code)?.url || '') : '';
    BookshelfManager.getInstance().addBook(item.name, item.author, sourceUrl, item.bookUrl, item.coverUrl);
    onBookshelfChanged();
    resultSourceMap.forEach((info: SourceInfo, url: string) => {
      if (url === item.bookUrl) return;
      const srcUrl = srcMgr.getAllSources().find(s => s.code === info.code)?.url || '';
      if (srcUrl && srcUrl !== sourceUrl) {
        BookshelfManager.getInstance().addBook(item.name, item.author, srcUrl, url, item.coverUrl);
        hilog.info(0x9901, TAG, 'Auto-associated source: %s for book: %s', srcUrl, item.name);
      }
    });

    const sourceCode = cached ? cached.code : (sources.length > 0 ? sources[0].code : '');
    router.pushUrl({ url: 'pages/ReaderPage', params: BookshelfNavHelper.buildReaderParams(
      item.bookUrl, item.name, bookKey, sourceCode, 0, '', 0, 0) });
  }
}
