import { BookSourceEngine } from './BookSourceEngine';
import { BookItem } from '@audiobook/source-core';

/**
 * 页面发起书源搜索的唯一入口（INV-01）。
 *
 * 为什么存在：搜书是 pages/BookshelfActions 的业务，但「怎么选引擎、并发怎么限」属于
 * 引擎层。页面只传 sourceCode/关键词/页码，不持有引擎实例。
 * 并发控制仍留在 doSearch（40 worker 池），本函数只做单源一次调用。
 */
export async function searchSourceBooks(sourceCode: string, keyword: string, page: number): Promise<BookItem[]> {
  return BookSourceEngine.getInstance().search(sourceCode, keyword, page);
}
