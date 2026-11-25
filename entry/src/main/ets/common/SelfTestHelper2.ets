import { BookSourceManager, BookSource } from './BookSourceManager';
import { BookshelfManager } from './BookshelfManager';
import { ContentCache } from './ContentCache';
import { TestResult, check } from './SelfTestHelper';

export function runSourceTests(results: TestResult[]): void {
  const src = BookSourceManager.getInstance();
  const ruleSearch: Record<string, string> = { 'bookList': '.list' };
  const ruleContent: Record<string, string> = { 'content': '#content@text' };
  const sourceObj: Record<string, Object> = {
    'bookSourceName': '测试源', 'bookSourceUrl': 'https://test.example.com',
    'enabled': true, 'ruleSearch': ruleSearch, 'ruleContent': ruleContent,
  };
  const parsed = src.parseSourceCode(JSON.stringify(sourceObj));
  results.push(check('parseSourceCode - Legado JSON', parsed !== null && parsed.name === '测试源' && parsed.url === 'https://test.example.com', `name=${parsed?.name} url=${parsed?.url}`));
  const parsed2 = src.parseSourceCode('// @name 测试Tauri\n// @url https://tauri.test\nfunction search(){}');
  results.push(check('parseSourceCode - Tauri JS', parsed2 !== null && parsed2.name === '测试Tauri' && parsed2.url === 'https://tauri.test', `name=${parsed2?.name} url=${parsed2?.url}`));
  if (!parsed) { results.push({ name: 'addSource dedup', passed: false, message: 'parsed null' }); }
  else {
    src.addSource(parsed);
    const count1 = src.getAllSources().filter(s => s.url === 'https://test.example.com').length;
    results.push(check('addSource dedup', count1 === 1, `count=${count1}`));
    src.toggleSource('https://test.example.com');
    const toggled = src.getSource('https://test.example.com');
    results.push(check('toggleSource', toggled !== null && !toggled.enabled, `enabled=${toggled?.enabled}`));
    src.toggleSource('https://test.example.com'); src.removeSource('https://test.example.com');
    results.push(check('removeSource', src.getSource('https://test.example.com') === null, 'should be null'));
  }
  const testSource: BookSource = { url: 'https://code-test.com', name: '代码测试源', code: 'var x=1', available: true, enabled: true, lastCheckTime: 0, respondTime: 0, weight: 0 };
  src.addSource(testSource);
  results.push(check('BookSource getSourceCode', src.getSourceCode('https://code-test.com') === 'var x=1', `code='var x=1'`));
  src.toggleSource('https://code-test.com');
  const disabledInList = src.getSources().some(s => s.url === 'https://code-test.com');
  results.push(check('BookSource getSources excludes disabled', !disabledInList, `found=${disabledInList}`));
  src.toggleSource('https://code-test.com');
  const allSources = src.getAllSources();
  results.push(check('BookSource getEnabledCount', src.getEnabledCount() >= 0 && src.getEnabledCount() <= allSources.length, `enabled=${src.getEnabledCount()} total=${allSources.length}`));
  src.removeSource('https://code-test.com');
  const singleParsed = src.parseSourceCode(JSON.stringify({ bookSourceName: '单源测试', bookSourceUrl: 'https://single-json.com', enabled: true }));
  results.push(check('BookSource parseSourceCode single JSON', singleParsed !== null && singleParsed.name === '单源测试', `name='${singleParsed?.name}'`));
  results.push(check('BookSource short code rejected', src.parseSourceCode('short') === null, `parsed=null`));
  results.push(check('BookSource parseSourceCode invalid', src.parseSourceCode('not a valid source format') === null, `parsed=null`));
  const codeSrc: BookSource = { url: 'https://preserve.com', name: '保留代码', code: 'function search(){return []}', available: false, enabled: true, lastCheckTime: 0, respondTime: 0, weight: 0 };
  src.addSource(codeSrc);
  const preservedCode = src.getSourceCode('https://preserve.com');
  const preservedSrc = src.getSource('https://preserve.com');
  results.push(check('BookSource addSource preserves code', preservedCode === 'function search(){return []}' && preservedSrc?.name === '保留代码', `code='${preservedCode?.substring(0, 20)}' name='${preservedSrc?.name}'`));
  src.removeSource('https://preserve.com');
}

export function runBookshelfTests(results: TestResult[]): void {
  const shelf = BookshelfManager.getInstance();
  const item1 = shelf.addBook('斗破苍穹', '天蚕土豆', 'https://src1.com', '/book/1', '');
  results.push(check('addBook - new book', item1.bookKey === '斗破苍穹\u0001天蚕土豆' && item1.sourceUrls.length === 1, `key=${item1.bookKey} sources=${item1.sourceUrls.length}`));
  const item2 = shelf.addBook('斗破苍穹', '天蚕土豆', 'https://src2.com', '/book/2', '');
  results.push(check('addBook - merge multi-source', item2.sourceUrls.length === 2 && item2.bookUrls['https://src2.com'] === '/book/2', `sources=${item2.sourceUrls.length}`));
  shelf.switchSource(item1.bookKey, 'https://src2.com');
  const switched = shelf.getItem(item1.bookKey);
  results.push(check('switchSource', switched?.activeSourceUrl === 'https://src2.com', `active=${switched?.activeSourceUrl}`));
  results.push(check('getBookUrl', shelf.getBookUrl(item1.bookKey, 'https://src1.com') === '/book/1', `bookUrl=/book/1`));
  shelf.updatePosition(item1.bookKey, 5, '第五章', 3);
  const positioned = shelf.getItem(item1.bookKey);
  results.push(check('updatePosition', positioned?.lastChapterIndex === 5 && positioned?.lastChapterName === '第五章' && positioned?.lastChunkIndex === 3, `ch=${positioned?.lastChapterIndex} chunk=${positioned?.lastChunkIndex}`));
  shelf.removeSourceFromBooks('https://src2.com');
  const afterRemove = shelf.getItem(item1.bookKey);
  results.push(check('removeSourceFromBooks', afterRemove !== null && afterRemove.sourceUrls.length === 1 && !afterRemove.sourceUrls.includes('https://src2.com'), `sources=${afterRemove?.sourceUrls.length}`));
  shelf.removeBook(item1.bookKey);
  results.push(check('removeBook', shelf.getItem(item1.bookKey) === null, 'should be null'));
  const pageItem = shelf.addBook('页码测试书', '作者X', 'https://srcp.com', '/p1', '');
  shelf.updatePage(pageItem.bookKey, 3);
  results.push(check('Bookshelf updatePage+getPage', shelf.getPage(pageItem.bookKey) === 3, `page=3`));
  results.push(check('Bookshelf makeBookKey', BookshelfManager.makeBookKey('  书名X ', ' 作者Y ') === '书名x\u0001作者y', `key='书名x\\u0001作者y'`));
  results.push(check('Bookshelf getActiveSourceUrl', shelf.getActiveSourceUrl(pageItem.bookKey) === 'https://srcp.com', `active='https://srcp.com'`));
  results.push(check('Bookshelf getBookshelf contains item', shelf.getBookshelf().some(b => b.bookKey === pageItem.bookKey), `listSize>0`));
  const singleSrcItem = shelf.addBook('单源书', '作者Z', 'https://single.com', '/s1', '');
  shelf.removeSourceFromBooks('https://single.com');
  results.push(check('Bookshelf removeSourceFromBooks removes orphan', shelf.getItem(singleSrcItem.bookKey) === null, `exists=false`));
  const localItem = shelf.addBook('本地书', '本地导入', 'local', 'local_key123', '');
  results.push(check('Bookshelf addBook local source', localItem.sourceUrls.includes('local') && localItem.bookUrls['local'] === 'local_key123', `sources=local`));
  shelf.removeBook(localItem.bookKey); shelf.removeBook(pageItem.bookKey);
  const posItem = shelf.addBook('位置测试', '作者P', 'https://pos.com', '/p', '');
  shelf.updatePositionAndPage(posItem.bookKey, 7, '第七章', 4, 2);
  const posCheck = shelf.getItem(posItem.bookKey);
  results.push(check('Bookshelf full position save', posCheck?.lastChapterIndex === 7 && posCheck?.lastChapterName === '第七章' && posCheck?.lastChunkIndex === 4 && posCheck?.lastPageIndex === 2, `ch=${posCheck?.lastChapterIndex} chunk=${posCheck?.lastChunkIndex} page=${posCheck?.lastPageIndex}`));
  shelf.removeBook(posItem.bookKey);
  const switchItem = shelf.addBook('切换测试', '作者S', 'https://s1.com', '/b1', '');
  shelf.addBook('切换测试', '作者S', 'https://s2.com', '/b2', '');
  shelf.updatePosition(switchItem.bookKey, 5, '第五章', 3);
  shelf.switchSource(switchItem.bookKey, 'https://s2.com');
  const afterSwitch = shelf.getItem(switchItem.bookKey);
  results.push(check('Bookshelf switchSource keeps chapterName', afterSwitch?.activeSourceUrl === 'https://s2.com' && afterSwitch?.lastChapterIndex === 0 && afterSwitch?.lastChunkIndex === 0 && afterSwitch?.lastChapterName === '第五章', `active=${afterSwitch?.activeSourceUrl} ch=${afterSwitch?.lastChapterIndex} name=${afterSwitch?.lastChapterName}`));
  shelf.removeBook(switchItem.bookKey);
}

export function runCacheTests(results: TestResult[]): void {
  const cache = ContentCache.getInstance();
  cache.putChapterContent('https://test.com/ch1', '章节内容测试');
  results.push(check('put+getChapterContent', cache.getChapterContent('https://test.com/ch1') === '章节内容测试', `cached=章节内容测试`));
  results.push(check('getChapterContent - miss', cache.getChapterContent('https://test.com/nonexistent') === null, `miss=null`));
  const chItem: Record<string, string> = { 'name': 'ch1', 'url': '/u1' };
  cache.putChapterList('testBookKey', JSON.stringify([chItem]));
  const tocCached = cache.getChapterList('testBookKey');
  const tocRaw = JSON.parse(tocCached) as Record<string, string>[];
  results.push(check('put+getChapterList', tocCached !== null && tocRaw[0].name === 'ch1', `cached=${tocCached !== null}`));
  cache.putChapterContent('https://test.com/ch_lru_test', 'lru_content');
  results.push(check('Cache LRU hit/miss', cache.getChapterContent('https://test.com/ch_lru_test') === 'lru_content' && cache.getChapterContent('https://test.com/ch_nonexistent') === null, `hit=lru_content miss=null`));
  cache.clearAll();
  results.push(check('clearAll', cache.getCacheSize() === 0, `size=0`));
  cache.putChapterContent('https://touch-test.com', 'touched');
  results.push(check('Cache getChapterContent returns data', cache.getChapterContent('https://touch-test.com') === 'touched', `result='touched'`));
  cache.clearAll();
  cache.putChapterList('toc-key-test', JSON.stringify([{ name: 'ch1', url: '/u1' }]));
  for (let i = 0; i < 105; i++) { cache.putChapterContent('https://toc-fill-' + i + '.com', 'fill'); }
  results.push(check('Cache TOC survives LRU', cache.getChapterList('toc-key-test') !== null, `survived=true`));
  cache.clearAll();
  cache.putChapterContent('https://size-ch.com', 'content');
  cache.putChapterList('size-toc', '[]');
  results.push(check('Cache getCacheSize = chapters + tocs', cache.getCacheSize() >= 2, `size=${cache.getCacheSize()}`));
  cache.clearAll();
}
