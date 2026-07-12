/**
 * SelfTest — ArkTS module self-test, runs on device.
 * Tests BookSourceManager, BookshelfManager, ContentCache core logic.
 * Triggered from SourcePage "测试" button.
 */

import { BookSourceManager, BookSource } from '../common/BookSourceManager';
import { BookshelfManager, BookshelfItem } from '../common/BookshelfManager';
import { ContentCache } from '../common/ContentCache';
import { Storage } from '../common/Storage';
import { TTSManager } from '../common/TTSManager';
import { LocalBookManager } from '../common/LocalBookManager';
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

    // === TTSManager tests ===
    const tts = TTSManager.getInstance();

    // T18: splitText — short text produces 1 chunk with [p300]
    const shortText = '第一段\n第二段\n第三段';
    const chunks = tts.splitText(shortText);
    results.push(SelfTest.check('TTS splitText short',
      chunks.length === 1 && chunks[0].includes('[p300]'),
      `chunks=${chunks.length} has_p300=${chunks[0]?.includes('[p300]')}`));

    // T19: splitText — empty text returns empty array
    const emptyChunks = tts.splitText('');
    results.push(SelfTest.check('TTS splitText empty',
      emptyChunks.length === 0,
      `chunks=${emptyChunks.length}`));

    // T20: splitText — long text (>8000 chars) produces multiple chunks
    let longText = '';
    for (let i = 0; i < 1000; i++) { longText += '这是测试段落，每段大约二十个字符。\n'; }
    const longChunks = tts.splitText(longText);
    results.push(SelfTest.check('TTS splitText long',
      longChunks.length > 1,
      `chunks=${longChunks.length}`));

    // T21: hasContent — false before speak, true after speak (mock)
    results.push(SelfTest.check('TTS hasContent false initially',
      !tts.hasContent(),
      `hasContent=${tts.hasContent()}`));

    // T22: clear — resets chunks
    tts.clear();
    results.push(SelfTest.check('TTS clear resets',
      !tts.hasContent() && !tts.isPlaying,
      `hasContent=${tts.hasContent()} isPlaying=${tts.isPlaying}`));

    // T23: getSpeed — returns default 1.0 or saved value
    const speed = tts.getSpeed();
    results.push(SelfTest.check('TTS getSpeed',
      speed >= 0.5 && speed <= 3.0,
      `speed=${speed}`));

    // T24: setSpeed — clamps to [0.5, 2.0]
    const savedSpeed = tts.getSpeed();
    tts.setSpeed(0.3);
    results.push(SelfTest.check('TTS setSpeed clamp low',
      tts.getSpeed() === 0.5,
      `speed=${tts.getSpeed()}`));
    tts.setSpeed(5.0);
    results.push(SelfTest.check('TTS setSpeed clamp high',
      tts.getSpeed() === 2.0,
      `speed=${tts.getSpeed()}`));
    tts.setSpeed(savedSpeed); // restore

    // T25: getCurrentChunk — 0 after clear
    results.push(SelfTest.check('TTS getCurrentChunk after clear',
      tts.getCurrentChunk() === 0,
      `chunk=${tts.getCurrentChunk()}`));

    // T26: isEngineReady — false before init (or true if already init)
    results.push(SelfTest.check('TTS isEngineReady returns boolean',
      typeof tts.isEngineReady() === 'boolean',
      `ready=${tts.isEngineReady()}`));

    // === LocalBookManager tests ===
    const local = LocalBookManager.getInstance();

    // T27: parseChapters — with chapter headings
    const txtWithHeadings = '第一章 开始\n这是内容。\n第二章 继续\n更多内容。';
    const importResult1 = await local.importBook('测试书1', txtWithHeadings);
    results.push(SelfTest.check('Local parseChapters with headings',
      importResult1.chapters.length === 2 &&
      importResult1.chapters[0].name === '第一章 开始',
      `chapters=${importResult1.chapters.length} first='${importResult1.chapters[0]?.name}'`));

    // T28: parseChapters — no headings (split by length)
    const txtNoHeadings = '这是一段很长的文本内容。'.repeat(250);
    const importResult2 = await local.importBook('测试书2', txtNoHeadings);
    results.push(SelfTest.check('Local parseChapters no headings',
      importResult2.chapters.length > 1,
      `chapters=${importResult2.chapters.length}`));

    // T29: parseChapters — empty text
    const importResult3 = await local.importBook('测试书3', '');
    results.push(SelfTest.check('Local parseChapters empty',
      importResult3.chapters.length === 0,
      `chapters=${importResult3.chapters.length}`));

    // T30: getChapterList + getChapterContent
    const chList = local.getChapterList(importResult1.bookKey);
    const chContent = local.getChapterContent(importResult1.bookKey, 0);
    results.push(SelfTest.check('Local getChapterList + Content',
      chList.length === 2 && chContent.includes('这是内容'),
      `list=${chList.length} content_len=${chContent.length}`));

    // T31: getChapterContent — out of bounds
    const oobContent = local.getChapterContent(importResult1.bookKey, 999);
    results.push(SelfTest.check('Local getChapterContent OOB',
      oobContent === '',
      `content='${oobContent}'`));

    // T32: hasBook
    results.push(SelfTest.check('Local hasBook true',
      local.hasBook(importResult1.bookKey),
      `has=${local.hasBook(importResult1.bookKey)}`));

    // T33: removeBook
    local.removeBook(importResult1.bookKey);
    local.removeBook(importResult2.bookKey);
    local.removeBook(importResult3.bookKey);
    results.push(SelfTest.check('Local removeBook',
      !local.hasBook(importResult1.bookKey),
      `has=${local.hasBook(importResult1.bookKey)}`));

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
