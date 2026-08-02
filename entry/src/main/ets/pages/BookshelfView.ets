import { router } from '@kit.ArkUI';
import { picker, fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BookSourceEngine, BookItem, BookSource } from '../common/BookSourceEngine';
import { BookSourceManager } from '../common/BookSourceManager';
import { BookshelfManager, BookshelfItem } from '../common/BookshelfManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { sortResults, SearchResult } from '../common/SearchSort';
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

  onRefresh(): void {
    this.sources = this.srcMgr.getSources();
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();
  }

  aboutToAppear() {
    // Load bookshelf data immediately on component creation — don't wait for refreshTrigger
    this.sources = this.srcMgr.getSources();
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();
  }

  onBackPress(): boolean {
    if (this.searchResults.length > 0) {
      this.searchResults = [];
      this.keyword = '';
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
            .backgroundColor('#1E1E1E').fontColor('#e0e0e0').borderRadius(8)
            .onClick(() => {
              this.searchResults = [];
              this.keyword = '';
            })
        }
        TextInput({ placeholder: '搜索小说...', text: this.keyword })
          .layoutWeight(1)
          .backgroundColor('#1E1E1E').borderRadius(8).fontColor('#e0e0e0')
          .onChange((v: string) => { this.keyword = v; })
          .onSubmit(() => { this.doSearch(); })
        Button('搜索', { type: ButtonType.Normal })
          .width(60).height(40)
          .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
          .enabled(!this.searching && this.sources.length > 0)
          .onClick(() => {
            inputMethod.getController().stopInputSession().catch((e: Error) => {
              hilog.error(0x9901, TAG, 'stopInputSession failed: %s', (e as Error).message);
            });
            this.doSearch();
          })
        Button('⋮', { type: ButtonType.Normal })
          .width(36).height(40).fontSize(18)
          .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
          .onClick(() => { this.showMoreActions = !this.showMoreActions; })
      }
      .width('100%').padding(8)

      // More actions
      if (this.showMoreActions) {
        Row({ space: 8 }) {
          Button('导入本地', { type: ButtonType.Normal })
            .height(32)
            .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
            .onClick(() => {
              this.showMoreActions = false;
              this.pickLocalFile();
            })
        }
        .width('100%').padding({ left: 8, right: 8, bottom: 4 })
      }

      // Status line — merged, simple
      if (this.searchResults.length === 0) {
        if (this.searching && this.searchProgress) {
          Text(this.searchProgress)
            .width('100%').fontSize(12).fontColor('#64b5f6')
            .padding({ left: 12, top: 4, bottom: 4 })
        } else {
          Text(`${this.bookshelf.length}本书 · ${this.sources.length}个书源 · 长按删除`)
            .width('100%').fontSize(12).fontColor('#888')
            .padding({ left: 12, top: 4, bottom: 4 })
        }
      }

      // Bookshelf or search results
      if (this.searchResults.length > 0) {
        // Search progress line
        if (this.searchProgress) {
          Text(this.searchProgress)
            .fontSize(12).fontColor(this.searching ? '#64b5f6' : '#888')
            .width('100%').padding({ left: 12, top: 4, bottom: 4 })
        }

        // Search results with local/remote separation
        List({ space: 1 }) {
          if (this.searchResults.some(r => r.isLocal)) {
            ListItem() {
              Text('本地书籍')
                .fontSize(12).fontColor('#666')
                .width('100%').padding({ left: 12, top: 8, bottom: 4 })
            }
          }
          ForEach(this.searchResults.filter((r: SearchResult) => r.isLocal), (item: SearchResult) => {
            ListItem() {
              this.SearchResultItem(item)
            }
          })

          if (this.searchResults.some(r => !r.isLocal)) {
            ListItem() {
              Text('书源搜索结果')
                .fontSize(12).fontColor('#666')
                .width('100%').padding({ left: 12, top: 8, bottom: 4 })
            }
          }
          ForEach(this.searchResults.filter((r: SearchResult) => !r.isLocal), (item: SearchResult) => {
            ListItem() {
              this.SearchResultItem(item)
            }
          })
        }
        .width('100%').layoutWeight(1)
        .divider({ strokeWidth: 0.5, color: '#1A1A1A', startMargin: 12, endMargin: 12 })
      } else if (this.bookshelf.length > 0) {
        // Bookshelf list with dividers
        List({ space: 1 }) {
          ForEach(this.bookshelf, (item: BookshelfItem) => {
            ListItem() {
              Row({ space: 12 }) {
                Column() {
                  Text(item.bookName).fontSize(16).fontWeight(FontWeight.Medium).fontColor('#e0e0e0').maxLines(1)
                  Row({ space: 6 }) {
                    Text(item.author).fontSize(13).fontColor('#888').maxLines(1).layoutWeight(1)
                    if (item.sourceUrls.length > 1) {
                      Text(`${item.sourceUrls.length}源`).fontSize(11).fontColor('#888')
                    }
                  }
                  if (item.lastChapterName) {
                    Text('读到: ' + item.lastChapterName).fontSize(12).fontColor('#666').maxLines(1)
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
              }
              .width('100%').padding(14)
              .backgroundColor('#121212')
              .onClick(() => { this.openBookshelfItem(item); })
              .gesture(
                LongPressGesture().onAction(() => {
                  AlertDialog.show({
                    title: '移出书架',
                    message: `确定将「${item.bookName}」移出书架？`,
                    primaryButton: {
                      value: '移出', fontColor: '#ef5350',
                      action: () => {
                        BookshelfManager.getInstance().removeBook(item.bookKey);
                        this.bookshelf = BookshelfManager.getInstance().getBookshelf();
                      }
                    },
                    secondaryButton: { value: '取消', action: () => {} }
                  });
                })
              )
            }
          })
        }
        .width('100%').layoutWeight(1)
        .divider({ strokeWidth: 0.5, color: '#1A1A1A', startMargin: 12, endMargin: 12 })
      } else if (!this.searching) {
        // Empty state — no icon, just text
        Column() {
          Text('暂无书籍').fontSize(15).fontColor('#666')
          Text('搜索小说或导入本地书籍').fontSize(13).fontColor('#555').margin({ top: 4 })
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      }

      if (this.searching) {
        Column({ space: 4 }) {
          LoadingProgress().width(28).height(28)
          if (this.searchProgress) {
            Text(this.searchProgress).fontSize(12).fontColor('#888')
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
        try { fileIo.closeSync(file); } catch (e) { /* ignore */ }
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
        AlertDialog.show({
          title: '导入失败', message: '未解析到章节内容',
          primaryButton: { value: '知道了', action: () => {} },
          secondaryButton: { value: '', action: () => {} }
        });
        return;
      }

      BookshelfManager.getInstance().addBook(bookName, '本地导入', 'local', bookKey, '');
      this.bookshelf = BookshelfManager.getInstance().getBookshelf();

      AlertDialog.show({
        title: '导入成功',
        message: `「${bookName}」\n共 ${chapters.length} 章`,
        primaryButton: {
          value: '阅读',
          action: () => {
            const params: Record<string, Object> = {
              'bookUrl': bookKey, 'bookName': bookName, 'author': '本地导入',
              'bookKey': BookshelfManager.makeBookKey(bookName, '本地导入'),
              'sourceCode': 'local', 'lastChapterIndex': 0, 'lastChapterName': '',
              'lastChunkIndex': 0, 'autoOpenReader': true, 'startPage': 0,
            };
            router.pushUrl({ url: 'pages/ChapterListPage', params: params });
          }
        },
        secondaryButton: { value: '稍后', action: () => {} }
      });
    } catch (e) {
      hilog.error(0x9901, TAG, 'pickLocalFile failed: %s', (e as Error).message);
      AlertDialog.show({
        title: '导入失败', message: (e as Error).message,
        primaryButton: { value: '知道了', action: () => {} },
        secondaryButton: { value: '', action: () => {} }
      });
    }
  }

  @Builder SearchResultItem(item: SearchResult) {
    Row({ space: 12 }) {
      Column() {
        Text(item.name).fontSize(17).fontWeight(FontWeight.Medium).fontColor('#e0e0e0').maxLines(1)
        Row({ space: 6 }) {
          Text(item.author).fontSize(13).fontColor('#888').maxLines(1).layoutWeight(1)
          if (item.sourceCount > 1) {
            Text(`${item.sourceCount}源`).fontSize(11).fontColor('#64b5f6')
          }
        }
        if (item.lastChapter) {
          Text(item.lastChapter).fontSize(12).fontColor('#666').maxLines(1)
        }
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)
    }
    .width('100%').padding(14)
    .backgroundColor('#121212')
    .onClick(() => { this.openSearchResult(item); })
  }

  private async doSearch(): Promise<void> {
    if (!this.keyword) return;
    const localMatch = this.bookshelf.filter((b: BookshelfItem) =>
      b.bookName.includes(this.keyword) || b.author.includes(this.keyword)
    );
    const localResults: SearchResult[] = localMatch.map((b: BookshelfItem): SearchResult => {
      return {
        name: b.bookName, author: b.author, bookUrl: b.bookUrls[b.activeSourceUrl] || '',
        coverUrl: b.coverUrl, lastChapter: b.lastChapterName,
        sourceCount: b.sourceUrls.length, isLocal: b.activeSourceUrl === 'local',
      };
    });

    if (this.sources.length === 0) {
      this.searchResults = localResults;
      return;
    }
    this.searching = true;
    this.searchResults = [];
    this.searchProgress = `搜索中... 0/${this.sources.length}`;
    this.resultSourceMap.clear();

    // Batch search: 10 concurrent max, merge results after each batch
    const bookMap = new Map<string, SearchResult>();
    const BATCH_SIZE = 10;
    const allItems: BookItem[] = [];

    const searchOne = async (source: BookSource): Promise<BookItem[]> => {
      try {
        const timeout = new Promise<BookItem[]>((resolve) => setTimeout(() => resolve([]), 5000));
        const items = await Promise.race([
          this.engine.search(source.code, this.keyword, 1),
          timeout,
        ]);
        for (const item of items) {
          const info: SourceInfo = { code: source.code, name: source.name };
          this.resultSourceMap.set(item.bookUrl, info);
        }
        return items;
      } catch { return []; }
    };

    // Process in batches of 10
    for (let i = 0; i < this.sources.length; i += BATCH_SIZE) {
      const batch = this.sources.slice(i, i + BATCH_SIZE);
      const batchResults = await Promise.all(batch.map(s => searchOne(s)));
      for (const items of batchResults) {
        for (const item of items) {
          const key = BookshelfManager.makeBookKey(item.name, item.author);
          const existing = bookMap.get(key);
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
      }
      // Update progress after each batch
      const searchedCount = Math.min(i + BATCH_SIZE, this.sources.length);
      this.searchProgress = `搜索中... ${searchedCount}/${this.sources.length}`;

      // Update results after each batch — @State reassignment triggers re-render
      const remoteResults = Array.from(bookMap.values());
      const remoteSorted = sortResults(remoteResults, this.keyword);
      this.searchResults = [...localResults, ...remoteSorted];
    }

    this.searchProgress = '搜索完成';
    this.searching = false;
  }

  private openSearchResult(item: SearchResult): void {
    const cached = this.resultSourceMap.get(item.bookUrl);
    const sourceUrl = cached ? this.srcMgr.getAllSources().find(s => s.code === cached.code)?.url || '' : '';
    BookshelfManager.getInstance().addBook(item.name, item.author, sourceUrl, item.bookUrl, item.coverUrl);
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();

    // Auto-associate all sources that returned this book — so loadChapters has fallbacks
    const bookKey = BookshelfManager.makeBookKey(item.name, item.author);
    this.resultSourceMap.forEach((info: SourceInfo, url: string) => {
      if (url === item.bookUrl) return; // already added
      // Check if this source also returned the same book name
      const srcUrl = this.srcMgr.getAllSources().find(s => s.code === info.code)?.url || '';
      if (srcUrl && srcUrl !== sourceUrl) {
        BookshelfManager.getInstance().addBook(item.name, item.author, srcUrl, url, item.coverUrl);
        hilog.info(0x9901, 'BookshelfView', 'Auto-associated source: %s for book: %s', srcUrl, item.name);
      }
    });

    const sourceCode = cached ? cached.code : this.sources[0]?.code || '';
    const params: Record<string, Object> = {
      'bookUrl': item.bookUrl, 'bookName': item.name, 'author': item.author,
      'bookKey': bookKey,
      'sourceCode': sourceCode, 'lastChapterIndex': 0, 'lastChapterName': '',
      'lastChunkIndex': 0, 'autoOpenReader': true, 'startPage': 0,
    };
    router.pushUrl({ url: 'pages/ChapterListPage', params: params });
  }

  private openBookshelfItem(item: BookshelfItem): void {
    const isLocal = item.activeSourceUrl === 'local';
    const bookUrl = isLocal ? (item.bookUrls['local'] || item.bookKey) : BookshelfManager.getInstance().getBookUrl(item.bookKey, item.activeSourceUrl);
    const sourceCode = isLocal ? 'local' : this.srcMgr.getSourceCode(item.activeSourceUrl);
    const params: Record<string, Object> = {
      'bookUrl': bookUrl, 'bookName': item.bookName, 'author': item.author,
      'bookKey': item.bookKey,
      'sourceCode': sourceCode, 'lastChapterIndex': item.lastChapterIndex,
      'lastChapterName': item.lastChapterName, 'lastChunkIndex': item.lastChunkIndex,
      'autoOpenReader': true, 'startPage': item.lastPageIndex || 0,
    };
    router.pushUrl({ url: 'pages/ChapterListPage', params: params });
  }
}
