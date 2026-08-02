/**
 * SwitchSourceManager — 换源逻辑管理。
 * 从 ReaderPage 提取，纯逻辑可测试。
 */

import { BookSourceManager, BookSource } from './BookSourceManager';
import { BookshelfManager, BookshelfItem } from './BookshelfManager';
import { BookSourceEngine, BookItem, ChapterItem } from './BookSourceEngine';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'SwitchSourceManager';
const DOMAIN = 0x9901;

export interface SourceOption {
  url: string;
  name: string;
  isCurrent: boolean;
  isAssociated: boolean;
  status: string;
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
      options.push({ url: item.activeSourceUrl, name: currentSrc.name, isCurrent: true, isAssociated: true, status: '' });
    }
    for (const url of item.sourceUrls) {
      if (url === item.activeSourceUrl) continue;
      const s = srcMgr.getSource(url);
      if (s && s.available) {
        options.push({ url: url, name: s.name, isCurrent: false, isAssociated: true, status: '' });
      }
    }
    for (const s of allSources) {
      if (!item.sourceUrls.includes(s.url)) {
        options.push({ url: s.url, name: s.name, isCurrent: false, isAssociated: false, status: '搜索中...' });
      }
    }

    return options.sort((a: SourceOption, b: SourceOption) => {
      if (a.isCurrent) return -1;
      if (b.isCurrent) return 1;
      const aPriority = a.isAssociated || a.status === '已找到' ? 0 : a.status === '搜索中...' ? 1 : 2;
      const bPriority = b.isAssociated || b.status === '已找到' ? 0 : b.status === '搜索中...' ? 1 : 2;
      return aPriority - bPriority;
    });
  }

  async autoSearchUnassociated(item: BookshelfItem, options: SourceOption[], onUpdate: (idx: number, status: string, isAssociated?: boolean) => void): Promise<void> {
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
        onUpdate(idx, '已找到', true);
      } catch (e) {
        onUpdate(idx, '未找到');
      }
    });
    await Promise.all(promises);
  }

  async selectSource(opt: SourceOption, idx: number, bookKey: string, onUpdate: (idx: number, status: string, isAssociated?: boolean) => void, onSwitch: (bookKey: string, url: string) => void, onClose: () => void): Promise<void> {
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (!item) return;
    if (opt.isAssociated) { onSwitch(bookKey, opt.url); onClose(); return; }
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

  static updateSourceStatus(options: SourceOption[], idx: number, status: string, isAssociated?: boolean): SourceOption[] {
    return options.map((s: SourceOption, i: number) => {
      if (i === idx) {
        return { url: s.url, name: s.name, isCurrent: s.isCurrent, isAssociated: isAssociated !== undefined ? isAssociated : s.isAssociated, status: status };
      }
      return s;
    });
  }

  /**
   * 在新源章节列表中按名匹配章节，返回索引。
   * 换源后保持阅读位置：同名章节 → 匹配索引；未找到 → -1（调用方回退到 0）。
   */
  static findChapterByName(chapters: ChapterItem[], name: string): number {
    if (!name || name.length === 0) return -1;
    for (let i = 0; i < chapters.length; i++) {
      if (chapters[i].name === name) return i;
    }
    return -1;
  }
}
