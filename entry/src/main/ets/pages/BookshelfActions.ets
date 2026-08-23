import { picker, fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { router } from '@kit.ArkUI';
import { BookSourceEngine, BookItem, BookSource } from '../common/BookSourceEngine';
import { BookshelfManager, BookshelfItem } from '../common/BookshelfManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { extractBookNameFromUri } from '../common/LocalBookImport';
import { sortResults, SearchResult, makeSearchKey } from '../common/SearchSort';
import { showAlert } from '../common/AlertDialogHelper';
import { SourceInfo } from '../common/BookshelfNavHelper';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'BookshelfActions';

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
  const localMatch = bookshelf.filter((b: BookshelfItem) =>
    b.bookName.includes(keyword) || b.author.includes(keyword) || keyword.includes(b.bookName)
  );
  const localResults: SearchResult[] = localMatch.map((b: BookshelfItem): SearchResult => {
    return { name: b.bookName, author: b.author, bookUrl: b.bookUrls[b.activeSourceUrl] || '',
      coverUrl: b.coverUrl, lastChapter: b.lastChapterName, sourceCount: b.sourceUrls.length, isLocal: b.activeSourceUrl === 'local' };
  });
  setResults(localResults);
  if (sources.length === 0) { setOverlay(localResults.length > 0); return; }
  setSearching(true); setOverlay(true);
  setProgress(`搜索中... 0/${sources.length}`);
  resultSourceMap.clear();
  const bookMap = new Map<string, SearchResult>();
  const BATCH_SIZE = 10;
  for (let i = 0; i < sources.length; i += BATCH_SIZE) {
    const batch = sources.slice(i, i + BATCH_SIZE);
    await Promise.allSettled(batch.map(async (source) => {
      try {
        const timeout = new Promise<BookItem[]>((resolve) => setTimeout(() => resolve([]), 5000));
        const items: BookItem[] = await Promise.race([engine.search(source.code, keyword, 1), timeout]);
        for (const item of items) {
          const info: SourceInfo = { code: source.code, name: source.name };
          resultSourceMap.set(item.bookUrl, info);
          const key = makeSearchKey(item.name, item.author);
          const existing = bookMap.get(key);
          if (existing) { existing.sourceCount++; }
          else { bookMap.set(key, { name: item.name, author: item.author, bookUrl: item.bookUrl,
            coverUrl: item.coverUrl, lastChapter: item.lastChapter, sourceCount: 1, isLocal: false }); }
        }
        if (getRefreshTimer()) clearTimeout(getRefreshTimer());
        setRefreshTimer(setTimeout(() => {
          const localKeys = localResults.map((r: SearchResult) => makeSearchKey(r.name, r.author));
          const networkResults = sortResults(Array.from(bookMap.values()).filter((r: SearchResult) =>
            !localKeys.includes(makeSearchKey(r.name, r.author))), keyword);
          setResults([...localResults, ...networkResults]);
          setRefreshTimer(0);
        }, 100) as number);
      } catch (e) { hilog.error(0x9901, TAG, 'searchOne failed: %s', (e as Error).message); }
    }));
    setProgress(`搜索中... ${Math.min(i + BATCH_SIZE, sources.length)}/${sources.length}`);
  }
  if (getRefreshTimer()) { clearTimeout(getRefreshTimer()); setRefreshTimer(0); }
  setResults([...localResults, ...sortResults(Array.from(bookMap.values()), keyword)]);
  setProgress('搜索完成'); setSearching(false);
  setTimeout(() => { if (!keyword) setProgress(''); }, 2000);
}
