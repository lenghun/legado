/**
 * SelfTest — ArkTS module self-test, runs on device.
 * Tests BookSourceManager, BookshelfManager, ContentCache core logic.
 * Triggered from SourcePage "测试" button.
 */

import { BookSourceManager, BookSource } from '../common/BookSourceManager';
import { BookshelfManager, BookshelfItem } from '../common/BookshelfManager';
import { ContentCache } from '../common/ContentCache';
import { Storage } from '../common/Storage';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'SelfTest';
const DOMAIN = 0x9901;

export interface TestResult {
  name: string;
  passed: boolean;
  message: string;
}

export class SelfTest {
  static async run(): Promise<TestResult[]> {
    const results: TestResult[] = [];
    const src = BookSourceManager.getInstance();
    const shelf = BookshelfManager.getInstance();
    const cache = ContentCache.getInstance();

    // Ensure storage initialized
    if (!src.getAllSources()) {
      results.push({ name: 'Storage init', passed: false, message: 'Storage not initialized' });
      return results;
    }

    // === BookSourceManager tests ===

    // T1: parseSourceCode - Legado JSON
    const ruleSearch: Record<string, string> = { 'bookList': '.list' };
    const ruleContent: Record<string, string> = { 'content': '#content@text' };
    const sourceObj: Record<string, Object> = {
      'bookSourceName': '测试源',
      'bookSourceUrl': 'https://test.example.com',
      'enabled': true,
      'ruleSearch': ruleSearch,
      'ruleContent': ruleContent,
    };
    const legadoJson = JSON.stringify(sourceObj);
    const parsed = src.parseSourceCode(legadoJson);
    results.push(SelfTest.check('parseSourceCode - Legado JSON',
      parsed.name === '测试源' && parsed.url === 'https://test.example.com',
      `name=${parsed.name} url=${parsed.url}`));

    // T2: parseSourceCode - Tauri JS
    const tauriJs = '// @name 测试Tauri\n// @url https://tauri.test\nfunction search(){}';
    const parsed2 = src.parseSourceCode(tauriJs);
    results.push(SelfTest.check('parseSourceCode - Tauri JS',
      parsed2.name === '测试Tauri' && parsed2.url === 'https://tauri.test',
      `name=${parsed2.name} url=${parsed2.url}`));

    // T3: addSource + dedup
    src.addSource(parsed);
    src.addSource(parsed); // duplicate
    const count1 = src.getAllSources().filter(s => s.url === 'https://test.example.com').length;
    results.push(SelfTest.check('addSource dedup', count1 === 1, `count=${count1}`));

    // T4: toggleSource
    src.toggleSource('https://test.example.com');
    const toggled = src.getSource('https://test.example.com');
    results.push(SelfTest.check('toggleSource', toggled !== null && !toggled.enabled, `enabled=${toggled?.enabled}`));
    src.toggleSource('https://test.example.com'); // toggle back

    // T5: removeSource
    src.removeSource('https://test.example.com');
    results.push(SelfTest.check('removeSource', src.getSource('https://test.example.com') === null, 'should be null'));

    // === BookshelfManager tests ===

    // T6: addBook (multi-source)
    const item1 = shelf.addBook('斗破苍穹', '天蚕土豆', 'https://src1.com', '/book/1', '');
    results.push(SelfTest.check('addBook - new book',
      item1.bookKey === '斗破苍穹|天蚕土豆' && item1.sourceUrls.length === 1,
      `key=${item1.bookKey} sources=${item1.sourceUrls.length}`));

    // T7: addBook - merge same book from different source
    const item2 = shelf.addBook('斗破苍穹', '天蚕土豆', 'https://src2.com', '/book/2', '');
    results.push(SelfTest.check('addBook - merge multi-source',
      item2.sourceUrls.length === 2 && item2.bookUrls['https://src2.com'] === '/book/2',
      `sources=${item2.sourceUrls.length}`));

    // T8: switchSource
    shelf.switchSource(item1.bookKey, 'https://src2.com');
    const switched = shelf.getItem(item1.bookKey);
    results.push(SelfTest.check('switchSource',
      switched?.activeSourceUrl === 'https://src2.com',
      `active=${switched?.activeSourceUrl}`));

    // T9: getBookUrl
    const bookUrl = shelf.getBookUrl(item1.bookKey, 'https://src1.com');
    results.push(SelfTest.check('getBookUrl', bookUrl === '/book/1', `bookUrl=${bookUrl}`));

    // T10: updatePosition
    shelf.updatePosition(item1.bookKey, 5, '第五章', 3);
    const positioned = shelf.getItem(item1.bookKey);
    results.push(SelfTest.check('updatePosition',
      positioned?.lastChapterIndex === 5 && positioned?.lastChapterName === '第五章' && positioned?.lastChunkIndex === 3,
      `ch=${positioned?.lastChapterIndex} chunk=${positioned?.lastChunkIndex}`));

    // T11: removeSourceFromBooks
    shelf.removeSourceFromBooks('https://src2.com');
    const afterRemove = shelf.getItem(item1.bookKey);
    results.push(SelfTest.check('removeSourceFromBooks',
      afterRemove !== null && afterRemove.sourceUrls.length === 1 && !afterRemove.sourceUrls.includes('https://src2.com'),
      `sources=${afterRemove?.sourceUrls.length}`));

    // T12: removeBook
    shelf.removeBook(item1.bookKey);
    results.push(SelfTest.check('removeBook', shelf.getItem(item1.bookKey) === null, 'should be null'));

    // === ContentCache tests ===

    // T13: put + get chapter content
    cache.putChapterContent('https://test.com/ch1', '章节内容测试');
    const cached = cache.getChapterContent('https://test.com/ch1');
    results.push(SelfTest.check('put+getChapterContent', cached === '章节内容测试', `cached=${cached}`));

    // T14: getChapterContent - miss
    const miss = cache.getChapterContent('https://test.com/nonexistent');
    results.push(SelfTest.check('getChapterContent - miss', miss === null, `miss=${miss}`));

    // T15: put + get chapter list
    const chItem: Record<string, string> = { 'name': 'ch1', 'url': '/u1' };
    const chList: Record<string, string>[] = [chItem];
    cache.putChapterList('testBookKey', JSON.stringify(chList));
    const tocCached = cache.getChapterList('testBookKey');
    results.push(SelfTest.check('put+getChapterList', tocCached !== null && JSON.parse(tocCached)[0].name === 'ch1', `cached=${tocCached}`));

    // T16: LRU eviction (fill > 100 entries, check oldest evicted)
    for (let i = 0; i < 105; i++) {
      cache.putChapterContent('https://test.com/ch_lru_' + i, 'content_' + i);
    }
    const evicted = cache.getChapterContent('https://test.com/ch_lru_0');
    const kept = cache.getChapterContent('https://test.com/ch_lru_104');
    results.push(SelfTest.check('LRU eviction',
      evicted === null && kept === 'content_104',
      `evicted=${evicted} kept=${kept}`));

    // T17: clearAll
    cache.clearAll();
    results.push(SelfTest.check('clearAll', cache.getCacheSize() === 0, `size=${cache.getCacheSize()}`));

    // Clean up test data
    src.removeSource('https://test.example.com');
    shelf.removeBook(item1.bookKey);

    // Log summary
    const passed = results.filter(r => r.passed).length;
    const failed = results.filter(r => !r.passed).length;
    hilog.info(DOMAIN, TAG, 'SelfTest: %d passed, %d failed', passed, failed);
    for (const r of results) {
      hilog.info(DOMAIN, TAG, '%s %s: %s', r.passed ? '✓' : '✗', r.name, r.message);
    }

    return results;
  }

  static check(name: string, condition: boolean, message: string): TestResult {
    return { name: name, passed: condition, message: message };
  }
}
