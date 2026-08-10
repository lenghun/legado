/**
 * SwitchSourceManager — 换源逻辑管理。
 * 从 ReaderPage 提取，纯逻辑可测试。
 */

import { BookSourceManager } from './BookSourceManager';
import { BookshelfManager, BookshelfItem } from './BookshelfManager';
import { BookSourceEngine, BookItem } from './BookSourceEngine';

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

    // 1. 当前书源 — 排第一
    const currentSrc = srcMgr.getSource(item.activeSourceUrl);
    if (currentSrc) {
      options.push({ url: item.activeSourceUrl, name: currentSrc.name, isCurrent: true, isAssociated: true, status: '' });
    }

    // 2. 已关联书源 — 紧随当前源，无论 available 都显示
    for (const url of item.sourceUrls) {
      if (url === item.activeSourceUrl) continue;
      const s = srcMgr.getSource(url);
      if (s) {
        options.push({ url: url, name: s.name, isCurrent: false, isAssociated: true, status: '' });
      }
    }

    // 3. 未关联书源 — 排最后，异步搜索
    for (const s of allSources) {
      if (!item.sourceUrls.includes(s.url)) {
        options.push({ url: s.url, name: s.name, isCurrent: false, isAssociated: false, status: '搜索中...' });
      }
    }

    // 排序：当前源 → 已关联 → 未关联（搜索中/未找到）
    return options.sort((a: SourceOption, b: SourceOption) => {
      if (a.isCurrent) return -1;
      if (b.isCurrent) return 1;
      if (a.isAssociated && !b.isAssociated) return -1;
      if (!a.isAssociated && b.isAssociated) return 1;
      return 0;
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
    // 已关联书源 — 直接切换，不检查 available
    if (opt.isAssociated) {
      onSwitch(bookKey, opt.url); onClose(); return;
    }
    // 未关联书源 — 搜索中或未找到不让点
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
}
