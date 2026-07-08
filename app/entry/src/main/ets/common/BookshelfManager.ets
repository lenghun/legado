import { Storage } from './Storage';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'BookshelfManager';
const DOMAIN = 0x9901;
const KEY = 'bookshelf';

export interface BookshelfItem {
  bookUrl: string;
  bookName: string;
  author: string;
  sourceCode: string;
  coverUrl: string;
  lastChapterIndex: number;
  lastChapterName: string;
  lastChunkIndex: number;
  updatedAt: number;
}

/**
 * BookshelfManager — singleton managing bookshelf persistence.
 * Books are auto-added when opened from search results.
 * Reading position (chapter + chunk) is saved on exit.
 */
export class BookshelfManager {
  private static instance: BookshelfManager | null = null;
  private items: BookshelfItem[] = [];

  private constructor() {}

  static getInstance(): BookshelfManager {
    if (!BookshelfManager.instance) {
      BookshelfManager.instance = new BookshelfManager();
    }
    return BookshelfManager.instance;
  }

  load(): void {
    const json = Storage.getInstance().get(KEY, '[]');
    try {
      this.items = JSON.parse(json) as BookshelfItem[];
      hilog.info(DOMAIN, TAG, 'Loaded %d books', this.items.length);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'Load failed: %s', String(e));
      this.items = [];
    }
  }

  private save(): void {
    const json = JSON.stringify(this.items);
    Storage.getInstance().put(KEY, json);
  }

  addBook(item: BookshelfItem): void {
    // Remove if exists (by bookUrl), then add at top
    this.items = this.items.filter(b => b.bookUrl !== item.bookUrl);
    this.items.unshift(item);
    this.save();
    hilog.info(DOMAIN, TAG, 'Added: %s, total: %d', item.bookName, this.items.length);
  }

  updatePosition(bookUrl: string, chapterIndex: number, chapterName: string, chunkIndex: number): void {
    const item = this.items.find(b => b.bookUrl === bookUrl);
    if (item) {
      item.lastChapterIndex = chapterIndex;
      item.lastChapterName = chapterName;
      item.lastChunkIndex = chunkIndex;
      item.updatedAt = Date.now();
      this.save();
    }
  }

  getBookshelf(): BookshelfItem[] {
    return this.items;
  }

  getItem(bookUrl: string): BookshelfItem | null {
    return this.items.find(b => b.bookUrl === bookUrl) || null;
  }

  removeBook(bookUrl: string): void {
    this.items = this.items.filter(b => b.bookUrl !== bookUrl);
    this.save();
  }
}
