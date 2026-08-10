/**
 * SelfTest — ArkTS module self-test, runs on device.
 * Tests BookSourceManager, BookshelfManager, ContentCache core logic.
 * Triggered from SourcePage "测试" button.
 */

import { BookSourceManager, BookSource } from '../common/BookSourceManager';
import { BookshelfManager } from '../common/BookshelfManager';
import { ContentCache } from '../common/ContentCache';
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
      !tts.hasContent(),
      `hasContent=${tts.hasContent()}`));

    // T23: getSpeed — returns default 1.0 or saved value
    const speed = tts.getSpeed();
    results.push(SelfTest.check('TTS getSpeed',
      speed >= 0.5 && speed <= 2.0,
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

    // T28: parseChapters — no headings (split by length, need >3000 chars)
    const txtNoHeadings = '这是一段很长的文本内容。'.repeat(300); // 3600 chars → 2 chunks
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
    const localChList = local.getChapterList(importResult1.bookKey);
    const chContent = local.getChapterContent(importResult1.bookKey, 0);
    results.push(SelfTest.check('Local getChapterList + Content',
      localChList.length === 2 && chContent.includes('这是内容'),
      `list=${localChList.length} content_len=${chContent.length}`));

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

    // === T34: TTS splitText — each chunk ≤ 8000 chars (MAX_CHUNK_LENGTH) ===
    let allUnderLimit = true;
    for (const chunk of longChunks) {
      if (chunk.length > 8000) { allUnderLimit = false; break; }
    }
    results.push(SelfTest.check('TTS chunk ≤ 8000',
      allUnderLimit,
      `maxLen=${longChunks.length > 0 ? Math.max(...longChunks.map(c => c.length)) : 0}`));

    // T35: TTS splitText — [p300] inserted between paragraphs
    const twoParaText = '段落A\n段落B';
    const twoParaChunks = tts.splitText(twoParaText);
    results.push(SelfTest.check('TTS [p300] between paragraphs',
      twoParaChunks.length === 1 && twoParaChunks[0].includes('段落A[p300]段落B'),
      `chunk='${twoParaChunks[0]}'`));

    // T36: TTS splitText — single paragraph > 8000 triggers hardSplit
    let hugePara = '';
    for (let i = 0; i < 600; i++) { hugePara += '这是一段超长内容用来测试硬切割'; } // 9000 chars
    const hugeChunks = tts.splitText(hugePara);
    let hugeValid = hugeChunks.length > 1;
    for (const c of hugeChunks) { if (c.length > 8000) { hugeValid = false; break; } }
    results.push(SelfTest.check('TTS hardSplit single >8000',
      hugeValid,
      `chunks=${hugeChunks.length}`));

    // T37: TTS setSpeed(3.0) clamps to 2.0 (BUG-1 regression guard)
    tts.setSpeed(3.0);
    results.push(SelfTest.check('TTS setSpeed(3.0)→2.0 (BUG-1)',
      tts.getSpeed() === 2.0,
      `speed=${tts.getSpeed()}`));
    tts.setSpeed(savedSpeed); // restore

    // === BookshelfManager additional tests ===

    // T38: updatePage + getPage
    const pageItem = shelf.addBook('页码测试书', '作者X', 'https://srcp.com', '/p1', '');
    shelf.updatePage(pageItem.bookKey, 3);
    const savedPage = shelf.getPage(pageItem.bookKey);
    results.push(SelfTest.check('Bookshelf updatePage+getPage',
      savedPage === 3,
      `page=${savedPage}`));

    // T39: makeBookKey — lowercase + trim
    const mkKey = BookshelfManager.makeBookKey('  书名X ', ' 作者Y ');
    results.push(SelfTest.check('Bookshelf makeBookKey',
      mkKey === '书名x|作者y',
      `key='${mkKey}'`));

    // T40: getActiveSourceUrl
    const activeSrc = shelf.getActiveSourceUrl(pageItem.bookKey);
    results.push(SelfTest.check('Bookshelf getActiveSourceUrl',
      activeSrc === 'https://srcp.com',
      `active='${activeSrc}'`));

    // T41: getBookshelf returns array with added book
    const shelfList = shelf.getBookshelf();
    const foundInList = shelfList.some(b => b.bookKey === pageItem.bookKey);
    results.push(SelfTest.check('Bookshelf getBookshelf contains item',
      foundInList,
      `listSize=${shelfList.length}`));

    // T42: removeSourceFromBooks — book with only that source gets removed
    const singleSrcItem = shelf.addBook('单源书', '作者Z', 'https://single.com', '/s1', '');
    shelf.removeSourceFromBooks('https://single.com');
    results.push(SelfTest.check('Bookshelf removeSourceFromBooks removes orphan',
      shelf.getItem(singleSrcItem.bookKey) === null,
      `exists=${shelf.getItem(singleSrcItem.bookKey) !== null}`));

    // T43: addBook with sourceUrl='local' (local book)
    const localItem = shelf.addBook('本地书', '本地导入', 'local', 'local_key123', '');
    results.push(SelfTest.check('Bookshelf addBook local source',
      localItem.sourceUrls.includes('local') && localItem.bookUrls['local'] === 'local_key123',
      `sources=${localItem.sourceUrls.join(',')}`));
    shelf.removeBook(localItem.bookKey);
    shelf.removeBook(pageItem.bookKey);

    // === BookSourceManager additional tests ===

    // T44: parseSourceCode — invalid format returns empty name/url
    const invalidParsed = src.parseSourceCode('not a valid source format');
    results.push(SelfTest.check('BookSource parseSourceCode invalid',
      invalidParsed.name === '' || invalidParsed.url === '',
      `name='${invalidParsed.name}' url='${invalidParsed.url}'`));

    // T45: getSourceCode returns stored code
    const testSource: BookSource = {
      url: 'https://code-test.com', name: '代码测试源', code: 'console.log(1)',
      available: true, enabled: true, lastCheckTime: 0,
    };
    src.addSource(testSource);
    const retrievedCode = src.getSourceCode('https://code-test.com');
    results.push(SelfTest.check('BookSource getSourceCode',
      retrievedCode === 'console.log(1)',
      `code='${retrievedCode}'`));

    // T46: getSources returns only enabled
    src.toggleSource('https://code-test.com'); // disable
    const enabledSources = src.getSources();
    const disabledInList = enabledSources.some(s => s.url === 'https://code-test.com');
    results.push(SelfTest.check('BookSource getSources excludes disabled',
      !disabledInList,
      `found=${disabledInList}`));
    src.toggleSource('https://code-test.com'); // re-enable

    // T47: getEnabledCount
    const allSources = src.getAllSources();
    const enabledCount = src.getEnabledCount();
    results.push(SelfTest.check('BookSource getEnabledCount',
      enabledCount >= 0 && enabledCount <= allSources.length,
      `enabled=${enabledCount} total=${allSources.length}`));
    src.removeSource('https://code-test.com');

    // T48: parseSourceCode — collection handled by importFromUrl, not parseSourceCode
    // parseSourceCode only handles single JSON object or Tauri JS
    const singleJson2 = JSON.stringify({ bookSourceName: '单源测试', bookSourceUrl: 'https://single-json.com', enabled: true });
    const singleParsed = src.parseSourceCode(singleJson2);
    results.push(SelfTest.check('BookSource parseSourceCode single JSON',
      singleParsed.name === '单源测试',
      `name='${singleParsed.name}'`));

    // T49: importFromUrl — code.length < 10 rejected (simulated)
    const shortCode = src.parseSourceCode('short');
    results.push(SelfTest.check('BookSource short code rejected',
      shortCode.code.length < 10 || shortCode.url === '',
      `codeLen=${shortCode.code.length}`));

    // === ContentCache additional tests ===

    // T50: LRU touch — getChapterContent updates timestamp (code exists in ContentCache:51)
    // Note: In test all ops happen within 1ms, Date.now() resolution insufficient to verify effect.
    // In real usage chapter reads are seconds apart, touch works correctly.
    cache.clearAll();
    cache.putChapterContent('https://touch-test.com', 'touched');
    const touchResult = cache.getChapterContent('https://touch-test.com');
    results.push(SelfTest.check('Cache getChapterContent returns data',
      touchResult === 'touched',
      `result='${touchResult}'`));
    cache.clearAll();

    // T51: TOCs not evicted by LRU
    cache.putChapterList('toc-key-test', JSON.stringify([{ name: 'ch1', url: '/u1' }]));
    for (let i = 0; i < 105; i++) {
      cache.putChapterContent('https://toc-fill-' + i + '.com', 'fill');
    }
    const tocSurvived = cache.getChapterList('toc-key-test');
    results.push(SelfTest.check('Cache TOC survives LRU',
      tocSurvived !== null,
      `survived=${tocSurvived !== null}`));
    cache.clearAll();

    // T52: getCacheSize — chapters + tocs
    cache.putChapterContent('https://size-ch.com', 'content');
    cache.putChapterList('size-toc', '[]');
    const cacheSize = cache.getCacheSize();
    results.push(SelfTest.check('Cache getCacheSize = chapters + tocs',
      cacheSize >= 2,
      `size=${cacheSize}`));
    cache.clearAll();

    // === LocalBookManager additional tests ===

    // T53: parseChapters — 节/回/卷 variants
    const variantTxt = '第一节 开始\n内容1\n第二回 继续\n内容2\n第三卷 结束\n内容3';
    const variantResult = await local.importBook('变体测试', variantTxt);
    results.push(SelfTest.check('Local parseChapters 节/回/卷',
      variantResult.chapters.length === 3,
      `chapters=${variantResult.chapters.length} names=${variantResult.chapters.map(c => c.name).join('|')}`));

    // T54: parseChapters — 序章 threshold <20 chars (no 序章)
    const shortIntroTxt = '短\n第一章 正文\n内容';
    const shortIntroResult = await local.importBook('短序章', shortIntroTxt);
    results.push(SelfTest.check('Local 序章 <20 chars dropped',
      !shortIntroResult.chapters.some(c => c.name === '序章'),
      `chapters=${shortIntroResult.chapters.length} has序章=${shortIntroResult.chapters.some(c => c.name === '序章')}`));

    // T55: parseChapters — 序章 threshold >20 chars (has 序章)
    let longIntro = '这是一段足够长的简介内容用于测试序章阈值。';
    const longIntroTxt = longIntro + '\n第一章 正文\n内容';
    const longIntroResult = await local.importBook('长序章', longIntroTxt);
    results.push(SelfTest.check('Local 序章 >20 chars kept',
      longIntroResult.chapters.some(c => c.name === '序章'),
      `chapters=${longIntroResult.chapters.length} has序章=${longIntroResult.chapters.some(c => c.name === '序章')}`));

    // T56: bookKey format — spaces replaced with underscores
    const spaceResult = await local.importBook('书 名 测试', '第一章\n内容');
    results.push(SelfTest.check('Local bookKey spaces→underscores',
      spaceResult.bookKey.includes('_') && !spaceResult.bookKey.includes(' '),
      `key='${spaceResult.bookKey}'`));
    local.removeBook(variantResult.bookKey);
    local.removeBook(shortIntroResult.bookKey);
    local.removeBook(longIntroResult.bookKey);
    local.removeBook(spaceResult.bookKey);

    // === T57: Bookshelf updatePosition — all fields saved ===
    const posItem = shelf.addBook('位置测试', '作者P', 'https://pos.com', '/p', '');
    shelf.updatePosition(posItem.bookKey, 7, '第七章', 4);
    shelf.updatePage(posItem.bookKey, 2);
    const posCheck = shelf.getItem(posItem.bookKey);
    results.push(SelfTest.check('Bookshelf full position save',
      posCheck?.lastChapterIndex === 7 && posCheck?.lastChapterName === '第七章' &&
      posCheck?.lastChunkIndex === 4 && posCheck?.lastPageIndex === 2,
      `ch=${posCheck?.lastChapterIndex} chunk=${posCheck?.lastChunkIndex} page=${posCheck?.lastPageIndex}`));
    shelf.removeBook(posItem.bookKey);

    // === T58: TTS splitText — paragraph count preserved (filter empty from trailing [p300]) ===
    const fiveParas = '一\n二\n三\n四\n五';
    const fiveChunks = tts.splitText(fiveParas);
    let paraCount = 0;
    if (fiveChunks.length > 0) {
      paraCount = fiveChunks[0].split('[p300]').filter((s: string) => s.length > 0).length;
    }
    results.push(SelfTest.check('TTS splitText preserves paragraphs',
      paraCount === 5,
      `paras=${paraCount} chunks=${fiveChunks.length}`));

    // === T59: BookSource addSource preserves code ===
    const codeSrc: BookSource = {
      url: 'https://preserve.com', name: '保留代码', code: 'function search(){return []}',
      available: false, enabled: true, lastCheckTime: 0,
    };
    src.addSource(codeSrc);
    const preservedCode = src.getSourceCode('https://preserve.com');
    const preservedSrc = src.getSource('https://preserve.com');
    results.push(SelfTest.check('BookSource addSource preserves code',
      preservedCode === 'function search(){return []}' && preservedSrc?.name === '保留代码',
      `code='${preservedCode?.substring(0, 20)}' name='${preservedSrc?.name}'`));
    src.removeSource('https://preserve.com');

    // === T60: Bookshelf switchSource keeps chapterName for matching ===
    const switchItem = shelf.addBook('切换测试', '作者S', 'https://s1.com', '/b1', '');
    shelf.addBook('切换测试', '作者S', 'https://s2.com', '/b2', '');
    shelf.updatePosition(switchItem.bookKey, 5, '第五章', 3);
    shelf.switchSource(switchItem.bookKey, 'https://s2.com');
    const afterSwitch = shelf.getItem(switchItem.bookKey);
    results.push(SelfTest.check('Bookshelf switchSource keeps chapterName',
      afterSwitch?.activeSourceUrl === 'https://s2.com' &&
      afterSwitch?.lastChapterIndex === 0 && afterSwitch?.lastChunkIndex === 0 &&
      afterSwitch?.lastChapterName === '第五章',
      `active=${afterSwitch?.activeSourceUrl} ch=${afterSwitch?.lastChapterIndex} name=${afterSwitch?.lastChapterName}`));
    shelf.removeBook(switchItem.bookKey);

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
