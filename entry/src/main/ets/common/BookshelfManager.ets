import { Storage } from '@audiobook/shared-infra';
import { keepBookSourceKeys, MAX_SOURCES_PER_BOOK } from '@audiobook/shared-infra';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'BookshelfManager';
const DOMAIN = 0x9904;
const KEY = 'bookshelf';
// 2026-11-02 存储审计：实测单本书记了 94 个源的书URL（58966 字符），
// 而一次只会用到一个活跃源 + 换源时的少量候选，其余纯属历史堆积。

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
    // 不在 load 时裁剪：那是破坏性迁移（老版本 94 源/本 被静默裁到 4 源，用户会以为"源丢了"）。
    // 只在新增源时按 MAX_SOURCES_PER_BOOK 兜底。
  }

  private save(): void {
    Storage.getInstance().put(KEY, JSON.stringify(this.items));
  }

  static makeBookKey(name: string, author: string): string {
    return (name.trim() + '\u0001' + author.trim()).toLowerCase();
  }

  addBook(name: string, author: string, sourceUrl: string, bookUrl: string, coverUrl: string): BookshelfItem {
    const key = BookshelfManager.makeBookKey(name, author);
    let item = this.items.find(b => b.bookKey === key);
    if (item) {
      if (!item.sourceUrls.includes(sourceUrl)) {
        item.sourceUrls.push(sourceUrl);
      }
      // 老记录/裁剪后可能只有 URL 列表、没有映射；重复添加时补齐，否则打开书拿不到 bookUrl
      if (item.bookUrls[sourceUrl] !== bookUrl) {
        item.bookUrls[sourceUrl] = bookUrl;
      }
      if (!item.coverUrl && coverUrl) { item.coverUrl = coverUrl; }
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
    this.trimSources(item);
    this.save();
    hilog.info(DOMAIN, TAG, 'Added: %s, sources: %d', name, item.sourceUrls.length);
    return item;
  }

  /**
   * 单本源映射裁剪：只留"活跃源 + 最近加入的若干个"，其余丢弃。
   * 换源时若命中被丢的源，会退回重新搜索一条路（可接受），换来的是书架体积从 59KB/本降到 2~3KB/本。
   */
  private trimSources(item: BookshelfItem): void {
    const keep = keepBookSourceKeys(item.sourceUrls, item.activeSourceUrl, MAX_SOURCES_PER_BOOK);
    if (keep.length === item.sourceUrls.length) return;
    const kept: string[] = [];
    const urls: Record<string, string> = {};
    for (let i = 0; i < item.sourceUrls.length; i++) {
      const u = item.sourceUrls[i];
      if (keep.indexOf(u) >= 0) {
        kept.push(u);
        const v = item.bookUrls[u];
        if (v) { urls[u] = v; }
      }
    }
    item.sourceUrls = kept;
    item.bookUrls = urls;
    hilog.info(DOMAIN, TAG, 'trimmed sources for %s → %d', item.bookName, kept.length);
  }

  /**
   * 换源刷新命中时把「源→书URL」写回书架（不触发保存，调用方批量结束后 save），
   * 让一本书的关联源随刷新自然恢复，而不是只有手动切换过的那几个。
   */
  associateSource(bookKey: string, sourceUrl: string, bookUrl: string): boolean {
    const item = this.items.find(b => b.bookKey === bookKey);
    if (!item) { return false; }
    if (item.sourceUrls.includes(sourceUrl)) {
      if (item.bookUrls[sourceUrl] !== bookUrl) { item.bookUrls[sourceUrl] = bookUrl; return true; }
      return false;
    }
    item.sourceUrls.push(sourceUrl);
    item.bookUrls[sourceUrl] = bookUrl;
    this.trimSources(item);
    return true;
  }

  /** 批量关联后一次性落盘（避免每源一次 save 造成 IO 抖动） */
  saveNow(): void {
    this.save();
  }

  switchSource(bookKey: string, sourceUrl: string): void {
    const item = this.items.find(b => b.bookKey === bookKey);
    if (item && item.sourceUrls.includes(sourceUrl)) {
      if (item.activeSourceUrl === sourceUrl) return;
      item.activeSourceUrl = sourceUrl;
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
