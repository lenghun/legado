import { picker, fileIo, fileUri } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { router } from '@kit.ArkUI';
import { BookItem, BookSource } from '@audiobook/source-core';
import { searchSourceBooks } from '../common/SearchService';
import { BookshelfManager } from '../common/BookshelfManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { extractBookNameFromUri } from '@audiobook/source-core';
import { sortResults, SearchResult, makeSearchKey, isSearchNameUsable, normalizeSearchAuthor } from '@audiobook/source-core';
import { showAlert } from '../common/AlertDialogHelper';
import { SourceInfo } from '../common/BookshelfNavHelper';
import { ChunkedTextDecoder, looksLikeGbk } from '@audiobook/source-core';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from '@audiobook/shared-infra';
import { SearchResultStore, shouldCacheSearch, CachedSource } from '../common/SearchResultStore';

const TAG = 'BookshelfActions';
// 搜索并发：L4 后为纯 ArkTS + 独立 HTTP，20 → 40（源多时耗时减半；单请求仍由 httpFetch 15s 超时兜底）
const SEARCH_CONCURRENCY = 40;
const SEARCH_REFRESH_MS = 5000; // 界面刷新节流：每 5s 把已到结果批量刷一次（边搜边显示）
/**
 * 搜索会话：离开搜索界面时把 cancelled 置 true，worker 在下一个书源前退出。
 * 用对象而不用全局布尔：并发多入口（重开搜索）时各自独立，不会互相踩。
 */
export class SearchSession {
  cancelled: boolean = false;
}
const SEARCH_RESULT_MAX = 100; // 结果上限：排序后最多取前100条，超出丢弃

const LOCAL_TXT_MAX_BYTES = 50 * 1024 * 1024; // 本地TXT导入上限：50MB（产品约束，statSync 先判，不读内容）
const LOCAL_TXT_READ_CHUNK = 64 * 1024; // 单块读取 64KB：摊薄系统调用，又让每块解码/拼接开销可控
const LOCAL_TXT_PROBE_BYTES = 4096; // 编码探测只取首 4KB（与旧实现同区间，保证 GBK 判定不变）
const LOCAL_TXT_YIELD_CHUNKS = 16; // 每 16 块（1MB）让出一次事件循环，避免导入期间 UI 冻结

/**
 * C2: 分块流式读取 + 流式解码本地 TXT，替代"整文件 ArrayBuffer + 一次全量解码"。
 *
 * 为什么不再 new ArrayBuffer(stat.size)：整文件缓冲会和解码后的 content 同时驻留内存，
 * 50MB 文件实测峰值 90~120MB；改成固定 64KB 读缓冲后，峰值只剩"解码结果 + 一份 content"。
 * 为什么用 stream=true 逐块解码：多字节字符（UTF-8 中文 3 字节 / GBK 中文 2 字节 / emoji 4 字节）
 * 可能正好跨 64KB 块边界，SDK 的 decodeWithStream 在 stream=true 时会缓存不完整的尾字节、
 * 等下一块拼上再输出；最后 finish() 用 stream=false 冲刷残留，结果与旧的"整文件一次解码"一致。
 * 为什么每若干块 await setTimeout(0)：本函数在 UI 线程执行，读+解码是同步 CPU 工作，
 * 分段让出事件循环，让点击/渲染有机会插空，避免整本书导入时界面卡死数秒。
 */
async function readLocalTxtContent(uri: string): Promise<string> {
  const file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
  const fd = file.fd;
  try {
    const readBuffer = new ArrayBuffer(LOCAL_TXT_READ_CHUNK);
    const readView = new Uint8Array(readBuffer);
    let bytesRead = fileIo.readSync(fd, readBuffer);

    // 编码探测：语义与旧实现完全一致（先看 BOM，再用首 4KB 按 UTF-8 试解码数 U+FFFD）
    let encoding = 'utf-8';
    if (bytesRead >= 3 && readView[0] === 0xEF && readView[1] === 0xBB && readView[2] === 0xBF) {
      encoding = 'utf-8';
    } else if (bytesRead > 0) {
      const probeLen = bytesRead > LOCAL_TXT_PROBE_BYTES ? LOCAL_TXT_PROBE_BYTES : bytesRead;
      const probeDecoder = util.TextDecoder.create('utf-8');
      const probeText = probeDecoder.decodeWithStream(readView.subarray(0, probeLen));
      if (looksLikeGbk(probeText)) {
        encoding = 'gbk';
      }
    }

    const decoder = util.TextDecoder.create(encoding);
    const chunked = new ChunkedTextDecoder((input: Uint8Array, more: boolean): string => {
      return more ? decoder.decodeWithStream(input, { stream: true }) : decoder.decodeWithStream(input);
    });

    let chunkCount = 0;
    while (bytesRead > 0) {
      // 拷贝成"精确长度"的块再交给解码器：读缓冲会被下一块覆盖，而 subarray 只是视图，
      // 若系统解码器不尊重 TypedArray 的 byteOffset/byteLength 就会读到上一块残留；
      // 每次多拷 64KB 量级、GC 可立即回收，比整文件 ArrayBuffer 的峰值小一个数量级。
      const chunk = new Uint8Array(readView.subarray(0, bytesRead));
      chunked.push(chunk);
      chunkCount++;
      if ((chunkCount % LOCAL_TXT_YIELD_CHUNKS) === 0) {
        // 让出 UI 线程：setTimeout(0) 排到下一轮事件循环，期间可处理点击和界面刷新
        await new Promise<void>((resolve) => { setTimeout(() => { resolve(); }, 0); });
      }
      bytesRead = fileIo.readSync(fd, readBuffer);
    }
    return chunked.finish();
  } finally {
    try { fileIo.closeSync(file); } catch (e) { hilog.error(0x9901, TAG, 'closeSync failed: %s', (e as Error).message); }
  }
}

export async function pickLocalFile(refreshBookshelf: () => void): Promise<void> {
  try {
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = ['.txt'];
    const documentPicker = new picker.DocumentViewPicker();
    const uris: string[] = await documentPicker.select(options);
    if (uris.length === 0) return;
    // picker 返回的是 file://docs/... 形式的 URI。statSync 只认路径/fd，
    // 且部分设备上 fileIo.openSync(uri) 也解析不了该 URI，所以先按 URI 打开，
    // 失败就转成本地路径再打开（picker 的临时授权同样覆盖该路径）。
    let target: string = uris[0];
    let fileSize = -1;
    try {
      const probe = fileIo.openSync(target, fileIo.OpenMode.READ_ONLY);
      try { fileSize = fileIo.statSync(probe.fd).size; } finally { fileIo.closeSync(probe); }
    } catch (e) {
      hilog.warn(0x9901, TAG, 'open(uri) failed: %s, fallback to path', (e as Error).message);
      target = new fileUri.FileUri(uris[0]).path;
      const probe = fileIo.openSync(target, fileIo.OpenMode.READ_ONLY);
      try { fileSize = fileIo.statSync(probe.fd).size; } finally { fileIo.closeSync(probe); }
    }
    if (fileSize > LOCAL_TXT_MAX_BYTES) {
      showAlert('文件过大', 'TXT文件不能超过50MB', '知道了', () => {});
      return;
    }
    const content = await readLocalTxtContent(target);
    const bookName = extractBookNameFromUri(target);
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
    const sorted = sortResults(Array.from(bookMap.values()), keyword);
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
  const sortedAll = sortResults(Array.from(bookMap.values()), keyword);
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
