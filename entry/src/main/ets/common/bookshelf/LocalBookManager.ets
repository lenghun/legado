import { fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { ChapterItem } from '../source/BookSourceEngine';
import { parseChapters, ParsedChapter } from '@audiobook/source-core';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { keysToTrim, CHAPTER_CACHE_MAX, INDEX_CACHE_MAX } from '../platform/CacheTrimFlow';

interface OldBookData { bookName: string; chapters: ParsedChapter[]; }

const TAG = 'LocalBookManager';
const DOMAIN = 0x9905;

interface ChapterIndexData {
  bookName: string;
  chapterNames: string[];
}

interface ImportResult {
  bookKey: string;
  chapters: ChapterItem[];
}

export class LocalBookManager {
  private static instance: LocalBookManager | null = null;
  private filesDir: string = '';

  private constructor() {}

  static getInstance(): LocalBookManager {
    if (!LocalBookManager.instance) {
      LocalBookManager.instance = new LocalBookManager();
    }
    return LocalBookManager.instance;
  }

  init(ctx: common.UIAbilityContext): void {
    this.filesDir = ctx.filesDir;
    hilog.info(DOMAIN, TAG, 'filesDir: %s', this.filesDir);
  }

  /** 按章内存缓存：key = bookKey/idx → content */
  private chapterCache: Map<string, string> = new Map();

  /** 章节列表缓存：bookKey → ChapterIndexData */
  private indexCache: Map<string, ChapterIndexData> = new Map();

  // ---- 缓存上限自约束 ----

  /** 取出 chapterCache 的 key，按 Map 插入序（旧 → 新） */
  private chapterCacheKeys(): string[] {
    const keys: string[] = [];
    this.chapterCache.forEach((_value: string, key: string) => {
      keys.push(key);
    });
    return keys;
  }

  /** 取出 indexCache 的 key，按 Map 插入序（旧 → 新） */
  private indexCacheKeys(): string[] {
    const keys: string[] = [];
    this.indexCache.forEach((_value: ChapterIndexData, key: string) => {
      keys.push(key);
    });
    return keys;
  }

  /** 章节缓存按上限删最旧。为什么保留最新的：正在读的书在 clearOtherBooks 后始终处于最新一侧，
   *  删旧等于删别的书/很早之前读过的章，不会把当前章节踢出内存。 */
  private trimChapterCache(max: number): void {
    const doomed: string[] = keysToTrim(this.chapterCacheKeys(), max);
    for (let i = 0; i < doomed.length; i++) {
      this.chapterCache.delete(doomed[i]);
    }
    if (doomed.length > 0) {
      hilog.info(DOMAIN, TAG, 'chapterCache over limit: evicted %d oldest (max=%d)', doomed.length, max);
    }
  }

  /** 目录缓存按上限删最旧（同上：保留最近读过的书） */
  private trimIndexCache(max: number): void {
    const doomed: string[] = keysToTrim(this.indexCacheKeys(), max);
    for (let i = 0; i < doomed.length; i++) {
      this.indexCache.delete(doomed[i]);
    }
    if (doomed.length > 0) {
      hilog.info(DOMAIN, TAG, 'indexCache over limit: evicted %d oldest (max=%d)', doomed.length, max);
    }
  }

  /** 写后自约束：缓存上限不能只在内存告警 trim 时才收——长听书一轮跑下来照样能堆到 OOM。 */
  private enforceCacheLimits(): void {
    this.trimChapterCache(CHAPTER_CACHE_MAX);
    this.trimIndexCache(INDEX_CACHE_MAX);
  }

  /**
   * C1: 内存告警（CRITICAL）时的低风险降级——按插入序只删最旧的缓存条目，保留最近写入的。
   * 为什么现在能安全调用：本类与 ContentCache 一样是懒加载单例，getInstance() 只 new 空对象、
   * 不碰 fileIo/preferences，因此 MyAbilityStage 早于 EntryAbility.onCreate 调用本方法也不会崩；
   * 本方法只操作内存 Map，不做任何文件 IO，最坏情况只是缓存命中率变差。
   * 为什么不会影响正在播放：播放文本在 TTSManager.chunks 里，这里完全不碰 TTSManager。
   */
  trimCaches(maxChapters: number, maxIndex: number): void {
    this.trimChapterCache(maxChapters);
    this.trimIndexCache(maxIndex);
  }

  // ---- 文件路径 ----

  private bookDir(bookKey: string): string {
    return `${this.filesDir}/local_${bookKey}`;
  }

  private indexFilePath(bookKey: string): string {
    return `${this.bookDir(bookKey)}/index.json`;
  }

  private chapterFilePath(bookKey: string, idx: number): string {
    return `${this.bookDir(bookKey)}/chapter_${idx}.txt`;
  }

  /** 旧格式文件路径（用于兼容迁移） */
  private oldFilePath(bookKey: string): string {
    return `${this.filesDir}/local_${bookKey}.json`;
  }

  // ---- 章节列表 ----

  getChapterNames(bookKey: string): string[] {
    const cached = this.indexCache.get(bookKey);
    if (cached) return cached.chapterNames;
    try {
      this.migrateIfNeeded(bookKey);
      const indexPath = this.indexFilePath(bookKey);
      if (!fileIo.accessSync(indexPath)) return [];
      const text = fileIo.readTextSync(indexPath);
      const data = JSON.parse(text) as ChapterIndexData;
      this.indexCache.set(bookKey, data);
      this.enforceCacheLimits();
      return data.chapterNames;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getChapterNames failed: %s', (e as Error).message);
      return [];
    }
  }

  getChapterList(bookKey: string): ChapterItem[] {
    const names = this.getChapterNames(bookKey);
    return names.map((name: string, idx: number): ChapterItem => {
      return { name: name, url: `local://${bookKey}/${idx}` } as ChapterItem;
    });
  }

  // ---- 章节内容 ----

  /** 同步读单章 — 保留兼容，大文件场景建议用 getChapterContentAsync */
  getChapterContent(bookKey: string, chapterIndex: number): string {
    if (chapterIndex < 0) return '';
    const cacheKey = `${bookKey}/${chapterIndex}`;
    const cached = this.chapterCache.get(cacheKey);
    if (cached) return cached;
    this.clearOtherBooks(bookKey);
    try {
      this.migrateIfNeeded(bookKey);
      const filePath = this.chapterFilePath(bookKey, chapterIndex);
      if (!fileIo.accessSync(filePath)) return '';
      const content = fileIo.readTextSync(filePath);
      this.chapterCache.set(cacheKey, content);
      this.enforceCacheLimits();
      return content;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getChapterContent failed: %s', (e as Error).message);
      return '';
    }
  }

  /** 异步读单章 — 大文件场景推荐使用 */
  async getChapterContentAsync(bookKey: string, chapterIndex: number): Promise<string> {
    if (chapterIndex < 0) return '';
    const cacheKey = `${bookKey}/${chapterIndex}`;
    const cached = this.chapterCache.get(cacheKey);
    if (cached) return cached;
    this.clearOtherBooks(bookKey);
    try {
      this.migrateIfNeeded(bookKey);
      const filePath = this.chapterFilePath(bookKey, chapterIndex);
      if (!fileIo.accessSync(filePath)) return '';
      const file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      try {
        const content = fileIo.readTextSync(filePath);
        this.chapterCache.set(cacheKey, content);
        this.enforceCacheLimits();
        return content;
      } finally {
        try { fileIo.closeSync(file); } catch (e) { hilog.error(DOMAIN, TAG, 'closeSync failed: %s', (e as Error).message); }
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getChapterContentAsync failed: %s', (e as Error).message);
      return '';
    }
  }

  /** 换书阅读时释放非当前书的章节缓存（仅当前书保留） */
  private clearOtherBooks(bookKey: string): void {
    const prefix = `${bookKey}/`;
    const staleKeys: string[] = [];
    this.chapterCache.forEach((value: string, key: string) => {
      if (!key.startsWith(prefix)) {
        staleKeys.push(key);
      }
    });
    for (const key of staleKeys) {
      this.chapterCache.delete(key);
    }
    if (staleKeys.length > 0) {
      hilog.info(DOMAIN, TAG, 'clearOtherBooks: evicted %d stale keys for %s', staleKeys.length, bookKey);
    }
  }

  /** 写单章内容到文件 */
  writeChapterContent(bookKey: string, idx: number, content: string): void {
    let file: fileIo.File | null = null;
    try {
      const filePath = this.chapterFilePath(bookKey, idx);
      file = fileIo.openSync(filePath, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, content);
      // 清除缓存——防止getChapterContent返回旧内容
      this.chapterCache.delete(`${bookKey}/${idx}`);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'writeChapterContent failed: %s', String(e));
    } finally {
      if (file) { try { fileIo.closeSync(file); } catch (e) { hilog.error(DOMAIN, TAG, 'closeSync failed: %s', (e as Error).message); } }
    }
  }

  // ---- 导入 ----

  async importBook(bookName: string, content: string): Promise<ImportResult> {
    const bookKey = `local_${bookName.replace(/\s+/g, '_')}`;
    const chapters = this.parseChaptersFromText(content);

    // 创建目录
    const dir = this.bookDir(bookKey);
    try {
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir);
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'importBook mkdir failed: %s', String(e));
    }

    // 写章节列表索引文件（小文件）
    const chapterNames: string[] = chapters.map((ch: ParsedChapter): string => ch.name);
    const indexData: ChapterIndexData = { bookName: bookName, chapterNames: chapterNames };
    let indexFile: fileIo.File | null = null;
    try {
      indexFile = fileIo.openSync(this.indexFilePath(bookKey), fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(indexFile.fd, JSON.stringify(indexData));
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'importBook write index failed: %s', String(e));
    } finally {
      if (indexFile) { try { fileIo.closeSync(indexFile); } catch (e) { hilog.error(DOMAIN, TAG, 'closeSync failed: %s', (e as Error).message); } }
    }

    // 每章内容单独写文件（写盘即持久化，不灌内存缓存）
    for (let i = 0; i < chapters.length; i++) {
      this.writeChapterContent(bookKey, i, chapters[i].content);
    }

    // 缓存索引
    this.indexCache.set(bookKey, indexData);
    this.enforceCacheLimits();

    // 删除旧的整本 JSON 文件（如有）
    try {
      const oldPath = this.oldFilePath(bookKey);
      if (fileIo.accessSync(oldPath)) {
        fileIo.unlinkSync(oldPath);
        hilog.info(DOMAIN, TAG, 'Removed old format file: %s', oldPath);
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'importBook remove old file failed: %s', String(e));
    }

    hilog.info(DOMAIN, TAG, 'Imported: %s, %d chapters, dir: %s', bookName, chapters.length, dir);

    const chapterList: ChapterItem[] = chapters.map((ch: ParsedChapter, idx: number): ChapterItem => {
      return { name: ch.name, url: `local://${bookKey}/${idx}` } as ChapterItem;
    });
    const result: ImportResult = { bookKey: bookKey, chapters: chapterList };
    return result;
  }

  // ---- 查询/删除 ----

  hasBook(bookKey: string): boolean {
    try {
      this.migrateIfNeeded(bookKey);
      return fileIo.accessSync(this.indexFilePath(bookKey));
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'hasBook accessSync failed: %s', (e as Error).message);
      return false;
    }
  }

  removeBook(bookKey: string): void {
    // 清缓存
    this.indexCache.delete(bookKey);
    const prefix = `${bookKey}/`;
    this.chapterCache.forEach((_v: string, k: string) => {
      if (k.startsWith(prefix)) this.chapterCache.delete(k);
    });

    // 删除章节目录
    try {
      const dir = this.bookDir(bookKey);
      if (fileIo.accessSync(dir)) {
        this.removeDirRecursive(dir);
        hilog.info(DOMAIN, TAG, 'Removed: %s', bookKey);
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'removeBook failed: %s', (e as Error).message);
    }

    // 删除旧的整本 JSON 文件（如有）
    try {
      const oldPath = this.oldFilePath(bookKey);
      if (fileIo.accessSync(oldPath)) {
        fileIo.unlinkSync(oldPath);
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'removeBook old file failed: %s', (e as Error).message);
    }
  }

  // ---- 旧数据迁移 ----

  /** 检测旧格式并迁移为按章存储 */
  private migrateIfNeeded(bookKey: string): void {
    try {
      const oldPath = this.oldFilePath(bookKey);
      if (!fileIo.accessSync(oldPath)) return;
      const indexPath = this.indexFilePath(bookKey);
      if (fileIo.accessSync(indexPath)) return; // 已有新格式，跳过

      hilog.info(DOMAIN, TAG, 'Migrating old format: %s', bookKey);
      const text = fileIo.readTextSync(oldPath);
      const oldData = JSON.parse(text) as OldBookData;

      // 创建目录
      const dir = this.bookDir(bookKey);
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir);
      }

      // 写索引
      const chapterNames: string[] = oldData.chapters.map((ch: ParsedChapter): string => ch.name);
      const indexData: ChapterIndexData = { bookName: oldData.bookName, chapterNames: chapterNames };
      let indexFile: fileIo.File | null = null;
      try {
        indexFile = fileIo.openSync(indexPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
        fileIo.writeSync(indexFile.fd, JSON.stringify(indexData));
      } finally {
        if (indexFile) { try { fileIo.closeSync(indexFile); } catch (e) {} }
      }

      // 每章写文件
      for (let i = 0; i < oldData.chapters.length; i++) {
        this.writeChapterContent(bookKey, i, oldData.chapters[i].content);
      }
      this.indexCache.set(bookKey, indexData);
      this.enforceCacheLimits();

      // 删除旧文件
      fileIo.unlinkSync(oldPath);
      hilog.info(DOMAIN, TAG, 'Migration complete: %s, %d chapters', bookKey, oldData.chapters.length);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'migrateIfNeeded failed: %s', (e as Error).message);
    }
  }

  // ---- 工具方法 ----

  private removeDirRecursive(dirPath: string): void {
    try {
      const names = fileIo.listFileSync(dirPath);
      for (let i = 0; i < names.length; i++) {
        const childPath = `${dirPath}/${names[i]}`;
        try {
          fileIo.unlinkSync(childPath);
        } catch (e) {
          // 子目录时递归，但当前设计不会出现子目录
        }
      }
      fileIo.rmdirSync(dirPath);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'removeDirRecursive failed: %s', String(e));
    }
  }

  private parseChaptersFromText(content: string): ParsedChapter[] {
    return parseChapters(content);
  }
}
