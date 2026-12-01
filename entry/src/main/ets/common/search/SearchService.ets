import { BookSourceEngine } from '../source/BookSourceEngine';
import { BookItem, BookSource, SearchResult, SourceInfo, getMatchType, sortResults,
  makeSearchKey, isSearchNameUsable, normalizeSearchAuthor } from '@audiobook/source-core';
import { FileLogger } from '@audiobook/shared-infra';
import { SearchResultStore, shouldCacheSearch, CachedSource } from './SearchResultStore';
import { hilog } from '@kit.PerformanceAnalysisKit';

/**
 * 搜书入口与会话编排（INV-01）。
 * 页面只传关键词、书源和 UI 回调；单源请求、40 worker 并发、缓存、排序日志都在这里接线。
 */
export async function searchSourceBooks(sourceCode: string, keyword: string, page: number): Promise<BookItem[]> {
  return BookSourceEngine.getInstance().search(sourceCode, keyword, page);
}

const SEARCH_SORT_TAG = 'SearchSort';

/** 排序保持纯函数；诊断日志由搜索中间层统一记录。 */
export function sortSearchResults(results: SearchResult[], keyword: string): SearchResult[] {
  const inputLog = `[sort] keyword=${JSON.stringify(keyword)} in=${results.length}`;
  hilog.info(0x9901, SEARCH_SORT_TAG, inputLog);
  FileLogger.getInstance().log(SEARCH_SORT_TAG, inputLog);
  const sorted = sortResults(results, keyword);
  const top3: string = sorted.slice(0, 3).map((r: SearchResult): string => {
    const mt = getMatchType(r.name, keyword);
    return `{n:${JSON.stringify(r.name)},a:${JSON.stringify(r.author)},mt:${mt}}`;
  }).join(',');
  const outputLog = `[sort.top] ${top3}`;
  hilog.info(0x9901, SEARCH_SORT_TAG, outputLog);
  FileLogger.getInstance().log(SEARCH_SORT_TAG, outputLog);
  return sorted;
}

// 搜索并发：纯 ArkTS + 独立 HTTP 使用 40 worker；单请求由 httpFetch 15s 超时兜底
const SEARCH_CONCURRENCY = 40;
const SEARCH_REFRESH_MS = 5000;
const SEARCH_RESULT_MAX = 100;
const TAG = 'SearchService';

/** 每次搜索持有独立取消标记，旧会话不得写入新会话的界面状态。 */
export class SearchSession {
  cancelled: boolean = false;
}

export async function doSearch(
  keyword: string,
  sources: BookSource[],
  resultSourceMap: Map<string, SourceInfo>,
  setResults: (r: SearchResult[]) => void,
  setSearching: (s: boolean) => void,
  setProgress: (p: string) => void,
  setOverlay: (o: boolean) => void,
  getRefreshTimer: () => number,
  setRefreshTimer: (id: number) => void,
  session: SearchSession = new SearchSession(),
  isActive: () => boolean = (): boolean => true,
  force: boolean = false,
): Promise<void> {
  if (!keyword) return;
  // 2026-11-19：有完整缓存 → 直接显示，不再重复跑 200+ 源；再点一次搜索（force）才重搜
  if (!force) {
    const store: SearchResultStore = SearchResultStore.getInstance();
    const cached: SearchResult[] | null = store.get(keyword);
    if (cached !== null) {
      if (!isActive()) { return; }
      // 命中缓存也算一次“使用”：只提前历史排序，不延长 1 天 TTL
      store.touch(keyword);
      resultSourceMap.clear();
      for (const ref of store.getSources(keyword)) {
        const hit = sources.find((s: BookSource) => s.url === ref.sourceUrl);
        if (hit !== undefined) { resultSourceMap.set(ref.bookUrl, { code: hit.code, name: hit.name }); }
      }
      // 旧缓存没有 sources 字段：至少用结果自带的 sourceUrl 恢复单源映射
      for (const r of cached) {
        if (resultSourceMap.has(r.bookUrl) || r.sourceUrl === undefined) { continue; }
        const hit = sources.find((s: BookSource) => s.url === r.sourceUrl);
        if (hit !== undefined) { resultSourceMap.set(r.bookUrl, { code: hit.code, name: hit.name }); }
      }
      setResults(cached);
      setSearching(false);
      setOverlay(true);
      const ageMs: number = store.ageMs(keyword);
      const ageMin: number = Math.max(0, Math.round(ageMs / 60000));
      const what: string = cached.length > 0 ? `使用上次结果 ${cached.length} 本` : '上次搜索无结果';
      setProgress(`${what}（${ageMin} 分钟前）· 再点搜索重新搜`);
      FileLogger.getInstance().log(TAG, `[search.cache] keyword=${keyword} results=${cached.length} ageMin=${ageMin}`);
      return;
    }
  }
  // 每次搜索全新搜（无关键词缓存、不混书架书）：先清旧结果
  setResults([]);
  if (sources.length === 0) { setSearching(false); setOverlay(false); return; }
  setSearching(true); setOverlay(true);
  setProgress(`搜索中... 0/${sources.length} · 每 ${SEARCH_REFRESH_MS / 1000} 秒刷新`);
  resultSourceMap.clear();
  const bookMap = new Map<string, SearchResult>();

  // 边搜边显示：固定 5s 批量刷新（真节流，不是"等安静下来才刷"的 debounce）
  // 2026-11-19：把"本轮已显示多少本"带回进度行，用户能看见 5 秒一跳的周期刷新，而不是以为卡死
  let shownCount = 0;
  const flushResults = (): void => {
    if (!isActive() || session.cancelled) { return; }
    const sorted = sortSearchResults(Array.from(bookMap.values()), keyword);
    shownCount = sorted.length;
    setResults(sorted.slice(0, SEARCH_RESULT_MAX));
  };
  const refreshTimerId: number = setInterval(flushResults, SEARCH_REFRESH_MS) as number;
  setRefreshTimer(refreshTimerId);
  const stopRefresh = (): void => {
    // 只停自己的定时器；旧会话不得清掉新会话刚设的 timer
    if (refreshTimerId) { clearInterval(refreshTimerId); }
    if (getRefreshTimer() === refreshTimerId) { setRefreshTimer(0); }
  };

  // 搜索：40 并发 worker 池（数组+游标+计数器），完成即补位；
  // 超时兜底在 HttpHelper（connect/read 各 15s），超时/异常 → searchSourceBooks reject → 此处 failed，计入 failCount
  const total = sources.length;
  let nextIndex = 0;
  let doneCount = 0;
  let failCount = 0; // 搜索阶段失败/超时源计数（进度文案可见化）
  const searchWorker = async (): Promise<void> => {
    while (true) {
      if (session.cancelled || nextIndex >= total) return;
      const source = sources[nextIndex];
      nextIndex++;
      let failed = false;
      try {
        const items: BookItem[] = await searchSourceBooks(source.code, keyword, 1).catch((e: Error): BookItem[] => {
          failed = true;
          hilog.error(0x9901, TAG, 'searchOne fail %s: %s', source.code, e.message);
          return [];
        });
        // 请求返回时旧会话可能已被新搜索取代：不能再写共享 map/进度
        if (!isActive() || session.cancelled) { return; }
        if (!failed) {
          for (const item of items) {
            // 书名必须有；作者允许为空（部分源不返回作者，丢弃会损失召回）
            if (!isSearchNameUsable(item.name)) { continue; }
            const itemAuthor: string = normalizeSearchAuthor(item.author);
            const info: SourceInfo = { code: source.code, name: source.name };
            resultSourceMap.set(item.bookUrl, info);
            const key = makeSearchKey(item.name, itemAuthor);
            const existing = bookMap.get(key);
            if (existing) { existing.sourceCount++; }
            else { bookMap.set(key, { name: item.name, author: itemAuthor, bookUrl: item.bookUrl,
              coverUrl: item.coverUrl, lastChapter: item.lastChapter, sourceCount: 1, isLocal: false,
              chapterCount: -1, sourceUrl: source.url }); }
          }
        } else { failCount++; }
      } catch (e) {
        hilog.error(0x9901, TAG, 'searchOne failed: %s', (e as Error).message);
        failCount++;
      }
      doneCount++;
      if (isActive() && !session.cancelled) {
        setProgress(`搜索中... ${doneCount}/${total} · 已出 ${shownCount} 本`);
      }
    }
  };
  const workers: Promise<void>[] = [];
  const workerCount = Math.min(Math.max(SEARCH_CONCURRENCY, 1), total);
  for (let i = 0; i < workerCount; i++) { workers.push(searchWorker()); }
  await Promise.all(workers);

  // 完成段：先停定时器；旧会话/被取消则直接收尾（不留结果、不写进度）
  stopRefresh();
  if (!isActive()) { return; }
  if (session.cancelled) {
    FileLogger.getInstance().log(TAG, `[search.cancel] keyword=${keyword} done=${doneCount}/${total}`);
    setProgress('');
    setSearching(false);
    setOverlay(false);
    return;
  }
  const sortedAll = sortSearchResults(Array.from(bookMap.values()), keyword);
  const finalResults = sortedAll.slice(0, SEARCH_RESULT_MAX);
  setResults(finalResults);
  const capped: string = sortedAll.length > SEARCH_RESULT_MAX
    ? `，已合并 ${sortedAll.length} 条，显示前 ${SEARCH_RESULT_MAX}` : '';
  if (shouldCacheSearch(total, failCount, sortedAll.length)) {
    const refs: CachedSource[] = [];
    resultSourceMap.forEach((info: SourceInfo, bookUrl: string): void => {
      const hit = sources.find((s: BookSource) => s.code === info.code);
      if (hit !== undefined) {
        refs.push({ bookUrl: bookUrl, sourceUrl: hit.url, sourceCode: info.code, sourceName: info.name });
      }
    });
    SearchResultStore.getInstance().put(keyword, sortedAll, Date.now(), refs);
  }
  setProgress(failCount >= total
    ? `搜索失败：${total} 个源均未返回结果，本次不缓存`
    : `搜索完成${failCount > 0 ? `，${failCount}源失败` : ''}${capped}`);
  setSearching(false);
}
