import { fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { ChapterItem } from './BookSourceEngine';
import { parseChapters as parseChaptersPure, ParsedChapter } from './TxtParser';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'LocalBookManager';
const DOMAIN = 0x9905;

interface LocalBookData {
  bookName: string;
  chapters: ParsedChapter[];
}

interface ImportResult {
  bookKey: string;
  chapters: ChapterItem[];
}

/**
 * LocalBookManager — 本地 TXT 书籍导入与读取。
 * 解析 TXT 章节标题（第X章/节/回/卷），存储为 JSON 文件。
 */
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

  private bookCache: Map<string, LocalBookData> = new Map();

  private bookFilePath(bookKey: string): string {
    return `${this.filesDir}/local_${bookKey}.json`;
  }

  /** Load book data from file (with in-memory cache) */
  private getBookData(bookKey: string): LocalBookData | null {
    // Check in-memory cache first
    const cached = this.bookCache.get(bookKey);
    if (cached) return cached;
    // Load from file
    try {
      const filePath = this.bookFilePath(bookKey);
      if (!fileIo.accessSync(filePath)) return null;
      const text = fileIo.readTextSync(filePath);
      const data = JSON.parse(text) as LocalBookData;
      this.bookCache.set(bookKey, data); // cache for subsequent calls
      return data;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getBookData failed: %s', (e as Error).message);
      return null;
    }
  }

  async importBook(bookName: string, content: string): Promise<ImportResult> {
    const bookKey = `local_${bookName.replace(/\s+/g, '_')}`;
    const chapters = this.parseChapters(content);
    const data: LocalBookData = { bookName: bookName, chapters: chapters };

    const filePath = this.bookFilePath(bookKey);
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(filePath, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE);
      fileIo.writeSync(file.fd, JSON.stringify(data));
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'importBook write failed: %s', String(e));
    } finally {
      if (file) { try { fileIo.closeSync(file); } catch (e) { hilog.error(DOMAIN, TAG, 'closeSync failed: %s', (e as Error).message); } }
    }

    hilog.info(DOMAIN, TAG, 'Imported: %s, %d chapters, file: %s', bookName, chapters.length, filePath);

    const chapterList: ChapterItem[] = chapters.map((ch: ParsedChapter, idx: number) => {
      return { name: ch.name, url: `local://${bookKey}/${idx}` } as ChapterItem;
    });
    const result: ImportResult = { bookKey: bookKey, chapters: chapterList };
    return result;
  }

  getChapterList(bookKey: string): ChapterItem[] {
    const data = this.getBookData(bookKey);
    if (!data) return [];
    return data.chapters.map((ch: ParsedChapter, idx: number): ChapterItem => {
      return { name: ch.name, url: `local://${bookKey}/${idx}` };
    });
  }

  getChapterContent(bookKey: string, chapterIndex: number): string {
    const data = this.getBookData(bookKey);
    if (!data || chapterIndex < 0 || chapterIndex >= data.chapters.length) return '';
    return data.chapters[chapterIndex].content;
  }

  hasBook(bookKey: string): boolean {
    try {
      return fileIo.accessSync(this.bookFilePath(bookKey));
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'hasBook accessSync failed: %s', (e as Error).message);
      return false;
    }
  }

  removeBook(bookKey: string): void {
    this.bookCache.delete(bookKey); // clear in-memory cache
    try {
      const filePath = this.bookFilePath(bookKey);
      if (fileIo.accessSync(filePath)) {
        fileIo.unlinkSync(filePath);
        hilog.info(DOMAIN, TAG, 'Removed: %s', bookKey);
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'removeBook failed: %s', (e as Error).message);
    }
  }

  private parseChapters(content: string): ParsedChapter[] {
    return parseChaptersPure(content);
  }
}
