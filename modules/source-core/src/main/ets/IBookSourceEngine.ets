import { BookItem, BookInfo, ChapterItem } from './BookSourceTypes';

export interface IBookSourceEngine {
  search(sourceCode: string, keyword: string, page: number): Promise<BookItem[]>;
  bookInfo(sourceCode: string, bookUrl: string): Promise<BookInfo>;
  chapterList(sourceCode: string, tocUrl: string): Promise<ChapterItem[]>;
  chapterContent(sourceCode: string, chapterUrl: string): Promise<string>;
}
