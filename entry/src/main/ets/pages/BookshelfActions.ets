import { picker, fileIo } from '@kit.CoreFileKit';
import type { IBookSourceEngine } from '../common/IBookSourceEngine';
import { util } from '@kit.ArkTS';
import { router } from '@kit.ArkUI';
import { BookSourceEngine, BookItem, BookSource } from '../common/BookSourceEngine';
import { BookshelfManager, BookshelfItem } from '../common/BookshelfManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { extractBookNameFromUri } from '../common/LocalBookImport';
import { sortResults, SearchResult, makeSearchKey, aggregateResults, logDiag } from '../common/SearchSort';
import { showAlert } from '../common/AlertDialogHelper';
import { SourceInfo } from '../common/BookshelfNavHelper';
import { Storage } from '../common/Storage';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'BookshelfActions';
const SEARCH_CONCURRENCY = 50; // 搜索worker池并发
const SEARCH_TIMEOUT_MS = 10000; // 单源搜索超时（与换源侧对齐10秒）
const PROBE_CONCURRENCY = 50; // 章节数探测并发
const PROBE_TIMEOUT_MS = 10000; // 单本探测超时（与换源侧对齐10秒）
const SEARCH_CACHE_KEY_PREFIX = 'search_cache_'; // 搜索结果按关键词缓存
const SEARCH_CACHE_INDEX_KEY = 'search_cache_index'; // 缓存关键词索引（LRU上限30用）
const SEARCH_CACHE_MAX = 30; // 缓存关键词数量上限

export async function pickLocalFile(refreshBookshelf: () => void): Promise<void> {
  try {
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = ['.txt'];
    const documentPicker = new picker.DocumentViewPicker();
    const uris: string[] = await documentPicker.select(options);
    if (uris.length === 0) return;
    const file = fileIo.openSync(uris[0], fileIo.OpenMode.READ_ONLY);
    let buf: ArrayBuffer;
    try {
      const stat = fileIo.statSync(uris[0]);
      if (stat.size > 50 * 1024 * 1024) {
        showAlert('文件过大', 'TXT文件不能超过50MB', '知道了', () => {});
        return;
      }
      buf = new ArrayBuffer(stat.size);
      fileIo.readSync(file.fd, buf);
    } finally {
      try { fileIo.closeSync(file); } catch (e) { hilog.error(0x9901, TAG, 'closeSync failed: %s', (e as Error).message); }
    }
    const bytes = new Uint8Array(buf);
    let encoding = 'utf-8';
    if (bytes.length >= 3 && bytes[0] === 0xEF && bytes[1] === 0xBB && bytes[2] === 0xBF) {
      encoding = 'utf-8';
    } else {
      const testDecoder = util.TextDecoder.create('utf-8');
      const tb = bytes.length > 4096 ? bytes.subarray(0, 4096) : bytes;
      const ts = testDecoder.decodeWithStream(tb);
      let ic = 0;
      for (let i = 0; i < ts.length && i < 1000; i++) { if (ts.charCodeAt(i) === 0xFFFD) { ic++; } }
      if (ic > 10) { encoding = 'gbk'; }
    }
    const decoder = util.TextDecoder.create(encoding);
    const content = decoder.decodeWithStream(bytes);
    const bookName = extractBookNameFromUri(uris[0]);
    const result = await LocalBookManager.getInstance().importBook(bookName, content);
    const bookKey = result.bookKey;
    const chapters = result.chapters;
    if (chapters.length === 0) {
      showAlert('导入失败', '未解析到章节内容', '知道了', () => {});
      return;
    }
    BookshelfManager.getInstance().addBook(bookName, '本地导入', 'local', bookKey, '');
    refreshBookshelf();
    showAlert('导入成功', `「${bookName}」\n共 ${chapters.length} 章`, '阅读', () => {
      router.pushUrl({ url: 'pages/ReaderPage', params: {
        'bookUrl': bookKey, 'bookName': bookName, 'bookKey': BookshelfManager.makeBookKey(bookName, '本地导入'),
        'sourceCode': 'local', 'chapterIndex': 0, 'chapterName': '', 'chapterUrl': '',
        'totalChapters': chapters.length, 'chapterList': chapters, 'startChunk': 0, 'startPage': 0,
      } as Record<string, Object> });
    }, '稍后');
  } catch (e) {
    hilog.error(0x9901, TAG, 'pickLocalFile failed: %s', (e as Error).message);
    showAlert('导入失败', (e as Error).message, '知道了', () => {});
  }
}

export async function doSearch(
  keyword: string,
  bookshelf: BookshelfItem[],
  sources: BookSource[],
  resultSourceMap: Map<string, SourceInfo>,
  setResults: (r: SearchResult[]) => void,
  setSearching: (s: boolean) => void,
  setProgress: (p: string) => void,
  setOverlay: (o: boolean) => void,
  getRefreshTimer: () => number,
  setRefreshTimer: (id: number) => void,
  engine: BookSourceEngine,
): Promise<void> {
  if (!keyword) return;
  // 关键词缓存秒开：命中即先铺旧结果，再走正常搜索流程随到随刷覆盖
  const cacheKey = SEARCH_CACHE_KEY_PREFIX + keyword;
  const cachedJson = Storage.getInstance().get(cacheKey, '');
  if (cachedJson) {
    try {
      const cached = JSON.parse(cachedJson) as SearchResult[];
      if (cached.length > 0) { setResults(cached); setOverlay(true); }
    } catch (e) {
      hilog.error(0x9901, TAG, 'search cache parse failed: %s', (e as Error).message);
    }
  }
  const localMatch = bookshelf.filter((b: BookshelfItem) =>
    b.bookName.includes(keyword) || b.author.includes(keyword) || keyword.includes(b.bookName)
  );
  const localResults: SearchResult[] = localMatch.map((b: BookshelfItem): SearchResult => {
    return { name: b.bookName, author: b.author, bookUrl: b.bookUrls[b.activeSourceUrl] || '',
      coverUrl: b.coverUrl, lastChapter: b.lastChapterName, sourceCount: b.sourceUrls.length,
      isLocal: b.activeSourceUrl === 'local', chapterCount: -1 };
  });
  setResults(localResults);
  if (sources.length === 0) { setOverlay(localResults.length > 0); return; }
  setSearching(true); setOverlay(true);
  setProgress(`搜索中... 0/${sources.length}`);
  resultSourceMap.clear();
  const bookMap = new Map<string, SearchResult>();

  // 书架书（非本地）登记探测信息，后面与网络结果一起探测章节数
  for (const r of localResults) {
    if (r.isLocal || !r.bookUrl) { continue; }
    const item = bookshelf.find((b: BookshelfItem) => b.bookName === r.name && b.author === r.author);
    if (!item) { continue; }
    const bs = sources.find((s: BookSource) => s.url === item.activeSourceUrl);
    if (bs) { resultSourceMap.set(r.bookUrl, { code: bs.code, name: bs.name }); }
  }

  // 书架书原始副本（永不修改），每次刷新从副本重建，防止节流刷新多次累加sourceCount
  const baseLocal: SearchResult[] = localResults.map((r: SearchResult): SearchResult => {
    return { name: r.name, author: r.author, bookUrl: r.bookUrl, coverUrl: r.coverUrl,
      lastChapter: r.lastChapter, sourceCount: r.sourceCount, isLocal: r.isLocal, chapterCount: r.chapterCount };
  });
  // 网络结果与书架书合并（同键网络条目并入书架书sourceCount），再聚合+统一排序（书架书不再无条件置顶）
  const mergeLocalInto = (network: SearchResult[]): SearchResult[] => {
    const locals = baseLocal.map((r: SearchResult): SearchResult => {
      return { name: r.name, author: r.author, bookUrl: r.bookUrl, coverUrl: r.coverUrl,
        lastChapter: r.lastChapter, sourceCount: r.sourceCount, isLocal: r.isLocal, chapterCount: r.chapterCount };
    });
    const localKeys: string[] = locals.map((r: SearchResult) => makeSearchKey(r.name, r.author));
    // 诊断日志：合并层输入快照（JSON.stringify暴露不可见字符）
    logDiag(TAG, `[mergeLocal] locals=${locals.length} network=${network.length}`);
    for (const r of locals) {
      logDiag(TAG, `[mergeLocal.local] name=${JSON.stringify(r.name)} author=${JSON.stringify(r.author)} src=${r.sourceCount} local=${r.isLocal}`);
    }
    const kept: SearchResult[] = [];
    for (const r of network) {
      const idx = localKeys.indexOf(makeSearchKey(r.name, r.author));
      if (idx >= 0) { locals[idx].sourceCount += r.sourceCount; continue; }
      kept.push(r);
    }
    for (const r of kept) {
      logDiag(TAG, `[mergeLocal.kept] name=${JSON.stringify(r.name)} author=${JSON.stringify(r.author)} src=${r.sourceCount}`);
    }
    return sortResults(aggregateResults([...locals, ...kept]), keyword);
  };

  // 节流刷新：100ms 合并一次 setResults，探测到章节数也走同一刷新路径触发重排
  const scheduleRefresh = (): void => {
    if (getRefreshTimer()) clearTimeout(getRefreshTimer());
    setRefreshTimer(setTimeout(() => {
      setResults(mergeLocalInto(Array.from(bookMap.values())));
      setRefreshTimer(0);
    }, 100) as number);
  };

  // 1. 搜索：50并发worker池（数组+游标+计数器），单源10秒超时，完成即补位
  const total = sources.length;
  let nextIndex = 0;
  let doneCount = 0;
  let timeoutCount = 0; // 搜索阶段超时源计数（进度文案可见化）
  const searchWorker = async (): Promise<void> => {
    while (true) {
      if (nextIndex >= total) return;
      const source = sources[nextIndex];
      nextIndex++;
      let timedOut = false;
      const timed = Promise.race([
        engine.search(source.code, keyword, 1).catch((e: Error): BookItem[] => {
          hilog.error(0x9901, TAG, 'searchOne fail %s: %s', source.code, e.message);
          return [];
        }),
        new Promise<BookItem[]>((resolve) => setTimeout(() => { timedOut = true; resolve([]); }, SEARCH_TIMEOUT_MS)),
      ]);
      try {
        const items: BookItem[] = await timed;
        if (!timedOut) {
          for (const item of items) {
            const info: SourceInfo = { code: source.code, name: source.name };
            resultSourceMap.set(item.bookUrl, info);
            const key = makeSearchKey(item.name, item.author);
            const existing = bookMap.get(key);
            if (existing) { existing.sourceCount++; }
            else { bookMap.set(key, { name: item.name, author: item.author, bookUrl: item.bookUrl,
              coverUrl: item.coverUrl, lastChapter: item.lastChapter, sourceCount: 1, isLocal: false,
              chapterCount: -1 }); }
          }
        }
        if (timedOut) { timeoutCount++; }
        scheduleRefresh();
      } catch (e) {
        hilog.error(0x9901, TAG, 'searchOne failed: %s', (e as Error).message);
      }
      doneCount++;
      setProgress(`搜索中... ${doneCount}/${total}`);
    }
  };
  const workers: Promise<void>[] = [];
  const workerCount = Math.min(Math.max(SEARCH_CONCURRENCY, 1), total);
  for (let i = 0; i < workerCount; i++) { workers.push(searchWorker()); }
  await Promise.all(workers);

  if (getRefreshTimer()) { clearTimeout(getRefreshTimer()); setRefreshTimer(0); }
  const finalResults = mergeLocalInto(Array.from(bookMap.values()));
  setResults(finalResults);
  setProgress(`搜索完成${timeoutCount > 0 ? `，${timeoutCount}源超时` : ''}`);
  setSearching(false);
  setTimeout(() => { if (!keyword) setProgress(''); }, 2000);
  // 只在"搜索完成"点写缓存：最终结果数组序列化持久化+LRU上限维护
  writeSearchCache(keyword, finalResults);

  // 2. 章节数探测：搜索主流程完成后异步启动，不阻塞；50并发+10秒超时，
  //    探测到即更新bookMap并走100ms节流刷新+重排（-1保持沉底直到成功）；失败置probeStatus
  if (bookMap.size === 0 && !baseLocal.some((r: SearchResult) => !r.isLocal && r.bookUrl)) return;
  // 探测目标：网络结果 + 书架书（非本地），书架书已在resultSourceMap登记
  const probeTargets: SearchResult[] = [...Array.from(bookMap.values()),
    ...baseLocal.filter((r: SearchResult) => !r.isLocal && r.bookUrl)];
  let probeNext = 0;
  let probeDone = 0;
  const probeWorker = async (): Promise<void> => {
    while (true) {
      if (probeNext >= probeTargets.length) return;
      const target = probeTargets[probeNext];
      probeNext++;
      const cached = resultSourceMap.get(target.bookUrl);
      if (!cached) { probeDone++; continue; }
      const timed = Promise.race([
        probeOne(engine, cached.code, target).catch((): boolean => false),
        new Promise<boolean>((resolve) => setTimeout(() => resolve(false), PROBE_TIMEOUT_MS)),
      ]);
      try {
        const ok: boolean = await timed;
        if (!ok && target.chapterCount < 0) { target.probeStatus = '探测失败'; }
        if (ok) { target.probeStatus = ''; }
      } catch (e) {
        if (target.chapterCount < 0) { target.probeStatus = '探测失败'; }
      }
      probeDone++;
      if (probeDone === probeTargets.length) {
        // 全部探测结束：不再有增量更新，最后刷一次即可
        if (getRefreshTimer()) { clearTimeout(getRefreshTimer()); setRefreshTimer(0); }
        setResults(mergeLocalInto(Array.from(bookMap.values())));
      } else {
        scheduleRefresh();
      }
    }
  };
  const probeWorkers: Promise<void>[] = [];
  const probeWorkerCount = Math.min(Math.max(PROBE_CONCURRENCY, 1), probeTargets.length);
  for (let i = 0; i < probeWorkerCount; i++) { probeWorkers.push(probeWorker()); }
  Promise.all(probeWorkers).catch((e: Error) => {
    hilog.error(0x9901, TAG, 'probe pool failed: %s', e.message);
  });
}

/** 探测单本章节数+最后一章名，成功则原地更新target并返回true，失败返回false */
export async function probeOne(engine: IBookSourceEngine, sourceCode: string, target: SearchResult): Promise<boolean> {
  if (!sourceCode) return false;
  const info = await engine.bookInfo(sourceCode, target.bookUrl);
  const tocUrl = (info && info.tocUrl) ? info.tocUrl : target.bookUrl;
  const chapters = await engine.chapterList(sourceCode, tocUrl);
  if (!chapters || chapters.length === 0) return false;
  target.chapterCount = chapters.length;
  target.lastChapter = chapters[chapters.length - 1].name;
  return true;
}

/**
 * 搜索结果按关键词缓存（秒开）：写最终结果快照 + 索引LRU（上限30，超出删最旧关键词）。
 * Storage 不支持枚举 keys，用独立 index key 存关键词数组。
 */
function writeSearchCache(keyword: string, results: SearchResult[]): void {
  try {
    const storage = Storage.getInstance();
    storage.put(SEARCH_CACHE_KEY_PREFIX + keyword, JSON.stringify(results));
    const indexRaw = storage.get(SEARCH_CACHE_INDEX_KEY, '');
    let keywords: string[] = [];
    if (indexRaw) {
      const parsed = JSON.parse(indexRaw) as string[];
      if (Array.isArray(parsed)) { keywords = parsed; }
    }
    const existingIdx = keywords.indexOf(keyword);
    if (existingIdx >= 0) { keywords.splice(existingIdx, 1); }
    keywords.push(keyword);
    while (keywords.length > SEARCH_CACHE_MAX) {
      const oldest = keywords.shift();
      if (oldest) { storage.delete(SEARCH_CACHE_KEY_PREFIX + oldest); }
    }
    storage.put(SEARCH_CACHE_INDEX_KEY, JSON.stringify(keywords));
  } catch (e) {
    hilog.error(0x9901, TAG, 'writeSearchCache failed: %s', (e as Error).message);
  }
}
