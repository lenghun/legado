/**
 * IBookSourceEngine — 书源引擎接口（可测试性抽象）。
 * 从 BookSourceEngine 提取接口，使 ChapterLoader / ChapterListLoader
 * 可接受 mock 引擎注入，实现端到端 UT 用 mock 数据固化测试。
 *
 * ArkTS 严格模式：禁止 any/unknown/delete/Set。
 */
import { BookItem, BookInfo, ChapterItem } from './BookSourceTypes';

export interface IBookSourceEngine {
  search(sourceCode: string, keyword: string, page: number): Promise<BookItem[]>;
  bookInfo(sourceCode: string, bookUrl: string): Promise<BookInfo>;
  chapterList(sourceCode: string, tocUrl: string): Promise<ChapterItem[]>;
  chapterContent(sourceCode: string, chapterUrl: string): Promise<string>;
}
