
import { BookSourceManager } from './BookSourceManager';
import { BookshelfManager, BookshelfItem } from './BookshelfManager';
import { BookSourceEngine, BookItem } from './BookSourceEngine';

export interface SourceOption {
  url: string;
  name: string;
  isCurrent: boolean;
  isAssociated: boolean;
  status: string;
  chapterCount: number; // -1 = 未知/未探测
  lastChapter: string;
}

/** 探测结果（章节数+最新章名） */
export interface ProbeResult {
  chapterCount: number;
  lastChapter: string;
}

/** 排序稳定化包装（携带原下标） */
interface SortWrap {
  opt: SourceOption;
  idx: number;
}

/** 纯函数：章节数降序固定排序；-1（未探测/未命中）沉底；当前源不置顶，完全参与排序；稳定排序 */
export function sortSourceOptions(options: SourceOption[]): SourceOption[] {
  const wraps: SortWrap[] = [];
  for (let i = 0; i < options.length; i++) {
    wraps.push({ opt: options[i], idx: i });
  }
  wraps.sort((a: SortWrap, b: SortWrap) => {
    const ac = a.opt.chapterCount;
    const bc = b.opt.chapterCount;
    // -1 沉底；其余章节数降序
    if (ac >= 0 && bc >= 0 && ac !== bc) return bc - ac;
    if (ac >= 0 && bc < 0) return -1;
    if (ac < 0 && bc >= 0) return 1;
    // 同级保持原序（稳定）
    return a.idx - b.idx;
  });
  const out: SourceOption[] = [];
  for (const w of wraps) { out.push(w.opt); }
  return out;
}

export class SwitchSourceManager {
  private engine: BookSourceEngine = BookSourceEngine.getInstance();

  buildOptions(bookKey: string): SourceOption[] {
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (!item) return [];

    const srcMgr = BookSourceManager.getInstance();
    const allSources = srcMgr.getSources();
    const options: SourceOption[] = [];
    const currentSrc = srcMgr.getSource(item.activeSourceUrl);
    if (currentSrc) {
      options.push({ url: item.activeSourceUrl, name: currentSrc.name, isCurrent: true, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' });
    }
    for (const url of item.sourceUrls) {
      if (url === item.activeSourceUrl) continue;
      const s = srcMgr.getSource(url);
      if (s) {
        options.push({ url: url, name: s.name, isCurrent: false, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' });
      }
    }
    for (const s of allSources) {
      if (!item.sourceUrls.includes(s.url)) {
        options.push({ url: s.url, name: s.name, isCurrent: false, isAssociated: false, status: '搜索中...', chapterCount: -1, lastChapter: '' });
      }
    }
    return sortSourceOptions(options);
  }

  async autoSearchUnassociated(item: BookshelfItem, options: SourceOption[], onUpdate: (idx: number, status: string, isAssociated?: boolean, chapterCount?: number, lastChapter?: string) => void): Promise<void> {
    const srcMgr = BookSourceManager.getInstance();
    const promises = options.map(async (opt: SourceOption, idx: number) => {
      if (opt.isAssociated || opt.isCurrent) return;
      const sourceCode = srcMgr.getSourceCode(opt.url);
      if (!sourceCode) { onUpdate(idx, '未找到'); return; }
      try {
        const results = await this.engine.search(sourceCode, item.bookName, 1);
        if (results.length === 0) { onUpdate(idx, '未找到'); return; }
        const match = results.find((b: BookItem) => b.name === item.bookName) || results[0];
        BookshelfManager.getInstance().addBook(item.bookName, item.author, opt.url, match.bookUrl, match.coverUrl);
        // 命中后追加探测章节数/最新章（静默降级，不影响面板）
        const probed = await this.probeSourceChapterInfo(srcMgr, opt.url, match.bookUrl);
        onUpdate(idx, '已找到', true, probed.chapterCount, probed.lastChapter);
      } catch (e) {
        onUpdate(idx, '未找到');
      }
    });
    await Promise.all(promises);
  }

  /** 探测单源章节数和最新章名（bookInfo→chapterList），失败静默降级为 -1/空串 */
  async probeSourceChapterInfo(srcMgr: BookSourceManager, url: string, bookUrl: string): Promise<ProbeResult> {
    const fallback: ProbeResult = { chapterCount: -1, lastChapter: '' };
    try {
      const sourceCode = srcMgr.getSourceCode(url);
      if (!sourceCode) return fallback;
      const info = await this.engine.bookInfo(sourceCode, bookUrl);
      const tocUrl = (info && info.tocUrl) ? info.tocUrl : bookUrl;
      const chapters = await this.engine.chapterList(sourceCode, tocUrl);
      if (!chapters || chapters.length === 0) return fallback;
      const ret: ProbeResult = { chapterCount: chapters.length, lastChapter: chapters[chapters.length - 1].name };
      return ret;
    } catch (e) {
      return fallback;
    }
  }

  /** 探测已关联源（含当前源）的章节数/最新章；bookUrls 里没有该书源映射时静默跳过 */
  async probeAssociatedSource(item: BookshelfItem, url: string, options: SourceOption[], onUpdate: (idx: number, status: string, isAssociated?: boolean, chapterCount?: number, lastChapter?: string) => void): Promise<void> {
    const srcMgr = BookSourceManager.getInstance();
    const bookUrl = BookshelfManager.getInstance().getBookUrl(item.bookKey, url);
    if (!bookUrl) return;
    const probed = await this.probeSourceChapterInfo(srcMgr, url, bookUrl);
    if (probed.chapterCount < 0) return; // 探测失败保持 -1 沉底
    const idx = options.findIndex((o: SourceOption) => o.url === url);
    if (idx < 0) return;
    onUpdate(idx, '', undefined, probed.chapterCount, probed.lastChapter);
  }

  async selectSource(opt: SourceOption, idx: number, bookKey: string, onUpdate: (idx: number, status: string, isAssociated?: boolean) => void, onSwitch: (bookKey: string, url: string) => void, onClose: () => void): Promise<void> {
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (!item) return;
    if (opt.isAssociated) {
      onSwitch(bookKey, opt.url); onClose(); return;
    }
    if (opt.status === '搜索中...' || opt.status === '未找到') return;
    onUpdate(idx, '搜索中...');
    const srcMgr = BookSourceManager.getInstance();
    const sourceCode = srcMgr.getSourceCode(opt.url);
    if (!sourceCode) { onUpdate(idx, '未找到'); return; }
    try {
      const results = await this.engine.search(sourceCode, item.bookName, 1);
      if (results.length === 0) { onUpdate(idx, '未找到'); return; }
      const match = results.find((b: BookItem) => b.name === item.bookName) || results[0];
      BookshelfManager.getInstance().addBook(item.bookName, item.author, opt.url, match.bookUrl, match.coverUrl);
      onUpdate(idx, '已找到', true);
      setTimeout(() => { onSwitch(bookKey, opt.url); onClose(); }, 800);
    } catch (e) {
      onUpdate(idx, '未找到');
    }
  }

  static updateSourceStatus(options: SourceOption[], idx: number, status: string, isAssociated?: boolean, chapterCount?: number, lastChapter?: string): SourceOption[] {
    return options.map((s: SourceOption, i: number) => {
      if (i === idx) {
        return {
          url: s.url, name: s.name, isCurrent: s.isCurrent,
          isAssociated: isAssociated !== undefined ? isAssociated : s.isAssociated,
          status: status,
          chapterCount: chapterCount !== undefined ? chapterCount : s.chapterCount,
          lastChapter: lastChapter !== undefined ? lastChapter : s.lastChapter,
        };
      }
      return s;
    });
  }
}
