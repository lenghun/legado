import { picker, fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { router } from '@kit.ArkUI';
import { BookSourceEngine, BookItem, BookSource } from '../common/BookSourceEngine';
import { BookshelfManager } from '../common/BookshelfManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { extractBookNameFromUri } from '../common/LocalBookImport';
import { sortResults, SearchResult, makeSearchKey } from '../common/SearchSort';
import { showAlert } from '../common/AlertDialogHelper';
import { SourceInfo } from '../common/BookshelfNavHelper';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'BookshelfActions';
const SEARCH_CONCURRENCY = 20; // 搜索worker池并发（超时兜底在 webview 内，bridge.html 30s 实际执行起算）
const SEARCH_REFRESH_MS = 500; // 界面刷新节流：500ms 合并一次 setResults
const SEARCH_RESULT_MAX = 100; // 结果上限：排序后最多取前100条，超出丢弃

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
  // 每次搜索全新搜（无关键词缓存、不混书架书）：先清旧结果
  setResults([]);
  if (sources.length === 0) { setOverlay(false); return; }
  setSearching(true); setOverlay(true);
  setProgress(`搜索中... 0/${sources.length}`);
  resultSourceMap.clear();
  const bookMap = new Map<string, SearchResult>();

  // 节流刷新：500ms 合并一次 setResults（排序后截断到上限）
  const scheduleRefresh = (): void => {
    if (getRefreshTimer()) clearTimeout(getRefreshTimer());
    setRefreshTimer(setTimeout(() => {
      setResults(sortResults(Array.from(bookMap.values()), keyword).slice(0, SEARCH_RESULT_MAX));
      setRefreshTimer(0);
    }, SEARCH_REFRESH_MS) as number);
  };

  // 搜索：20并发worker池（数组+游标+计数器），完成即补位；
  // 超时兜底在 webview 内（bridge.html _withExecTimeout 30s 实际执行起算），
  // 超时/异常 → engine.search reject → 此处 failed，计入 failCount
  const total = sources.length;
  let nextIndex = 0;
  let doneCount = 0;
  let failCount = 0; // 搜索阶段失败/超时源计数（进度文案可见化）
  const searchWorker = async (): Promise<void> => {
    while (true) {
      if (nextIndex >= total) return;
      const source = sources[nextIndex];
      nextIndex++;
      let failed = false;
      try {
        const items: BookItem[] = await engine.search(source.code, keyword, 1).catch((e: Error): BookItem[] => {
          failed = true;
          hilog.error(0x9901, TAG, 'searchOne fail %s: %s', source.code, e.message);
          return [];
        });
        if (!failed) {
          for (const item of items) {
            // 逐条校验：name/author任一为空 = 异常数据，与请求失败同处理——丢弃不进统计
            if (!item.name || !item.name.trim() || !item.author || !item.author.trim()) { continue; }
            const info: SourceInfo = { code: source.code, name: source.name };
            resultSourceMap.set(item.bookUrl, info);
            const key = makeSearchKey(item.name, item.author);
            const existing = bookMap.get(key);
            if (existing) { existing.sourceCount++; }
            else { bookMap.set(key, { name: item.name, author: item.author, bookUrl: item.bookUrl,
              coverUrl: item.coverUrl, lastChapter: item.lastChapter, sourceCount: 1, isLocal: false,
              chapterCount: -1 }); }
          }
        } else { failCount++; }
        scheduleRefresh();
      } catch (e) {
        hilog.error(0x9901, TAG, 'searchOne failed: %s', (e as Error).message);
        failCount++;
      }
      doneCount++;
      setProgress(`搜索中... ${doneCount}/${total}`);
    }
  };
  const workers: Promise<void>[] = [];
  const workerCount = Math.min(Math.max(SEARCH_CONCURRENCY, 1), total);
  for (let i = 0; i < workerCount; i++) { workers.push(searchWorker()); }
  await Promise.all(workers);

  // 完成段：清残留节流定时器，最终排序+截断到上限，一次性铺结果
  if (getRefreshTimer()) { clearTimeout(getRefreshTimer()); setRefreshTimer(0); }
  const sortedAll = sortResults(Array.from(bookMap.values()), keyword);
  const finalResults = sortedAll.slice(0, SEARCH_RESULT_MAX);
  setResults(finalResults);
  const capped: string = sortedAll.length > SEARCH_RESULT_MAX
    ? `，已合并 ${sortedAll.length} 条，显示前 ${SEARCH_RESULT_MAX}` : '';
  setProgress(`搜索完成${failCount > 0 ? `，${failCount}源失败` : ''}${capped}`);
  setSearching(false);
  setTimeout(() => { if (!keyword) setProgress(''); }, 2000);
}
