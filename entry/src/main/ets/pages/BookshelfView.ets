import { router, window } from '@kit.ArkUI';
import { BookSourceEngine, BookSource } from '../common/BookSourceEngine';
import { BookSourceManager } from '../common/BookSourceManager';
import { BookshelfManager, BookshelfItem } from '../common/BookshelfManager';
import { SearchResult } from '../common/SearchSort';
import { showAlert } from '../common/AlertDialogHelper';
import { BookshelfNavHelper, SourceInfo } from '../common/BookshelfNavHelper';
import { shouldSearchButtonBeEnabled, getNoSourceHint } from '../common/UiVisibility';
import { SearchResultsList } from './components/SearchResultsList';
import { inputMethod } from '@kit.IMEKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { pickLocalFile, doSearch } from './BookshelfActions';
import { BACK_BUTTON_TEXT, BACK_BUTTON_SIZE, BUTTON_RADIUS, TOP_BAR_PADDING_H,
  TOP_BAR_BUTTON_HEIGHT, SEARCH_BUTTON_WIDTH, MORE_BUTTON_WIDTH,
  EMPTY_STATE_FONT_SIZE, EMPTY_STATE_SUB_FONT_SIZE, STATUS_LINE_FONT_SIZE,
  TITLE_FONT_SIZE, META_FONT_SIZE, SUBTITLE_FONT_SIZE,
  ICON_BUTTON_FONT_SIZE, TEXT_ON_BUTTON, HINT_SMALL_FONT_SIZE,
  CARD_RADIUS_LARGE, CARD_MARGIN_H, CARD_PADDING_H, CARD_SPACING,
  GROUP_RADIUS, PAGE_PADDING, BUTTON_FONT_SIZE, SEARCH_HINT_FONT_SIZE } from '../common/StyleSpec';

const TAG = 'BookshelfView';

@Component
export struct BookshelfView {
  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @StorageLink('bookshelfHasSearch') @Watch('onSearchOverlayChanged') hasSearchOverlay: boolean = false;
  @State keyword: string = ''; @State searching: boolean = false;
  @State sources: BookSource[] = []; @State bookshelf: BookshelfItem[] = [];
  @State showMoreActions: boolean = false; @State searchResults: SearchResult[] = [];
  @State searchProgress: string = ''; @State statusBarInset: number = 36;
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private srcMgr: BookSourceManager = BookSourceManager.getInstance();
  private resultSourceMap: Map<string, SourceInfo> = new Map();
  private searchRefreshTimer: number = 0;

  onRefresh(): void {
    this.sources = this.srcMgr.getSources();
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();
  }

  aboutToDisappear(): void {
    if (this.searchRefreshTimer) { clearTimeout(this.searchRefreshTimer); this.searchRefreshTimer = 0; }
  }

  async aboutToAppear() {
    this.sources = this.srcMgr.getSources();
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();
    try {
      const mainWin = await window.getLastWindow(getContext(this));
      this.statusBarInset = px2vp(mainWin.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height);
    } catch (e) { this.statusBarInset = 36; }
  }

  onPageShow(): void {
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();
  }

  onSearchOverlayChanged(): void {
    if (!this.hasSearchOverlay && this.searchResults.length > 0) {
      this.searchResults = [];
      this.searching = false;
    }
  }

  onBackPress(): boolean {
    if (this.searchResults.length > 0) {
      this.searchResults = []; this.keyword = ''; this.hasSearchOverlay = false; return true;
    }
    if (this.showMoreActions) { this.showMoreActions = false; return true; }
    return false;
  }

  private async doSearchAction(): Promise<void> {
    doSearch(
      this.keyword,
      this.bookshelf,
      this.sources,
      this.resultSourceMap,
      (r: SearchResult[]): void => { this.searchResults = r; },
      (s: boolean): void => { this.searching = s; },
      (p: string): void => { this.searchProgress = p; },
      (o: boolean): void => { this.hasSearchOverlay = o; },
      (): number => this.searchRefreshTimer,
      (id: number): void => { this.searchRefreshTimer = id; },
      this.engine,
    );
  }

  private async pickLocalFileAction(): Promise<void> {
    pickLocalFile((): void => { this.bookshelf = BookshelfManager.getInstance().getBookshelf(); });
  }

  private openSearchResult(item: SearchResult): void {
    BookshelfNavHelper.openSearchResult(item, this.resultSourceMap, this.sources, () => {
      this.bookshelf = BookshelfManager.getInstance().getBookshelf();
    });
  }

  private openBookshelfItem(item: BookshelfItem): void {
    const isLocal = item.activeSourceUrl === 'local';
    const bookUrl = isLocal ? (item.bookUrls['local'] || item.bookKey) : BookshelfManager.getInstance().getBookUrl(item.bookKey, item.activeSourceUrl);
    const sourceCode = isLocal ? 'local' : this.srcMgr.getSourceCode(item.activeSourceUrl);
    router.pushUrl({ url: 'pages/ReaderPage', params: BookshelfNavHelper.buildReaderParams(bookUrl, item.bookName, item.bookKey, sourceCode, item.lastChapterIndex, item.lastChapterName, item.lastChunkIndex, item.lastPageIndex || 0) });
  }

  build() {
    Column() {
      Row({ space: TOP_BAR_PADDING_H }) {
        if (this.searchResults.length > 0) {
          Button(BACK_BUTTON_TEXT, { type: ButtonType.Normal })
            .width(BACK_BUTTON_SIZE).height(BACK_BUTTON_SIZE)
            .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_primary')).borderRadius(BUTTON_RADIUS)
            .onClick(() => { this.searchResults = []; this.keyword = ''; })
        }
        TextInput({ placeholder: '搜索书名或作者', text: this.keyword })
          .layoutWeight(1).height(TOP_BAR_BUTTON_HEIGHT)
          .backgroundColor($r('app.color.bg_button'))
          .borderRadius(BUTTON_RADIUS)
          .fontColor($r('app.color.text_primary'))
          .fontSize(SEARCH_HINT_FONT_SIZE)
          .placeholderColor($r('app.color.text_hint'))
          .placeholderFont({ size: SEARCH_HINT_FONT_SIZE })
          .onChange((v: string) => {
            this.keyword = v;
            if (v.trim().length === 0) {
              this.searchResults = []; this.hasSearchOverlay = false; return;
            }
            const localMatch = this.bookshelf.filter((b: BookshelfItem) =>
              b.bookName.includes(v) || b.author.includes(v) || v.includes(b.bookName)
            );
            if (localMatch.length > 0) {
              this.searchResults = localMatch.map((b: BookshelfItem): SearchResult => {
                return { name: b.bookName, author: b.author, bookUrl: b.bookUrls[b.activeSourceUrl] || '',
                  coverUrl: b.coverUrl, lastChapter: b.lastChapterName,
                  sourceCount: b.sourceUrls.length, isLocal: b.activeSourceUrl === 'local' };
              });
              this.hasSearchOverlay = true;
            } else { this.searchResults = []; this.hasSearchOverlay = false; }
          })
          .onSubmit(() => { this.doSearchAction(); })
        Button('搜索', { type: ButtonType.Normal })
          .width(SEARCH_BUTTON_WIDTH).height(TOP_BAR_BUTTON_HEIGHT)
          .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
          .enabled(shouldSearchButtonBeEnabled(this.searching, this.sources.length))
          .onClick(() => {
            inputMethod.getController().stopInputSession().catch((e: Error) => {
              hilog.error(0x9901, TAG, 'stopInputSession failed: %s', (e as Error).message);
            });
            const hint = getNoSourceHint(this.sources.length);
            if (hint) { showAlert('提示', hint, '知道了', () => {}); return; }
            this.doSearchAction();
          })
        Button('⋮', { type: ButtonType.Normal })
          .width(MORE_BUTTON_WIDTH).height(TOP_BAR_BUTTON_HEIGHT).fontSize(ICON_BUTTON_FONT_SIZE)
          .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
          .onClick(() => { this.showMoreActions = !this.showMoreActions; })
      }
      .width('100%').padding(PAGE_PADDING)

      if (this.showMoreActions) {
        Row({ space: TOP_BAR_PADDING_H }) {
          Button('导入本地', { type: ButtonType.Normal })
            .height(32)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
            .onClick(() => { this.showMoreActions = false; this.pickLocalFileAction(); })
        }
        .width('100%').padding({ left: TOP_BAR_PADDING_H, right: TOP_BAR_PADDING_H, bottom: 4 })
      }

      if (!this.hasSearchOverlay) {
        if (this.searching && this.searchProgress) {
          Text(this.searchProgress)
            .width('100%').fontSize(STATUS_LINE_FONT_SIZE).fontColor($r('app.color.accent_blue'))
            .padding({ left: 12, top: 4, bottom: 4 })
        } else {
          Text(`${this.bookshelf.length}本书 · ${this.sources.length}个书源 · 长按删除`)
            .width('100%').fontSize(STATUS_LINE_FONT_SIZE).fontColor($r('app.color.text_secondary'))
            .padding({ left: 12, top: 4, bottom: 4 })
        }
      }

      if (this.hasSearchOverlay) {
        SearchResultsList({
          results: this.searchResults, progress: this.searchProgress,
          searching: this.searching, onSelect: (item: SearchResult) => this.openSearchResult(item)
        })
      } else if (this.bookshelf.length > 0) {
        Column() {
          List({ space: CARD_SPACING }) {
            ForEach(this.bookshelf, (item: BookshelfItem) => {
              ListItem() {
                Row({ space: 12 }) {
                  Column() {
                    Text(item.bookName).fontSize(TITLE_FONT_SIZE).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(1)
                    Row({ space: 6 }) {
                      Text(item.author).fontSize(SUBTITLE_FONT_SIZE).fontColor($r('app.color.text_secondary')).maxLines(1).layoutWeight(1)
                      if (item.sourceUrls.length > 1) {
                        Text(`${item.sourceUrls.length}源`).fontSize(META_FONT_SIZE).fontColor($r('app.color.text_secondary'))
                      }
                    }
                    if (item.lastChapterName) {
                      Text('读到: ' + item.lastChapterName).fontSize(HINT_SMALL_FONT_SIZE).fontColor($r('app.color.text_hint')).maxLines(1)
                    }
                  }
                  .alignItems(HorizontalAlign.Start).layoutWeight(1)
                }
                .width('100%').height(72).padding({ left: CARD_PADDING_H, right: CARD_PADDING_H })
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
            }, (item: BookshelfItem) => item.bookKey)
          }
          .width('100%').layoutWeight(1)
        }
        .width('100%').layoutWeight(1)
        .padding({ left: CARD_MARGIN_H, right: CARD_MARGIN_H })
        .backgroundColor($r('app.color.bg_card'))
        .borderRadius(GROUP_RADIUS)
        .clip(true)
      } else if (!this.searching) {
        Column({ space: 12 }) {
          Text('📚')
            .fontSize(48)
          Text('暂无书籍').fontSize(EMPTY_STATE_FONT_SIZE).fontColor($r('app.color.text_secondary'))
          Text('搜索小说名称或导入本地书籍开始阅读').fontSize(EMPTY_STATE_SUB_FONT_SIZE).fontColor($r('app.color.text_hint'))
          Button('搜索小说', { type: ButtonType.Normal })
            .height(40).fontSize(BUTTON_FONT_SIZE)
            .backgroundColor($r('app.color.accent_blue')).fontColor(TEXT_ON_BUTTON)
            .borderRadius(CARD_RADIUS_LARGE).padding({ left: 32, right: 32 })
            .margin({ top: 8 })
            .onClick(() => { inputMethod.getController().stopInputSession().catch((e: Error) => {
              hilog.error(0x9901, TAG, 'stopInputSession failed: %s', (e as Error).message);
            }); this.doSearchAction(); })
        }
        .width('100%').justifyContent(FlexAlign.Center).alignItems(HorizontalAlign.Center)
        .padding({ top: 40, bottom: 40 })
        .margin({ top: 24 })
      }

      if (this.searching) {
        Column({ space: 4 }) {
          LoadingProgress().width(28).height(28)
          if (this.searchProgress) {
            Text(this.searchProgress).fontSize(HINT_SMALL_FONT_SIZE).fontColor($r('app.color.text_secondary'))
          }
        }
        .width('100%').margin({ bottom: 12 })
      }
    }
    .width('100%').height('100%').backgroundColor($r('app.color.bg_main'))
  }
}
