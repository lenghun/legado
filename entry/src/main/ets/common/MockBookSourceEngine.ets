import { IBookSourceEngine } from '@audiobook/source-core';
import { BookItem, BookInfo, ChapterItem } from '@audiobook/source-core';

export type MockScenario =
  | 'normal'
  | 'empty_toc'
  | 'empty_content'
  | 'timeout'
  | 'json_format'
  | 'antibot_content'
  | 'garbage_content';


const ruleSearchNormal: Record<string, string> = { 'bookList': '$.data', 'name': '$.name', 'author': '$.author', 'bookUrl': '$.url' };
const sourceNormalObj: Record<string, Object> = { 'bookSourceName': '测试书源', 'bookSourceUrl': 'https://mock-source.test', 'searchUrl': 'https://mock-source.test/search?q={{key}}', 'ruleSearch': ruleSearchNormal, 'enabled': true };
export const MOCK_SOURCE_CODE_NORMAL: string = JSON.stringify(sourceNormalObj);

export const MOCK_SEARCH_RESULTS: BookItem[] = [
  { name: '斗破苍穹', author: '天蚕土豆', bookUrl: '/book/1', coverUrl: '', intro: '一部玄幻小说', lastChapter: '第一千章 完结', kind: '玄幻' },
  { name: '斗罗大陆', author: '唐家三少', bookUrl: '/book/2', coverUrl: '', intro: '一部奇幻小说', lastChapter: '第五百章 完结', kind: '奇幻' },
  { name: '凡人修仙传', author: '忘语', bookUrl: '/book/3', coverUrl: '', intro: '一部仙侠小说', lastChapter: '第八百章 完结', kind: '仙侠' },
];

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

export const MOCK_CHAPTER_LIST: ChapterItem[] = [
  { name: '第一章 天才少年', url: '/ch/1' },
  { name: '第二章 陨落的天才', url: '/ch/2' },
  { name: '第三章 觉醒', url: '/ch/3' },
  { name: '第四章 修炼', url: '/ch/4' },
  { name: '第五章 突破', url: '/ch/5' },
];

export const MOCK_CHAPTER_CONTENT =
  '萧炎是一名天才少年，年仅十五岁便突破了斗者境界，成为了家族中最年轻的斗者。\n' +
  '然而，就在他意气风发之时，体内的斗气却突然消失，成了一个废人。\n' +
  '从此，他从天才跌落成了废物，受尽了冷眼和嘲笑。\n' +
  '但没有人知道，他体内的斗气并没有消失，而是被一个神秘的灵魂吸收了。\n' +
  '药老告诉萧炎，只要他帮助自己恢复实力，就可以重新拥有斗气，甚至比以前更强。\n' +
  '萧炎答应了药老的条件，开始了艰苦的修炼之路。他每天都在药老的指导下炼药、修炼，虽然辛苦，但他知道这是他重新崛起的唯一机会。';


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
    // P0-2 可读性校验测试场景：反爬验证页文案（黑名单关键词 + 够长）
    if (this.scenario === 'antibot_content') {
      return '请开启JavaScript并刷新页面重试。访问过于频繁，请完成人机验证后继续访问本站。'.repeat(10);
    }
    // P0-2 可读性校验测试场景：垃圾短文案（<50字硬失败）
    if (this.scenario === 'garbage_content') {
      return '加载失败';
    }
    if (this.scenario === 'json_format') {
      return JSON.stringify({ content: MOCK_CHAPTER_CONTENT, title: '第一章' });
    }
    return MOCK_CHAPTER_CONTENT;
  }
}
