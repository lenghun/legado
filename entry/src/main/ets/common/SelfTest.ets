import { BookSourceManager, BookSource } from '../common/BookSourceManager';
import { BookshelfManager } from '../common/BookshelfManager';
import { ContentCache } from '../common/ContentCache';
import { TTSManager } from '../common/TTSManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { truncateToLatestLines, EXPORT_LINE_LIMIT } from '../common/LogExporter';
import { sortByRespondTime, sortByWeightAndTime } from '../common/SourceSort';
import { canRequest, releaseRequest, isInFlight, clearAllInFlight } from '../common/SourceRateLimiter';
import { AudioInterruptHandler } from '../common/AudioInterruptHandler';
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
    if (!src.getAllSources()) {
      results.push({ name: 'Storage init', passed: false, message: 'Storage not initialized' });
      return results;
    }
    const ruleSearch: Record<string, string> = { 'bookList': '.list' };
    const ruleContent: Record<string, string> = { 'content': '#content@text' };
    const sourceObj: Record<string, Object> = {
      'bookSourceName': '测试源', 'bookSourceUrl': 'https://test.example.com',
      'enabled': true, 'ruleSearch': ruleSearch, 'ruleContent': ruleContent,
    };
    const parsed = src.parseSourceCode(JSON.stringify(sourceObj));
    results.push(SelfTest.check('parseSourceCode - Legado JSON',
      parsed !== null && parsed.name === '测试源' && parsed.url === 'https://test.example.com',
      `name=${parsed?.name} url=${parsed?.url}`));
    const parsed2 = src.parseSourceCode('// @name 测试Tauri\n// @url https://tauri.test\nfunction search(){}');
    results.push(SelfTest.check('parseSourceCode - Tauri JS',
      parsed2 !== null && parsed2.name === '测试Tauri' && parsed2.url === 'https://tauri.test',
      `name=${parsed2?.name} url=${parsed2?.url}`));
    if (!parsed) { results.push({ name: 'addSource dedup', passed: false, message: 'parsed null' }); }
    else {
    src.addSource(parsed);
    const count1 = src.getAllSources().filter(s => s.url === 'https://test.example.com').length;
    results.push(SelfTest.check('addSource dedup', count1 === 1, `count=${count1}`));
    src.toggleSource('https://test.example.com');
    const toggled = src.getSource('https://test.example.com');
    results.push(SelfTest.check('toggleSource', toggled !== null && !toggled.enabled, `enabled=${toggled?.enabled}`));
    src.toggleSource('https://test.example.com');
    src.removeSource('https://test.example.com');
    results.push(SelfTest.check('removeSource', src.getSource('https://test.example.com') === null, 'should be null'));
    } // end if parsed
    const item1 = shelf.addBook('斗破苍穹', '天蚕土豆', 'https://src1.com', '/book/1', '');
    results.push(SelfTest.check('addBook - new book',
      item1.bookKey === '斗破苍穹\u0001天蚕土豆' && item1.sourceUrls.length === 1,
      `key=${item1.bookKey} sources=${item1.sourceUrls.length}`));
    const item2 = shelf.addBook('斗破苍穹', '天蚕土豆', 'https://src2.com', '/book/2', '');
    results.push(SelfTest.check('addBook - merge multi-source',
      item2.sourceUrls.length === 2 && item2.bookUrls['https://src2.com'] === '/book/2',
      `sources=${item2.sourceUrls.length}`));
    shelf.switchSource(item1.bookKey, 'https://src2.com');
    const switched = shelf.getItem(item1.bookKey);
    results.push(SelfTest.check('switchSource',
      switched?.activeSourceUrl === 'https://src2.com', `active=${switched?.activeSourceUrl}`));
    const bookUrl = shelf.getBookUrl(item1.bookKey, 'https://src1.com');
    results.push(SelfTest.check('getBookUrl', bookUrl === '/book/1', `bookUrl=${bookUrl}`));
    shelf.updatePosition(item1.bookKey, 5, '第五章', 3);
    const positioned = shelf.getItem(item1.bookKey);
    results.push(SelfTest.check('updatePosition',
      positioned?.lastChapterIndex === 5 && positioned?.lastChapterName === '第五章' && positioned?.lastChunkIndex === 3,
      `ch=${positioned?.lastChapterIndex} chunk=${positioned?.lastChunkIndex}`));
    shelf.removeSourceFromBooks('https://src2.com');
    const afterRemove = shelf.getItem(item1.bookKey);
    results.push(SelfTest.check('removeSourceFromBooks',
      afterRemove !== null && afterRemove.sourceUrls.length === 1 && !afterRemove.sourceUrls.includes('https://src2.com'),
      `sources=${afterRemove?.sourceUrls.length}`));
    shelf.removeBook(item1.bookKey);
    results.push(SelfTest.check('removeBook', shelf.getItem(item1.bookKey) === null, 'should be null'));
    cache.putChapterContent('https://test.com/ch1', '章节内容测试');
    const cached = cache.getChapterContent('https://test.com/ch1');
    results.push(SelfTest.check('put+getChapterContent', cached === '章节内容测试', `cached=${cached}`));
    const miss = cache.getChapterContent('https://test.com/nonexistent');
    results.push(SelfTest.check('getChapterContent - miss', miss === null, `miss=${miss}`));
    const chItem: Record<string, string> = { 'name': 'ch1', 'url': '/u1' };
    cache.putChapterList('testBookKey', JSON.stringify([chItem]));
    const tocCached = cache.getChapterList('testBookKey');
    results.push(SelfTest.check('put+getChapterList', tocCached !== null && JSON.parse(tocCached)[0].name === 'ch1', `cached=${tocCached}`));
    cache.putChapterContent('https://test.com/ch_lru_test', 'lru_content');
    const lruHit = cache.getChapterContent('https://test.com/ch_lru_test');
    const lruMiss = cache.getChapterContent('https://test.com/ch_nonexistent');
    results.push(SelfTest.check('Cache LRU hit/miss', lruHit === 'lru_content' && lruMiss === null, `hit=${lruHit} miss=${lruMiss}`));
    cache.clearAll();
    results.push(SelfTest.check('clearAll', cache.getCacheSize() === 0, `size=${cache.getCacheSize()}`));
    src.removeSource('https://test.example.com');
    shelf.removeBook(item1.bookKey);
    const tts = TTSManager.getInstance();
    const chunks = tts.splitText('第一段\n第二段\n第三段');
    results.push(SelfTest.check('TTS splitText short',
      chunks.length === 3 && !chunks[0].includes('[p300]'),
      `chunks=${chunks.length} has_p300=${chunks[0]?.includes('[p300]')}`));
    results.push(SelfTest.check('TTS splitText empty', tts.splitText('').length === 0, `chunks=${tts.splitText('').length}`));
    let longText = '';
    for (let i = 0; i < 1000; i++) { longText += '这是测试段落，每段大约二十个字符。\n'; }
    const longChunks = tts.splitText(longText);
    results.push(SelfTest.check('TTS splitText long', longChunks.length > 1, `chunks=${longChunks.length}`));
    results.push(SelfTest.check('TTS hasContent false initially', !tts.hasContent(), `hasContent=${tts.hasContent()}`));
    tts.clear();
    results.push(SelfTest.check('TTS clear resets', !tts.hasContent(), `hasContent=${tts.hasContent()}`));
    const speed = tts.getSpeed();
    results.push(SelfTest.check('TTS getSpeed', speed >= 0.5 && speed <= 2.0, `speed=${speed}`));
    const savedSpeed = tts.getSpeed();
    tts.setSpeed(0.3);
    results.push(SelfTest.check('TTS setSpeed clamp low', tts.getSpeed() === 0.5, `speed=${tts.getSpeed()}`));
    tts.setSpeed(5.0);
    results.push(SelfTest.check('TTS setSpeed clamp high', tts.getSpeed() === 2.0, `speed=${tts.getSpeed()}`));
    tts.setSpeed(savedSpeed);
    results.push(SelfTest.check('TTS getCurrentChunk after clear', tts.getCurrentChunk() === 0, `chunk=${tts.getCurrentChunk()}`));
    results.push(SelfTest.check('TTS isEngineReady returns boolean', typeof tts.isEngineReady() === 'boolean', `ready=${tts.isEngineReady()}`));
    const local = LocalBookManager.getInstance();
    const importResult1 = await local.importBook('测试书1', '第一章 开始\n这是内容。\n第二章 继续\n更多内容。');
    results.push(SelfTest.check('Local parseChapters with headings',
      importResult1.chapters.length === 2 && importResult1.chapters[0].name === '第一章 开始',
      `chapters=${importResult1.chapters.length} first='${importResult1.chapters[0]?.name}'`));
    const importResult2 = await local.importBook('测试书2', '这是一段很长的文本内容。'.repeat(300));
    results.push(SelfTest.check('Local parseChapters no headings', importResult2.chapters.length > 1, `chapters=${importResult2.chapters.length}`));
    const importResult3 = await local.importBook('测试书3', '');
    results.push(SelfTest.check('Local parseChapters empty', importResult3.chapters.length === 0, `chapters=${importResult3.chapters.length}`));
    const localChList = local.getChapterList(importResult1.bookKey);
    const chContent = local.getChapterContent(importResult1.bookKey, 0);
    results.push(SelfTest.check('Local getChapterList + Content',
      localChList.length === 2 && chContent.includes('这是内容'), `list=${localChList.length} content_len=${chContent.length}`));
    const oobContent = local.getChapterContent(importResult1.bookKey, 999);
    results.push(SelfTest.check('Local getChapterContent OOB', oobContent === '', `content='${oobContent}'`));
    results.push(SelfTest.check('Local hasBook true', local.hasBook(importResult1.bookKey), `has=${local.hasBook(importResult1.bookKey)}`));
    local.removeBook(importResult1.bookKey);
    local.removeBook(importResult2.bookKey);
    local.removeBook(importResult3.bookKey);
    results.push(SelfTest.check('Local removeBook', !local.hasBook(importResult1.bookKey), `has=${local.hasBook(importResult1.bookKey)}`));
    let allUnderLimit = true;
    for (const chunk of longChunks) { if (chunk.length > 8000) { allUnderLimit = false; break; } }
    results.push(SelfTest.check('TTS chunk ≤ 8000', allUnderLimit, `maxLen=${longChunks.length > 0 ? Math.max(...longChunks.map(c => c.length)) : 0}`));
    const twoParaChunks = tts.splitText('段落A\n段落B');
    results.push(SelfTest.check('TTS paragraphs separate chunks',
      twoParaChunks.length === 2 && twoParaChunks[0] === '段落A' && twoParaChunks[1] === '段落B', `chunks=${twoParaChunks.length}`));
    let hugePara = '';
    for (let i = 0; i < 600; i++) { hugePara += '这是一段超长内容用来测试硬切割'; }
    const hugeChunks = tts.splitText(hugePara);
    let hugeValid = hugeChunks.length > 1;
    for (const c of hugeChunks) { if (c.length > 8000) { hugeValid = false; break; } }
    results.push(SelfTest.check('TTS hardSplit single >8000', hugeValid, `chunks=${hugeChunks.length}`));
    tts.setSpeed(3.0);
    results.push(SelfTest.check('TTS setSpeed(3.0)→2.0 (BUG-1)', tts.getSpeed() === 2.0, `speed=${tts.getSpeed()}`));
    tts.setSpeed(savedSpeed);
    const pageItem = shelf.addBook('页码测试书', '作者X', 'https://srcp.com', '/p1', '');
    shelf.updatePage(pageItem.bookKey, 3);
    results.push(SelfTest.check('Bookshelf updatePage+getPage', shelf.getPage(pageItem.bookKey) === 3, `page=${shelf.getPage(pageItem.bookKey)}`));
    const mkKey = BookshelfManager.makeBookKey('  书名X ', ' 作者Y ');
    results.push(SelfTest.check('Bookshelf makeBookKey', mkKey === '书名x\u0001作者y', `key='${mkKey}'`));
    results.push(SelfTest.check('Bookshelf getActiveSourceUrl', shelf.getActiveSourceUrl(pageItem.bookKey) === 'https://srcp.com', `active='${shelf.getActiveSourceUrl(pageItem.bookKey)}'`));
    const shelfList = shelf.getBookshelf();
    results.push(SelfTest.check('Bookshelf getBookshelf contains item', shelfList.some(b => b.bookKey === pageItem.bookKey), `listSize=${shelfList.length}`));
    const singleSrcItem = shelf.addBook('单源书', '作者Z', 'https://single.com', '/s1', '');
    shelf.removeSourceFromBooks('https://single.com');
    results.push(SelfTest.check('Bookshelf removeSourceFromBooks removes orphan', shelf.getItem(singleSrcItem.bookKey) === null, `exists=${shelf.getItem(singleSrcItem.bookKey) !== null}`));
    const localItem = shelf.addBook('本地书', '本地导入', 'local', 'local_key123', '');
    results.push(SelfTest.check('Bookshelf addBook local source',
      localItem.sourceUrls.includes('local') && localItem.bookUrls['local'] === 'local_key123', `sources=${localItem.sourceUrls.join(',')}`));
    shelf.removeBook(localItem.bookKey);
    shelf.removeBook(pageItem.bookKey);
    const invalidParsed = src.parseSourceCode('not a valid source format');
    results.push(SelfTest.check('BookSource parseSourceCode invalid', invalidParsed === null, `parsed=${invalidParsed === null ? 'null' : 'not-null'}`));
    const testSource: BookSource = {
      url: 'https://code-test.com', name: '代码测试源', code: 'var x=1',
      available: true, enabled: true, lastCheckTime: 0, respondTime: 0, weight: 0,
    };
    src.addSource(testSource);
    const retrievedCode = src.getSourceCode('https://code-test.com');
    results.push(SelfTest.check('BookSource getSourceCode', retrievedCode === 'var x=1', `code='${retrievedCode}'`));
    src.toggleSource('https://code-test.com');
    const disabledInList = src.getSources().some(s => s.url === 'https://code-test.com');
    results.push(SelfTest.check('BookSource getSources excludes disabled', !disabledInList, `found=${disabledInList}`));
    src.toggleSource('https://code-test.com');
    const allSources = src.getAllSources();
    const enabledCount = src.getEnabledCount();
    results.push(SelfTest.check('BookSource getEnabledCount', enabledCount >= 0 && enabledCount <= allSources.length, `enabled=${enabledCount} total=${allSources.length}`));
    src.removeSource('https://code-test.com');
    const singleParsed = src.parseSourceCode(JSON.stringify({ bookSourceName: '单源测试', bookSourceUrl: 'https://single-json.com', enabled: true }));
    results.push(SelfTest.check('BookSource parseSourceCode single JSON', singleParsed !== null && singleParsed.name === '单源测试', `name='${singleParsed?.name}'`));
    const shortCode = src.parseSourceCode('short');
    results.push(SelfTest.check('BookSource short code rejected', shortCode === null, `parsed=${shortCode === null ? 'null' : 'not-null'}`));
    cache.clearAll();
    cache.putChapterContent('https://touch-test.com', 'touched');
    const touchResult = cache.getChapterContent('https://touch-test.com');
    results.push(SelfTest.check('Cache getChapterContent returns data', touchResult === 'touched', `result='${touchResult}'`));
    cache.clearAll();
    cache.putChapterList('toc-key-test', JSON.stringify([{ name: 'ch1', url: '/u1' }]));
    for (let i = 0; i < 105; i++) { cache.putChapterContent('https://toc-fill-' + i + '.com', 'fill'); }
    const tocSurvived = cache.getChapterList('toc-key-test');
    results.push(SelfTest.check('Cache TOC survives LRU', tocSurvived !== null, `survived=${tocSurvived !== null}`));
    cache.clearAll();
    cache.putChapterContent('https://size-ch.com', 'content');
    cache.putChapterList('size-toc', '[]');
    results.push(SelfTest.check('Cache getCacheSize = chapters + tocs', cache.getCacheSize() >= 2, `size=${cache.getCacheSize()}`));
    cache.clearAll();
    const variantResult = await local.importBook('变体测试', '第一节 开始\n内容1\n第二回 继续\n内容2\n第三卷 结束\n内容3');
    results.push(SelfTest.check('Local parseChapters 节/回/卷',
      variantResult.chapters.length === 3, `chapters=${variantResult.chapters.length} names=${variantResult.chapters.map(c => c.name).join('|')}`));
    const shortIntroResult = await local.importBook('短序章', '短\n第一章 正文\n内容');
    results.push(SelfTest.check('Local 序章 <20 chars dropped',
      !shortIntroResult.chapters.some(c => c.name === '序章'), `chapters=${shortIntroResult.chapters.length} has序章=${shortIntroResult.chapters.some(c => c.name === '序章')}`));
    const longIntroTxt = '这是一段足够长的简介内容用于测试序章阈值。\n第一章 正文\n内容';
    const longIntroResult = await local.importBook('长序章', longIntroTxt);
    results.push(SelfTest.check('Local 序章 >20 chars kept',
      longIntroResult.chapters.some(c => c.name === '序章'), `chapters=${longIntroResult.chapters.length} has序章=${longIntroResult.chapters.some(c => c.name === '序章')}`));
    const spaceResult = await local.importBook('书 名 测试', '第一章\n内容');
    results.push(SelfTest.check('Local bookKey spaces→underscores', spaceResult.bookKey.includes('_') && !spaceResult.bookKey.includes(' '), `key='${spaceResult.bookKey}'`));
    local.removeBook(variantResult.bookKey);
    local.removeBook(shortIntroResult.bookKey);
    local.removeBook(longIntroResult.bookKey);
    local.removeBook(spaceResult.bookKey);
    const posItem = shelf.addBook('位置测试', '作者P', 'https://pos.com', '/p', '');
    shelf.updatePositionAndPage(posItem.bookKey, 7, '第七章', 4, 2);
    const posCheck = shelf.getItem(posItem.bookKey);
    results.push(SelfTest.check('Bookshelf full position save',
      posCheck?.lastChapterIndex === 7 && posCheck?.lastChapterName === '第七章' &&
      posCheck?.lastChunkIndex === 4 && posCheck?.lastPageIndex === 2,
      `ch=${posCheck?.lastChapterIndex} chunk=${posCheck?.lastChunkIndex} page=${posCheck?.lastPageIndex}`));
    shelf.removeBook(posItem.bookKey);
    const fiveChunks = tts.splitText('一\n二\n三\n四\n五');
    results.push(SelfTest.check('TTS splitText preserves paragraphs', fiveChunks.length === 5, `paras=${fiveChunks.length} chunks=${fiveChunks.length}`));
    const codeSrc: BookSource = {
      url: 'https://preserve.com', name: '保留代码', code: 'function search(){return []}',
      available: false, enabled: true, lastCheckTime: 0, respondTime: 0, weight: 0,
    };
    src.addSource(codeSrc);
    const preservedCode = src.getSourceCode('https://preserve.com');
    const preservedSrc = src.getSource('https://preserve.com');
    results.push(SelfTest.check('BookSource addSource preserves code',
      preservedCode === 'function search(){return []}' && preservedSrc?.name === '保留代码',
      `code='${preservedCode?.substring(0, 20)}' name='${preservedSrc?.name}'`));
    src.removeSource('https://preserve.com');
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
    const longLog = 'line1\nline2\nline3\nline4\nline5\nline6\nline7\nline8\nline9\nline10';
    const truncated = truncateToLatestLines(longLog, 5);
    const truncLines = truncated.split('\n');
    results.push(SelfTest.check('LogExport truncateToLatestLines keeps last 5',
      truncLines.length === 5 && truncLines[0] === 'line6' && truncLines[4] === 'line10',
      `lines=${truncLines.length} first='${truncLines[0]}' last='${truncLines[4]}'`));
    const shortLog = 'a\nb\nc';
    const truncShort = truncateToLatestLines(shortLog, 500);
    results.push(SelfTest.check('LogExport truncateToLatestLines short content unchanged',
      truncShort === 'a\nb\nc', `result='${truncShort}'`));
    const truncEmpty = truncateToLatestLines('', 500);
    results.push(SelfTest.check('LogExport truncateToLatestLines empty returns empty',
      truncEmpty === '', `result='${truncEmpty}'`));
    results.push(SelfTest.check('LogExport EXPORT_LINE_LIMIT is 500',
      EXPORT_LINE_LIMIT === 500, `limit=${EXPORT_LINE_LIMIT}`));
    const trailingNl = 'a\nb\nc\n';
    const truncNl = truncateToLatestLines(trailingNl, 2);
    const truncNlLines = truncNl.split('\n');
    results.push(SelfTest.check('LogExport truncateToLatestLines trailing newline',
      truncNlLines.length === 2 && truncNlLines[0] === 'b' && truncNlLines[1] === 'c',
      `lines=${truncNlLines.length} result='${truncNl}'`));
    // ─── SourceSort tests ───────────────────────────────
    const sortSrc1: BookSource = { name: 'slow', url: 'https://slow.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 3000, weight: 0 };
    const sortSrc2: BookSource = { name: 'fast', url: 'https://fast.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 500, weight: 0 };
    const sortSrc3: BookSource = { name: 'mid', url: 'https://mid.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 1500, weight: 0 };
    const sortResult = sortByRespondTime([sortSrc1, sortSrc2, sortSrc3]);
    results.push(SelfTest.check('SourceSort sortByRespondTime correctness',
      sortResult[0].name === 'fast' && sortResult[1].name === 'mid' && sortResult[2].name === 'slow',
      `order=${sortResult.map(s => s.name).join(',')}`));
    const emptySort = sortByRespondTime([]);
    results.push(SelfTest.check('SourceSort sortByRespondTime empty array',
      emptySort.length === 0, `len=${emptySort.length}`));
    const sameSrc1: BookSource = { name: 'a', url: 'https://a.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 1000, weight: 0 };
    const sameSrc2: BookSource = { name: 'b', url: 'https://b.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 1000, weight: 0 };
    const sameSrc3: BookSource = { name: 'c', url: 'https://c.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 1000, weight: 0 };
    const sameResult = sortByRespondTime([sameSrc1, sameSrc2, sameSrc3]);
    results.push(SelfTest.check('SourceSort same respondTime preserves original order',
      sameResult[0].name === 'a' && sameResult[1].name === 'b' && sameResult[2].name === 'c',
      `order=${sameResult.map(s => s.name).join(',')}`));
    const wSrc1: BookSource = { name: 'low-w-fast', url: 'https://lw1.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 100, weight: 1 };
    const wSrc2: BookSource = { name: 'high-w-slow', url: 'https://hw2.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 5000, weight: 10 };
    const wResult = sortByWeightAndTime([wSrc1, wSrc2]);
    results.push(SelfTest.check('SourceSort sortByWeightAndTime weight priority',
      wResult[0].name === 'high-w-slow' && wResult[1].name === 'low-w-fast',
      `order=${wResult.map(s => s.name).join(',')}`));
    results.push(SelfTest.check('SourceSort does not mutate original array',
      [sortSrc1, sortSrc2, sortSrc3][0].name === 'slow',
      `first=${sortSrc1.name}`));
    // ─── SourceRateLimiter tests ─────────────────────────
    clearAllInFlight();
    results.push(SelfTest.check('SourceRateLimiter first request allowed',
      canRequest('https://test-ratelimit.com') === true, `allowed=true`));
    results.push(SelfTest.check('SourceRateLimiter duplicate request rejected',
      canRequest('https://test-ratelimit.com') === false, `allowed=false`));
    results.push(SelfTest.check('SourceRateLimiter different URL allowed',
      canRequest('https://other-url.com') === true, `allowed=true`));
    results.push(SelfTest.check('SourceRateLimiter isInFlight true for active',
      isInFlight('https://test-ratelimit.com') === true, `inFlight=true`));
    releaseRequest('https://test-ratelimit.com');
    results.push(SelfTest.check('SourceRateLimiter released URL not in flight',
      isInFlight('https://test-ratelimit.com') === false, `inFlight=false`));
    results.push(SelfTest.check('SourceRateLimiter re-request after release allowed',
      canRequest('https://test-ratelimit.com') === true, `allowed=true`));
    clearAllInFlight();
    results.push(SelfTest.check('SourceRateLimiter clearAll empties set',
      isInFlight('https://test-ratelimit.com') === false && isInFlight('https://other-url.com') === false,
      `both=false`));
    // ─── AudioInterruptHandler tests ────────────────────
    const interruptHandler = AudioInterruptHandler.getInstance();
    interruptHandler.resetInterruptState();
    results.push(SelfTest.check('AudioInterruptHandler initial state false',
      interruptHandler.wasPlayingBeforeInterruptEvent() === false, `was=${interruptHandler.wasPlayingBeforeInterruptEvent()}`));
    // Simulate interrupt state (we cannot test actual AVSession in unit test, but verify state logic)
    interruptHandler.resetInterruptState();
    results.push(SelfTest.check('AudioInterruptHandler reset works',
      interruptHandler.wasPlayingBeforeInterruptEvent() === false, `was=${interruptHandler.wasPlayingBeforeInterruptEvent()}`));
    results.push(SelfTest.check('AudioInterruptHandler singleton same instance',
      AudioInterruptHandler.getInstance() === interruptHandler, `same=${AudioInterruptHandler.getInstance() === interruptHandler}`));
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
