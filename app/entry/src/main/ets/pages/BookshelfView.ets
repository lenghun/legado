import { router } from '@kit.ArkUI';
import { BookSourceEngine, BookItem, BookSource } from '../common/BookSourceEngine';
import { BookSourceManager } from '../common/BookSourceManager';
import { BookshelfManager, BookshelfItem } from '../common/BookshelfManager';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'BookshelfView';

interface SourceInfo {
  code: string;
  name: string;
}

@Component
export struct BookshelfView {
  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @State keyword: string = '';
  @State results: BookItem[] = [];
  @State searching: boolean = false;
  @State sources: BookSource[] = [];
  @State bookshelf: BookshelfItem[] = [];
  @State showMoreActions: boolean = false;
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private srcMgr: BookSourceManager = BookSourceManager.getInstance();
  private resultSourceMap: Map<string, SourceInfo> = new Map();

  onRefresh(): void {
    this.sources = this.srcMgr.getSources();
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();
  }

  build() {
    Column() {
      // Search bar
      Row({ space: 8 }) {
        if (this.results.length > 0) {
          Button('←', { type: ButtonType.Normal })
            .width(40).height(40)
            .backgroundColor('#2a2a2a').fontColor('#e0e0e0').borderRadius(8)
            .onClick(() => {
              this.results = [];
              this.keyword = '';
            })
        }
        TextInput({ placeholder: '搜索小说...', text: this.keyword })
          .layoutWeight(1)
          .backgroundColor('#2a2a2a').borderRadius(8).fontColor('#e0e0e0')
          .onChange((v: string) => { this.keyword = v; })
          .onSubmit(() => { this.doSearch(); })
        Button('搜索', { type: ButtonType.Normal })
          .width(60).height(40)
          .backgroundColor('#2a2a2a').fontColor('#ffffff').borderRadius(8)
          .enabled(!this.searching && this.sources.length > 0)
          .onClick(() => { this.doSearch(); })
        Button('⋮', { type: ButtonType.Normal })
          .width(36).height(40).fontSize(18)
          .backgroundColor('#2a2a2a').fontColor('#ffffff').borderRadius(8)
          .onClick(() => { this.showMoreActions = !this.showMoreActions; })
      }
      .width('100%').padding(8)

      // More actions
      if (this.showMoreActions) {
        Row({ space: 8 }) {
          Button('导入本地', { type: ButtonType.Normal })
            .height(32)
            .backgroundColor('#2a2a2a').fontColor('#ffffff').borderRadius(8)
            .onClick(() => {
              this.showMoreActions = false;
              AlertDialog.show({
                title: '导入本地书籍',
                message: '即将支持导入本地 TXT 小说文件\n\n• 自动识别章节\n• 离线阅读\n• 支持TTS朗读',
                primaryButton: { value: '知道了', action: () => {} },
                secondaryButton: { value: '', action: () => {} }
              });
            })
        }
        .width('100%').padding({ left: 8, right: 8, bottom: 4 })
      }

      // Status line — merged, simple
      if (this.results.length === 0) {
        Text(`${this.bookshelf.length}本书 · ${this.sources.length}个书源 · 长按删除`)
          .width('100%').fontSize(12).fontColor('#888')
          .padding({ left: 12, top: 4, bottom: 4 })
      }

      // Bookshelf or search results
      if (this.results.length > 0) {
        // Search results
        List({ space: 1 }) {
          ForEach(this.results, (item: BookItem) => {
            ListItem() {
              Row({ space: 12 }) {
                Column() {
                  Text(item.name).fontSize(17).fontWeight(FontWeight.Medium).fontColor('#e0e0e0').maxLines(1)
                  Text(item.author).fontSize(13).fontColor('#888').maxLines(1)
                  if (item.lastChapter) {
                    Text(item.lastChapter).fontSize(12).fontColor('#666').maxLines(1)
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
              }
              .width('100%').padding(14)
              .backgroundColor('#1e1e1e')
              .onClick(() => { this.openBook(item); })
            }
          })
        }
        .width('100%').layoutWeight(1)
        .divider({ strokeWidth: 0.5, color: '#333', startMargin: 12, endMargin: 12 })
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
              .backgroundColor('#1e1e1e')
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
        .divider({ strokeWidth: 0.5, color: '#333', startMargin: 12, endMargin: 12 })
      } else if (!this.searching) {
        // Empty state — no icon, just text
        Column() {
          Text('暂无书籍').fontSize(15).fontColor('#666')
          Text('搜索小说或导入本地书籍').fontSize(13).fontColor('#555').margin({ top: 4 })
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      }

      if (this.searching) {
        LoadingProgress().width(32).height(32).margin({ bottom: 12 })
      }
    }
    .width('100%').height('100%')
  }

  private async doSearch(): Promise<void> {
    if (!this.keyword) return;
    // First filter local bookshelf
    const localMatch = this.bookshelf.filter((b: BookshelfItem) =>
      b.bookName.includes(this.keyword) || b.author.includes(this.keyword)
    );
    if (this.sources.length === 0) {
      const localResults: BookItem[] = localMatch.map((b: BookshelfItem) => {
        const item: BookItem = {
          name: b.bookName, author: b.author, bookUrl: '', coverUrl: b.coverUrl,
          intro: '', lastChapter: b.lastChapterName, kind: '',
        };
        return item;
      });
      this.results = localResults;
      return;
    }
    this.searching = true;
    this.results = [];
    this.resultSourceMap.clear();

    const searchPromises = this.sources.map(async (source: BookSource) => {
      try {
        const timeout = new Promise<BookItem[]>((resolve) => setTimeout(() => resolve([]), 10000));
        const items = await Promise.race([
          this.engine.search(source.code, this.keyword, 1),
          timeout,
        ]);
        return items.map((item: BookItem) => {
          const info: SourceInfo = { code: source.code, name: source.name };
          this.resultSourceMap.set(item.bookUrl, info);
          return item;
        });
      } catch { return []; }
    });

    try {
      const allResults = await Promise.all(searchPromises);
      const seen = new Set<string>();
      const merged: BookItem[] = [];
      for (const list of allResults) {
        for (const item of list) {
          const key = BookshelfManager.makeBookKey(item.name, item.author);
          if (!seen.has(key)) { seen.add(key); merged.push(item); }
        }
      }
      this.results = merged;
    } catch (e) {
      // ignore
    } finally {
      this.searching = false;
    }
  }

  private openBook(item: BookItem): void {
    const cached = this.resultSourceMap.get(item.bookUrl);
    const sourceUrl = cached ? this.srcMgr.getAllSources().find(s => s.code === cached.code)?.url || '' : '';
    BookshelfManager.getInstance().addBook(item.name, item.author, sourceUrl, item.bookUrl, item.coverUrl);
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();

    const sourceCode = cached ? cached.code : this.sources[0]?.code || '';
    const bookKey = BookshelfManager.makeBookKey(item.name, item.author);
    const params: Record<string, Object> = {
      'bookUrl': item.bookUrl, 'bookName': item.name, 'author': item.author,
      'bookKey': bookKey,
      'sourceCode': sourceCode, 'lastChapterIndex': 0, 'lastChapterName': '',
      'lastChunkIndex': 0, 'autoOpenReader': true, 'startPage': 0,
    };
    router.pushUrl({ url: 'pages/ChapterListPage', params: params });
  }

  private openBookshelfItem(item: BookshelfItem): void {
    const bookUrl = BookshelfManager.getInstance().getBookUrl(item.bookKey, item.activeSourceUrl);
    const sourceCode = this.srcMgr.getSourceCode(item.activeSourceUrl);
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
