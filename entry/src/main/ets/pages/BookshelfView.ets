import { router } from '@kit.ArkUI';
import { picker, fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BookSourceEngine, BookItem, BookSource, ChapterItem } from '../common/BookSourceEngine';
import { BookSourceManager } from '../common/BookSourceManager';
import { BookshelfManager, BookshelfItem } from '../common/BookshelfManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { sortResults, SearchResult, makeSearchKey } from '../common/SearchSort';
import { showAlert } from '../common/AlertDialogHelper';
import { SearchResultsList } from './components/SearchResultsList';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { inputMethod } from '@kit.IMEKit';

const TAG = 'BookshelfView';

interface SourceInfo {
  code: string;
  name: string;
}

@Component
export struct BookshelfView {
  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @StorageLink('bookshelfHasSearch') @Watch('onSearchOverlayChanged') hasSearchOverlay: boolean = false;
  @State keyword: string = '';
  @State searching: boolean = false;
  @State sources: BookSource[] = [];
  @State bookshelf: BookshelfItem[] = [];
  @State showMoreActions: boolean = false;
  @State searchResults: SearchResult[] = [];
  @State searchProgress: string = ''; // 搜索进度 "搜索中... N/M"
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private srcMgr: BookSourceManager = BookSourceManager.getInstance();
  private resultSourceMap: Map<string, SourceInfo> = new Map();
  private searchRefreshTimer: number = 0;

  onRefresh(): void {
    this.sources = this.srcMgr.getSources();
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();
  }

  aboutToAppear() {
    // Load bookshelf data immediately on component creation — don't wait for refreshTrigger
    this.sources = this.srcMgr.getSources();
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();
  }

  onPageShow(): void {
    // 从 ReaderPage 返回时刷新书架数据——确保 lastPageIndex/lastChapterIndex 是最新值
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();
  }

  /** MainPage.onBackPress 通过 AppStorage 通知清除搜索 */
  onSearchOverlayChanged(): void {
    // 只有从 false 变化时才清除（MainPage 返回键触发）
    // onChange 中设置 hasSearchOverlay 不会触发清除，因为 keyword 已由 TextInput 管理
    if (!this.hasSearchOverlay && this.searchResults.length > 0) {
      this.searchResults = [];
      this.searching = false;
    }
  }

  onBackPress(): boolean {
    if (this.searchResults.length > 0) {
      this.searchResults = [];
      this.keyword = '';
      this.hasSearchOverlay = false;
      return true;
    }
    if (this.showMoreActions) {
      this.showMoreActions = false;
      return true;
    }
    return false;
  }

  build() {
    Column() {
      // Search bar
      Row({ space: 8 }) {
        if (this.searchResults.length > 0) {
          Button('←', { type: ButtonType.Normal })
            .width(40).height(40)
            .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_primary')).borderRadius(8)
            .onClick(() => {
              this.searchResults = [];
              this.keyword = '';
            })
        }
        TextInput({ placeholder: '搜索小说...', text: this.keyword })
          .layoutWeight(1)
          .backgroundColor($r('app.color.bg_button')).borderRadius(8).fontColor($r('app.color.text_primary'))
          .onChange((v: string) => {
            this.keyword = v;
            // 输入时实时过滤书架
            if (v.trim().length === 0) {
              this.searchResults = [];
              this.hasSearchOverlay = false;
              return;
            }
            const localMatch = this.bookshelf.filter((b: BookshelfItem) =>
              b.bookName.includes(v) || b.author.includes(v) || v.includes(b.bookName)
            );
            hilog.info(0x9901, TAG, '[onChange] keyword=%s bookshelfSize=%d localMatch=%d bookNames=[%s]', v, this.bookshelf.length, localMatch.length, this.bookshelf.map((b: BookshelfItem) => b.bookName).join(','));
            if (localMatch.length > 0) {
              this.searchResults = localMatch.map((b: BookshelfItem): SearchResult => {
                return {
                  name: b.bookName, author: b.author, bookUrl: b.bookUrls[b.activeSourceUrl] || '',
                  coverUrl: b.coverUrl, lastChapter: b.lastChapterName,
                  sourceCount: b.sourceUrls.length, isLocal: b.activeSourceUrl === 'local',
                };
              });
              this.hasSearchOverlay = true;
            } else {
              this.searchResults = [];
              this.hasSearchOverlay = false;
            }
          })
          .onSubmit(() => { this.doSearch(); })
        Button('搜索', { type: ButtonType.Normal })
          .width(60).height(40)
          .backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
          .enabled(!this.searching && this.sources.length > 0)
          .onClick(() => {
            inputMethod.getController().stopInputSession().catch((e: Error) => {
              hilog.error(0x9901, TAG, 'stopInputSession failed: %s', (e as Error).message);
            });
            this.doSearch();
          })
        Button('⋮', { type: ButtonType.Normal })
          .width(36).height(40).fontSize(18)
          .backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
          .onClick(() => { this.showMoreActions = !this.showMoreActions; })
      }
      .width('100%').padding(8)

      // More actions
      if (this.showMoreActions) {
        Row({ space: 8 }) {
          Button('导入本地', { type: ButtonType.Normal })
            .height(32)
            .backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
            .onClick(() => {
              this.showMoreActions = false;
              this.pickLocalFile();
            })
        }
        .width('100%').padding({ left: 8, right: 8, bottom: 4 })
      }

      // Status line — only when not in search overlay
      if (!this.hasSearchOverlay) {
        if (this.searching && this.searchProgress) {
          Text(this.searchProgress)
            .width('100%').fontSize(12).fontColor($r('app.color.accent_blue'))
            .padding({ left: 12, top: 4, bottom: 4 })
        } else {
          Text(`${this.bookshelf.length}本书 · ${this.sources.length}个书源 · 长按删除`)
            .width('100%').fontSize(12).fontColor($r('app.color.text_secondary'))
            .padding({ left: 12, top: 4, bottom: 4 })
        }
      }

      // Bookshelf or search results
      if (this.hasSearchOverlay) {
        SearchResultsList({
          results: this.searchResults, progress: this.searchProgress,
          searching: this.searching, onSelect: (item: SearchResult) => this.openSearchResult(item)
        })
      } else if (this.bookshelf.length > 0) {
        // Bookshelf list with dividers
        List({ space: 1 }) {
          ForEach(this.bookshelf, (item: BookshelfItem) => {
            ListItem() {
              Row({ space: 12 }) {
                Column() {
                  Text(item.bookName).fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(1)
                  Row({ space: 6 }) {
                    Text(item.author).fontSize(13).fontColor($r('app.color.text_secondary')).maxLines(1).layoutWeight(1)
                    if (item.sourceUrls.length > 1) {
                      Text(`${item.sourceUrls.length}源`).fontSize(11).fontColor($r('app.color.text_secondary'))
                    }
                  }
                  if (item.lastChapterName) {
                    Text('读到: ' + item.lastChapterName).fontSize(12).fontColor($r('app.color.text_hint')).maxLines(1)
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
              }
              .width('100%').padding(14)
              .backgroundColor($r('app.color.bg_card'))
              .onClick(() => { this.openBookshelfItem(item); })
              .gesture(
                LongPressGesture().onAction(() => {
                  showAlert('移出书架', `确定将「${item.bookName}」移出书架？`, '移出', () => {
                    BookshelfManager.getInstance().removeBook(item.bookKey);
                    this.bookshelf = BookshelfManager.getInstance().getBookshelf();
                  }, '取消', true);
                })
              )
            }
          })
        }
        .width('100%').layoutWeight(1)
        .divider({ strokeWidth: 0.5, color: $r('app.color.divider'), startMargin: 12, endMargin: 12 })
      } else if (!this.searching) {
        // Empty state — no icon, just text
        Column() {
          Text('暂无书籍').fontSize(15).fontColor($r('app.color.text_hint'))
          Text('搜索小说或导入本地书籍').fontSize(13).fontColor('#555').margin({ top: 4 })
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      }

      if (this.searching) {
        Column({ space: 4 }) {
          LoadingProgress().width(28).height(28)
          if (this.searchProgress) {
            Text(this.searchProgress).fontSize(12).fontColor($r('app.color.text_secondary'))
          }
        }
        .width('100%').margin({ bottom: 12 })
      }
    }
    .width('100%').height('100%')
  }

  private async pickLocalFile(): Promise<void> {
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
        buf = new ArrayBuffer(stat.size);
        fileIo.readSync(file.fd, buf);
      } finally {
        try { fileIo.closeSync(file); } catch (e) { hilog.error(0x9901, TAG, 'closeSync failed: %s', (e as Error).message); }
      }
      const decoder = util.TextDecoder.create('utf-8');
      const content = decoder.decodeWithStream(new Uint8Array(buf));

      // Derive book name from filename
      const parts = uris[0].split('/');
      const fileName = parts.length > 0 ? parts[parts.length - 1] : '未知';
      const bookName = fileName.replace(/\.txt$/i, '');

      const result = await LocalBookManager.getInstance().importBook(bookName, content);
      const bookKey = result.bookKey;
      const chapters = result.chapters;
      if (chapters.length === 0) {
        showAlert('导入失败', '未解析到章节内容', '知道了', () => {});
        return;
      }

      BookshelfManager.getInstance().addBook(bookName, '本地导入', 'local', bookKey, '');
      this.bookshelf = BookshelfManager.getInstance().getBookshelf();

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

  private async doSearch(): Promise<void> {
    if (!this.keyword) return;
    hilog.info(0x9901, TAG, '[doSearch] keyword=%s bookshelfSize=%d sources=%d', this.keyword, this.bookshelf.length, this.sources.length);
    const localMatch = this.bookshelf.filter((b: BookshelfItem) =>
      b.bookName.includes(this.keyword) || b.author.includes(this.keyword) || this.keyword.includes(b.bookName)
    );
    const localResults: SearchResult[] = localMatch.map((b: BookshelfItem): SearchResult => {
      return {
        name: b.bookName, author: b.author, bookUrl: b.bookUrls[b.activeSourceUrl] || '',
        coverUrl: b.coverUrl, lastChapter: b.lastChapterName,
        sourceCount: b.sourceUrls.length, isLocal: b.activeSourceUrl === 'local',
      };
    });
    hilog.info(0x9901, TAG, '[doSearch] localResults=%d bookNames=[%s]', localResults.length, localResults.map((r: SearchResult) => r.name).join(','));
    // 立即显示本地结果
    this.searchResults = localResults;
    if (this.sources.length === 0) {
      this.hasSearchOverlay = localResults.length > 0;
      return;
    }
    this.searching = true;
    this.hasSearchOverlay = true;
    this.searchProgress = `搜索中... 0/${this.sources.length}`;
    this.resultSourceMap.clear();

    const bookMap = new Map<string, SearchResult>();
    const BATCH_SIZE = 10;
    const keyword = this.keyword;

    // searchOne merges results immediately on completion + schedules debounced refresh
    const searchOne = async (source: BookSource): Promise<void> => {
      try {
        const timeout = new Promise<BookItem[]>((resolve) => setTimeout(() => resolve([]), 5000));
        const items = await Promise.race([
          this.engine.search(source.code, this.keyword, 1),
          timeout,
        ]);
        hilog.info(0x9901, TAG, '[searchOne] source=%s items=%d', source.name, items.length);
        for (const item of items) {
          const info: SourceInfo = { code: source.code, name: source.name };
          this.resultSourceMap.set(item.bookUrl, info);
          const key = makeSearchKey(item.name, item.author);
          const existing = bookMap.get(key);
          hilog.info(0x9901, TAG, '[searchOne] item: name=%s author=%s key=%s existing=%s', item.name, item.author, key, String(existing !== undefined));
          if (existing) {
            existing.sourceCount++;
          } else {
            const sr: SearchResult = {
              name: item.name, author: item.author, bookUrl: item.bookUrl,
              coverUrl: item.coverUrl, lastChapter: item.lastChapter,
              sourceCount: 1, isLocal: false,
            };
            bookMap.set(key, sr);
          }
        }
        hilog.info(0x9901, TAG, '[searchOne] bookMap.size=%d after source=%s', bookMap.size, source.name);
        if (this.searchRefreshTimer) clearTimeout(this.searchRefreshTimer);
        this.searchRefreshTimer = setTimeout(() => {
          // 去重：网络结果中排除已在本地结果中的书
          const localKeys = localResults.map((r: SearchResult) => makeSearchKey(r.name, r.author));
          const networkResults = sortResults(Array.from(bookMap.values()).filter((r: SearchResult) =>
            !localKeys.includes(makeSearchKey(r.name, r.author))
          ), keyword);
          this.searchResults = [...localResults, ...networkResults];
          this.searchRefreshTimer = 0;
        }, 100);
      } catch (e) {
        hilog.error(0x9901, TAG, 'searchOne failed for %s: %s', source.name, (e as Error).message);
      }
    };

    // Batch 10 concurrent — allSettled so one failure doesn't block others
    for (let i = 0; i < this.sources.length; i += BATCH_SIZE) {
      const batch = this.sources.slice(i, i + BATCH_SIZE);
      await Promise.allSettled(batch.map(s => searchOne(s)));
      const searchedCount = Math.min(i + BATCH_SIZE, this.sources.length);
      this.searchProgress = `搜索中... ${searchedCount}/${this.sources.length}`;
      hilog.info(0x9901, TAG, 'Searched %d/%d sources, %d results', searchedCount, this.sources.length, bookMap.size);
    }

    // Final flush — ensure last debounced results are applied immediately
    if (this.searchRefreshTimer) { clearTimeout(this.searchRefreshTimer); this.searchRefreshTimer = 0; }
    this.searchResults = [...localResults, ...sortResults(Array.from(bookMap.values()), keyword)];

    this.searchProgress = '搜索完成';
    this.searching = false;
    setTimeout(() => { if (!this.searching) this.searchProgress = ''; }, 2000);
  }

  private openSearchResult(item: SearchResult): void {
    const bookKey = BookshelfManager.makeBookKey(item.name, item.author);
    const existing = BookshelfManager.getInstance().getBookshelf().find((b: BookshelfItem) => b.bookKey === bookKey);

    if (existing) {
      // 已在书架 → 保留阅读进度，直接跳转
      hilog.info(0x9901, TAG, 'openSearchResult: book already in shelf, preserving progress');
      const cached = this.resultSourceMap.get(item.bookUrl);
      const sourceCode = cached ? cached.code : this.sources[0]?.code || '';
      router.pushUrl({ url: 'pages/ReaderPage', params: this.buildReaderParams(item.bookUrl, item.name, bookKey, sourceCode, existing.lastChapterIndex, '', existing.lastPageIndex, existing.lastChunkIndex) });
      return;
    }

    const cached = this.resultSourceMap.get(item.bookUrl);
    const sourceUrl = cached ? this.srcMgr.getAllSources().find(s => s.code === cached.code)?.url || '' : '';
    BookshelfManager.getInstance().addBook(item.name, item.author, sourceUrl, item.bookUrl, item.coverUrl);
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();

    // Auto-associate all sources that returned this book — so loadChapters has fallbacks
    this.resultSourceMap.forEach((info: SourceInfo, url: string) => {
      if (url === item.bookUrl) return; // already added
      const srcUrl = this.srcMgr.getAllSources().find(s => s.code === info.code)?.url || '';
      if (srcUrl && srcUrl !== sourceUrl) {
        BookshelfManager.getInstance().addBook(item.name, item.author, srcUrl, url, item.coverUrl);
        hilog.info(0x9901, TAG, 'Auto-associated source: %s for book: %s', srcUrl, item.name);
      }
    });

    const sourceCode = cached ? cached.code : this.sources[0]?.code || '';
    router.pushUrl({ url: 'pages/ReaderPage', params: this.buildReaderParams(item.bookUrl, item.name, bookKey, sourceCode, 0, '', 0, 0) });
  }

  private openBookshelfItem(item: BookshelfItem): void {
    const isLocal = item.activeSourceUrl === 'local';
    const bookUrl = isLocal ? (item.bookUrls['local'] || item.bookKey) : BookshelfManager.getInstance().getBookUrl(item.bookKey, item.activeSourceUrl);
    const sourceCode = isLocal ? 'local' : this.srcMgr.getSourceCode(item.activeSourceUrl);
    router.pushUrl({ url: 'pages/ReaderPage', params: this.buildReaderParams(bookUrl, item.bookName, item.bookKey, sourceCode, item.lastChapterIndex, item.lastChapterName, item.lastChunkIndex, item.lastPageIndex || 0) });
  }

  /** 构建 ReaderPage 路由参数 — chapterList 为空时 ReaderPage 异步加载 */
  private buildReaderParams(bookUrl: string, bookName: string, bookKey: string, sourceCode: string, chapterIndex: number, chapterName: string, startChunk: number, startPage: number): Record<string, Object> {
    return {
      'bookUrl': bookUrl, 'bookName': bookName, 'bookKey': bookKey,
      'sourceCode': sourceCode, 'chapterIndex': chapterIndex,
      'chapterName': chapterName, 'chapterUrl': '',
      'totalChapters': 0, 'chapterList': [] as ChapterItem[],
      'startChunk': startChunk, 'startPage': startPage,
    };
  }
}
