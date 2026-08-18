/**
 * MockBookSourceEngine — 用于端到端 UT 的 mock 引擎。
 * 实现 IBookSourceEngine 接口，用固化数据模拟书源搜索→章节加载→内容显示。
 *
 * Mock 数据覆盖 5 种场景:
 *   1. 正常搜书→阅读（正向）
 *   2. 书源返回空目录（边界）
 *   3. 章节内容为空（边界）
 *   4. 网络超时（异常）
 *   5. 书源返回 JSON 格式（兼容）
 *
 * ArkTS 严格模式：禁止 any/unknown/delete/Set。
 */
import { IBookSourceEngine } from './IBookSourceEngine';
import { BookItem, BookInfo, ChapterItem } from './BookSourceTypes';

/** Mock 场景类型 */
export type MockScenario =
  | 'normal'
  | 'empty_toc'
  | 'empty_content'
  | 'timeout'
  | 'json_format';

/** ============ 固化 Mock 数据 ============ */

/** Mock 书源代码（Legado JSON 格式） */
const ruleSearchNormal: Record<string, string> = { 'bookList': '$.data', 'name': '$.name', 'author': '$.author', 'bookUrl': '$.url' };
const sourceNormalObj: Record<string, Object> = { 'bookSourceName': '测试书源', 'bookSourceUrl': 'https://mock-source.test', 'searchUrl': 'https://mock-source.test/search?q={{key}}', 'ruleSearch': ruleSearchNormal, 'enabled': true };
export const MOCK_SOURCE_CODE_NORMAL: string = JSON.stringify(sourceNormalObj);

/** Mock 搜索结果（多本书） */
export const MOCK_SEARCH_RESULTS: BookItem[] = [
  { name: '斗破苍穹', author: '天蚕土豆', bookUrl: '/book/1', coverUrl: '', intro: '一部玄幻小说', lastChapter: '第一千章 完结', kind: '玄幻' },
  { name: '斗罗大陆', author: '唐家三少', bookUrl: '/book/2', coverUrl: '', intro: '一部奇幻小说', lastChapter: '第五百章 完结', kind: '奇幻' },
  { name: '凡人修仙传', author: '忘语', bookUrl: '/book/3', coverUrl: '', intro: '一部仙侠小说', lastChapter: '第八百章 完结', kind: '仙侠' },
];

/** Mock 书籍信息 */
export const MOCK_BOOK_INFO: BookInfo = {
  name: '斗破苍穹',
  author: '天蚕土豆',
  bookUrl: '/book/1',
  coverUrl: '',
  intro: '一部玄幻小说',
  lastChapter: '第一千章 完结',
  kind: '玄幻',
  tocUrl: '/book/1/chapters',
};

/** Mock 章节列表（多章） */
export const MOCK_CHAPTER_LIST: ChapterItem[] = [
  { name: '第一章 天才少年', url: '/ch/1' },
  { name: '第二章 陨落的天才', url: '/ch/2' },
  { name: '第三章 觉醒', url: '/ch/3' },
  { name: '第四章 修炼', url: '/ch/4' },
  { name: '第五章 突破', url: '/ch/5' },
];

/** Mock 章节内容（正文） */
export const MOCK_CHAPTER_CONTENT =
  '萧炎是一名天才少年，年仅十五岁便突破了斗者境界，成为了家族中最年轻的斗者。\n' +
  '然而，就在他意气风发之时，体内的斗气却突然消失，成了一个废人。\n' +
  '从此，他从天才跌落成了废物，受尽了冷眼和嘲笑。\n' +
  '但没有人知道，他体内的斗气并没有消失，而是被一个神秘的灵魂吸收了。\n' +
  '药老告诉萧炎，只要他帮助自己恢复实力，就可以重新拥有斗气，甚至比以前更强。\n' +
  '萧炎答应了药老的条件，开始了艰苦的修炼之路。他每天都在药老的指导下炼药、修炼，虽然辛苦，但他知道这是他重新崛起的唯一机会。';

/** ============ Mock 引擎实现 ============ */

export class MockBookSourceEngine implements IBookSourceEngine {
  private scenario: MockScenario;
  public searchCallCount: number = 0;
  public bookInfoCallCount: number = 0;
  public chapterListCallCount: number = 0;
  public chapterContentCallCount: number = 0;
  public lastSearchKeyword: string = '';

  constructor(scenario: MockScenario = 'normal') {
    this.scenario = scenario;
  }

  async search(sourceCode: string, keyword: string, page: number): Promise<BookItem[]> {
    this.searchCallCount++;
    this.lastSearchKeyword = keyword;
    if (this.scenario === 'timeout') {
      throw new Error('Timeout: search');
    }
    if (this.scenario === 'json_format') {
      // 模拟书源返回 JSON 字符串而非数组 — extractArray 应处理
      return MOCK_SEARCH_RESULTS;
    }
    return MOCK_SEARCH_RESULTS;
  }

  async bookInfo(sourceCode: string, bookUrl: string): Promise<BookInfo> {
    this.bookInfoCallCount++;
    if (this.scenario === 'timeout') {
      throw new Error('Timeout: bookInfo');
    }
    return MOCK_BOOK_INFO;
  }

  async chapterList(sourceCode: string, tocUrl: string): Promise<ChapterItem[]> {
    this.chapterListCallCount++;
    if (this.scenario === 'timeout') {
      throw new Error('Timeout: chapterList');
    }
    if (this.scenario === 'empty_toc') {
      return [];
    }
    return MOCK_CHAPTER_LIST;
  }

  async chapterContent(sourceCode: string, chapterUrl: string): Promise<string> {
    this.chapterContentCallCount++;
    if (this.scenario === 'timeout') {
      throw new Error('Timeout: chapterContent');
    }
    if (this.scenario === 'empty_content') {
      return '';
    }
    if (this.scenario === 'json_format') {
      // 模拟书源返回 JSON 格式的章节内容
      return JSON.stringify({ content: MOCK_CHAPTER_CONTENT, title: '第一章' });
    }
    return MOCK_CHAPTER_CONTENT;
  }
}
