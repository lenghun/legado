import { Storage } from './Storage';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ContentCache';
const DOMAIN = 0x9901;
const MAX_CHAPTERS = 30;
const MAX_TOCS = 10;
const EVICT_RATIO = 0.5; // 超过上限时淘汰最旧的 50%
const MAX_TOC_PAYLOAD = 2000000; // 目录落盘上限（字符），超过就不写，避免主线程卡顿

interface CacheEntry {
  key: string;
  data: string;
  timestamp: number;
}

interface ChapterUrl {
  url?: string;
}

export class ContentCache {
  private static instance: ContentCache | null = null;
  private chapters: CacheEntry[] = [];
  private tocs: CacheEntry[] = [];
  private cacheHits: number = 0; private cacheMisses: number = 0;
  private saveTimerId: number = -1;

  private constructor() {}

  static getInstance(): ContentCache {
    if (!ContentCache.instance) {
      ContentCache.instance = new ContentCache();
    }
    return ContentCache.instance;
  }

  load(): void {
    try {
      const chJson = Storage.getInstance().getFile('cache_chapters.json', '[]');
      this.chapters = JSON.parse(chJson) as CacheEntry[];
      const tocJson = Storage.getInstance().getFile('cache_tocs.json', '[]');
      this.tocs = JSON.parse(tocJson) as CacheEntry[];
      const chBefore = this.chapters.length;
      const tocBefore = this.tocs.length;
      if (chBefore > MAX_CHAPTERS) { this.chapters.sort((a, b) => a.timestamp - b.timestamp); this.chapters = this.chapters.slice(-MAX_CHAPTERS); }
      if (tocBefore > MAX_TOCS) { this.tocs.sort((a, b) => a.timestamp - b.timestamp); this.tocs = this.tocs.slice(-MAX_TOCS); }
      hilog.info(DOMAIN, TAG, 'Loaded: chapters %d -> %d, tocs %d -> %d', chBefore, this.chapters.length, tocBefore, this.tocs.length);
    } catch (e) { hilog.error(DOMAIN, TAG, 'Cache load failed: %s', String(e)); this.chapters = []; this.tocs = []; }
  }

  getChapterContent(chapterUrl: string): string | null {
    const entry = this.chapters.find(e => e.key === chapterUrl);
    if (entry) {
      entry.timestamp = Date.now();
      this.cacheHits++;
      return entry.data;
    }
    this.cacheMisses++;
    hilog.info(DOMAIN, TAG, 'Cache miss: %d hits / %d total, size=%d', this.cacheHits, this.cacheHits + this.cacheMisses, this.chapters.length);
    return null;
  }

  putChapterContent(chapterUrl: string, data: string): void {
    const idx = this.chapters.findIndex(e => e.key === chapterUrl);
    if (idx >= 0) {
      this.chapters[idx].data = data;
      this.chapters[idx].timestamp = Date.now();
    } else {
      this.chapters.push({ key: chapterUrl, data: data, timestamp: Date.now() });
      if (this.chapters.length > MAX_CHAPTERS) {
        this.chapters.sort((a, b) => a.timestamp - b.timestamp);
        const keepCount = Math.floor(MAX_CHAPTERS * (1 - EVICT_RATIO));
        this.chapters = this.chapters.slice(-keepCount);
        hilog.info(DOMAIN, TAG, 'LRU evicted 50%%, remaining: %d', this.chapters.length);
      }
    }
    this.scheduleSave();
  }

  getChapterList(bookKey: string): string | null {
    const entry = this.tocs.find(e => e.key === bookKey);
    if (entry) {
      entry.timestamp = Date.now();
      return entry.data;
    }
    return null;
  }

  putChapterList(bookKey: string, data: string): void {
    const idx = this.tocs.findIndex(e => e.key === bookKey);
    if (idx >= 0) { this.tocs[idx].data = data; this.tocs[idx].timestamp = Date.now(); }
    else {
      this.tocs.push({ key: bookKey, data: data, timestamp: Date.now() });
      if (this.tocs.length > MAX_TOCS) { this.tocs.sort((a, b) => a.timestamp - b.timestamp); this.tocs = this.tocs.slice(-MAX_TOCS); }
    }
    this.saveTocs();
  }


  /**
   * 按容量裁剪（内存告警/低内存专用）：保住最近读过的 N 章与 N 个目录，其余淘汰。
   * 与 clearAll 的区别：clearAll 会把持久化文件也清空（重启后彻底没缓存），
   * trim 只做"保留最优子集"，重启后用户最近读的章节仍可离线命中。
   */
  trim(maxChapters: number, maxTocs: number): void {
    const keepCh = Math.max(0, maxChapters);
    const keepToc = Math.max(0, maxTocs);
    if (this.chapters.length > keepCh) {
      this.chapters.sort((a, b) => a.timestamp - b.timestamp);
      this.chapters = this.chapters.slice(-keepCh);
    }
    if (this.tocs.length > keepToc) {
      this.tocs.sort((a, b) => a.timestamp - b.timestamp);
      this.tocs = this.tocs.slice(-keepToc);
    }
    this.flushNow();
    hilog.info(DOMAIN, TAG, 'Trimmed to chapters=%d tocs=%d', this.chapters.length, this.tocs.length);
  }

  /** 立即落盘（后台/低内存/退出前调用，避免 500ms 去抖窗口内被系统杀掉导致丢缓存） */
  flushNow(): void {
    if (this.saveTimerId !== -1) {
      clearTimeout(this.saveTimerId);
      this.saveTimerId = -1;
    }
    this.saveChapters();
    this.saveTocs();
  }

  clearBook(bookKey: string): void {
    const tocEntry = this.tocs.find(e => e.key === bookKey);
    if (tocEntry) {
      try {
        const chapters = JSON.parse(tocEntry.data) as ChapterUrl[];
        if (chapters && chapters.length > 0) {
          const urls: string[] = [];
          for (const ch of chapters) {
            if (ch && ch.url && !urls.includes(ch.url)) { urls.push(ch.url); }
          }
          if (urls.length > 0) {
            this.chapters = this.chapters.filter(e => !urls.includes(e.key));
            this.scheduleSave();
          }
        }
      } catch (e) {
        hilog.error(DOMAIN, TAG, 'clearBook parse TOC failed: %s', String(e));
      }
    }
    this.tocs = this.tocs.filter(e => e.key !== bookKey);
    this.saveTocs();
  }

  clearAll(): void {
    this.chapters = [];
    this.tocs = [];
    this.saveChapters();
    this.saveTocs();
    hilog.info(DOMAIN, TAG, 'All cache cleared');
  }

  getCacheSize(): number {
    return this.chapters.length + this.tocs.length;
  }

  private saveChapters(): void {
    Storage.getInstance().putFile('cache_chapters.json', JSON.stringify(this.chapters));
  }

  private saveTocs(): void {
    const payload = JSON.stringify(this.tocs);
    // 2026-11-19：单条目录可能几十万行（合并式目录），同步写盘会卡主线程；超过 2MB 直接跳过落盘
    if (payload.length > MAX_TOC_PAYLOAD) {
      hilog.info(DOMAIN, TAG, 'saveTocs skipped: payload=%d chars > %d', payload.length, MAX_TOC_PAYLOAD);
      return;
    }
    Storage.getInstance().putFile('cache_tocs.json', payload);
  }

    private scheduleSave(): void {
    if (this.saveTimerId !== -1) {
      clearTimeout(this.saveTimerId);
    }
    this.saveTimerId = setTimeout(() => {
      this.saveChapters();
      this.saveTimerId = -1;
    }, 500) as number;
  }

    flush(): void {
    if (this.saveTimerId !== -1) {
      clearTimeout(this.saveTimerId);
      this.saveTimerId = -1;
    }
    this.saveChapters();
    this.saveTocs();
  }
}
