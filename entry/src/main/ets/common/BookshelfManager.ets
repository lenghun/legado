import { Storage } from './Storage';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'BookshelfManager';
const DOMAIN = 0x9904;
const KEY = 'bookshelf';

export interface BookshelfItem {
  bookKey: string;
  bookName: string;
  author: string;
  coverUrl: string;
  sourceUrls: string[];
  activeSourceUrl: string;
  bookUrls: Record<string, string>;
  lastChapterIndex: number;
  lastChapterName: string;
  lastChunkIndex: number;
  lastPageIndex: number;
  updatedAt: number;
}

/**
 * BookshelfManager — 书架持久化，多源支持。
 * 同一本书（name+author）合并多个书源，可切换。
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
    Storage.getInstance().put(KEY, JSON.stringify(this.items));
  }

  static makeBookKey(name: string, author: string): string {
    // 用 \u0001 作分隔符防止管道符碰撞（书名/作者含 | 时误合并）
    return (name.trim() + '\u0001' + author.trim()).toLowerCase();
  }

  addBook(name: string, author: string, sourceUrl: string, bookUrl: string, coverUrl: string): BookshelfItem {
    const key = BookshelfManager.makeBookKey(name, author);
    let item = this.items.find(b => b.bookKey === key);
    if (item) {
      if (!item.sourceUrls.includes(sourceUrl)) {
        item.sourceUrls.push(sourceUrl);
        item.bookUrls[sourceUrl] = bookUrl;
      }
    } else {
      item = {
        bookKey: key,
        bookName: name,
        author: author,
        coverUrl: coverUrl || '',
        sourceUrls: [sourceUrl],
        activeSourceUrl: sourceUrl,
        bookUrls: {},
        lastChapterIndex: 0,
        lastChapterName: '',
        lastChunkIndex: 0,
        lastPageIndex: 0,
        updatedAt: Date.now(),
      };
      item.bookUrls[sourceUrl] = bookUrl;
      this.items.unshift(item);
    }
    this.save();
    hilog.info(DOMAIN, TAG, 'Added: %s, sources: %d', name, item.sourceUrls.length);
    return item;
  }

  switchSource(bookKey: string, sourceUrl: string): void {
    const item = this.items.find(b => b.bookKey === bookKey);
    if (item && item.sourceUrls.includes(sourceUrl)) {
      // 同源切换应为无操作（修复误触重置位置 bug）
      if (item.activeSourceUrl === sourceUrl) return;
      item.activeSourceUrl = sourceUrl;
      // 保留 lastChapterName 供 UI 显示/下次打开；lastChapterIndex 重置为安全默认，
      // ReaderPage 换源后按名匹配并调 updatePosition 覆盖；chunk/page 源相关，重置
      item.lastChapterIndex = 0;
      item.lastChunkIndex = 0;
      item.lastPageIndex = 0;
      this.save();
      hilog.info(DOMAIN, TAG, 'Switched %s to source %s (kept chapterName=%s)', item.bookName, sourceUrl, item.lastChapterName);
    }
  }

  getActiveSourceUrl(bookKey: string): string {
    const item = this.items.find(b => b.bookKey === bookKey);
    return item ? item.activeSourceUrl : '';
  }

  getBookUrl(bookKey: string, sourceUrl: string): string {
    const item = this.items.find(b => b.bookKey === bookKey);
    if (!item) return '';
    return item.bookUrls[sourceUrl] || '';
  }

  updatePosition(bookKey: string, chapterIndex: number, chapterName: string, chunkIndex: number): void {
    const item = this.items.find(b => b.bookKey === bookKey);
    if (item) {
      item.lastChapterIndex = chapterIndex;
      item.lastChapterName = chapterName;
      item.lastChunkIndex = chunkIndex;
      item.updatedAt = Date.now();
      this.save();
    }
  }

  updatePositionAndPage(bookKey: string, chapterIndex: number, chapterName: string, chunkIndex: number, pageIndex: number): void {
    const item = this.items.find(b => b.bookKey === bookKey);
    if (item) {
      item.lastChapterIndex = chapterIndex;
      item.lastChapterName = chapterName;
      item.lastChunkIndex = chunkIndex;
      item.lastPageIndex = pageIndex;
      item.updatedAt = Date.now();
      this.save();
    }
  }

  updatePage(bookKey: string, pageIndex: number): void {
    const item = this.items.find(b => b.bookKey === bookKey);
    if (item) {
      item.lastPageIndex = pageIndex;
      this.save();
    }
  }

  getPage(bookKey: string): number {
    const item = this.items.find(b => b.bookKey === bookKey);
    return item ? item.lastPageIndex : 0;
  }

  getBookshelf(): BookshelfItem[] {
    return this.items;
  }

  getItem(bookKey: string): BookshelfItem | null {
    return this.items.find(b => b.bookKey === bookKey) || null;
  }

  removeBook(bookKey: string): void {
    this.items = this.items.filter(b => b.bookKey !== bookKey);
    this.save();
  }

  /** 书源被删除时，从所有书中移除该源引用 */
  removeSourceFromBooks(sourceUrl: string): void {
    for (const item of this.items) {
      if (item.sourceUrls.includes(sourceUrl)) {
        item.sourceUrls = item.sourceUrls.filter(u => u !== sourceUrl);
        const newBookUrls: Record<string, string> = {};
        for (const k of Object.keys(item.bookUrls)) {
          if (k !== sourceUrl) { newBookUrls[k] = item.bookUrls[k]; }
        }
        item.bookUrls = newBookUrls;
        if (item.activeSourceUrl === sourceUrl) {
          item.activeSourceUrl = item.sourceUrls[0] || '';
        }
      }
    }
    this.items = this.items.filter(b => b.sourceUrls.length > 0);
    this.save();
  }
}
