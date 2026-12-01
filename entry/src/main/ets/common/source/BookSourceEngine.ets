import { BookItem, BookInfo, ChapterItem, BookSource } from '@audiobook/source-core';
import { extractArray, splitMergedChapters } from '@audiobook/source-core';
import type { IBookSourceEngine } from '@audiobook/source-core';
import { ArkBookSourceEngine } from './ArkBookSourceEngine';

export { BookItem, BookInfo, ChapterItem, BookSource } from '@audiobook/source-core';
export { extractArray, splitMergedChapters } from '@audiobook/source-core';
export type { IBookSourceEngine } from '@audiobook/source-core';

const TAG = 'BookSourceEngine';

/**
 * 书源引擎门面（L4，2026-11-05）。
 *
 * 历史：v2.1 ~ v2.3.15 用 1px 隐藏 bridge WebView（ArkWeb/Chromium）执行规则，
 * 代价是常驻 render 进程（口径 48~61MB），并由此衍生出「懒挂载 / 空闲释放 / 熔断」一整套路机制。
 *
 * 现在：规则引擎全部迁到 ArkTS（RuleEngineCore + ArkBookSourceEngine），无 WebView、无 render 进程、
 * 无挂载状态机。设计见 `docs/design/34-规则引擎ArkTS化-L4.md`；旧引擎实现保存在
 * `docs/reference/bridge-engine.html`（仅作 parity 基线与回滚参考，不参与运行时）。
 */
export class BookSourceEngine implements IBookSourceEngine {
  private static instance: BookSourceEngine | null = null;
  private ark: ArkBookSourceEngine = new ArkBookSourceEngine();

  static getInstance(): BookSourceEngine {
    if (!BookSourceEngine.instance) {
      BookSourceEngine.instance = new BookSourceEngine();
    }
    return BookSourceEngine.instance;
  }

  /**
   * 兼容旧调用点（页面退出时调用）。
   * ArkTS 引擎没有常驻资源/在飞请求表，无需释放；保留空实现是为了不逼上层改调用点。
   */
  markDetached(): void {
  }

  async search(sourceCode: string, keyword: string, page: number = 1): Promise<BookItem[]> {
    return this.ark.search(sourceCode, keyword, page);
  }

  async bookInfo(sourceCode: string, bookUrl: string): Promise<BookInfo> {
    return this.ark.bookInfo(sourceCode, bookUrl);
  }

  async chapterList(sourceCode: string, tocUrl: string): Promise<ChapterItem[]> {
    return splitMergedChapters(await this.ark.chapterList(sourceCode, tocUrl));
  }

  async chapterContent(sourceCode: string, chapterUrl: string): Promise<string> {
    return this.ark.chapterContent(sourceCode, chapterUrl);
  }
}
