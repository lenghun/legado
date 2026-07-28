import { fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { ChapterItem } from './BookSourceEngine';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'LocalBookManager';
const DOMAIN = 0x9905;

interface LocalChapter {
  name: string;
  content: string;
}

interface LocalBookData {
  bookName: string;
  chapters: LocalChapter[];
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
      if (file) { try { fileIo.closeSync(file); } catch (e) { /* ignore */ } }
    }

    hilog.info(DOMAIN, TAG, 'Imported: %s, %d chapters, file: %s', bookName, chapters.length, filePath);

    const chapterList: ChapterItem[] = chapters.map((ch: LocalChapter, idx: number) => {
      return { name: ch.name, url: `local://${bookKey}/${idx}` } as ChapterItem;
    });
    const result: ImportResult = { bookKey: bookKey, chapters: chapterList };
    return result;
  }

  getChapterList(bookKey: string): ChapterItem[] {
    const data = this.getBookData(bookKey);
    if (!data) return [];
    return data.chapters.map((ch: LocalChapter, idx: number): ChapterItem => {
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
    } catch {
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

  private parseChapters(content: string): LocalChapter[] {
    const chapters: LocalChapter[] = [];
    // Match chapter headings: 第X章/节/回/卷 标题
    const regex = /^第[一二三四五六七八九十百千零\d]+[章节回卷]\s*.+/gm;
    const matches: number[] = [];
    let match: RegExpExecArray | null;
    while ((match = regex.exec(content)) !== null) {
      matches.push(match.index);
    }

    if (matches.length === 0) {
      // No chapter headings — split by ~3000 chars
      const chunkSize = 3000;
      for (let i = 0; i < content.length; i += chunkSize) {
        const chunk = content.substring(i, Math.min(i + chunkSize, content.length)).trim();
        if (chunk) {
          chapters.push({ name: `第${chapters.length + 1}节`, content: chunk });
        }
      }
      return chapters;
    }

    for (let i = 0; i < matches.length; i++) {
      const start = matches[i];
      const end = i + 1 < matches.length ? matches[i + 1] : content.length;
      const section = content.substring(start, end);
      const lineEnd = section.indexOf('\n');
      const name = lineEnd > 0 ? section.substring(0, lineEnd).trim() : section.substring(0, 20).trim();
      const body = lineEnd > 0 ? section.substring(lineEnd + 1).trim() : '';
      chapters.push({ name: name, content: body });
    }

    // Content before first chapter heading (if any)
    if (matches[0] > 0) {
      const intro = content.substring(0, matches[0]).trim();
      if (intro.length > 20) {
        chapters.unshift({ name: '序章', content: intro });
      }
    }

    return chapters;
  }
}
