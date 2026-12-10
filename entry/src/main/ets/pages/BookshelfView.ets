import { router, window } from '@kit.ArkUI';
import { BookSource } from '@audiobook/source-core';
import { BookSourceManager } from '../common/source/BookSourceManager';
import { BookshelfManager, BookshelfItem } from '../common/bookshelf/BookshelfManager';
import { SearchResult, SourceInfo } from '@audiobook/source-core';
import { LazyArray } from '../common/ui/LazyArray';
import { showAlert } from '../common/ui/AlertDialogHelper';
import { BookshelfNavHelper } from '../common/bookshelf/BookshelfNavHelper';
import { shouldSearchButtonBeEnabled, getNoSourceHint } from '../common/ui/UiVisibility';
import { SearchResultsList } from './components/SearchResultsList';
import { inputMethod } from '@kit.IMEKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger, ThemeColors } from '@audiobook/shared-infra';
import { pickLocalFile } from '../common/bookshelf/LocalBookImportController';
import { doSearch, SearchSession } from '../common/search/SearchService';
import { SearchResultStore } from '../common/search/SearchResultStore';
import { BACK_BUTTON_TEXT, BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS, SEARCH_UNIFORM_HEIGHT, SEARCH_UNIFORM_RADIUS, TOP_BAR_PADDING_H, SEARCH_BUTTON_WIDTH, MORE_BUTTON_WIDTH, EMPTY_STATE_FONT_SIZE, EMPTY_STATE_SUB_FONT_SIZE, STATUS_LINE_FONT_SIZE, TITLE_FONT_SIZE, META_FONT_SIZE, SUBTITLE_FONT_SIZE, ICON_BUTTON_FONT_SIZE, HINT_SMALL_FONT_SIZE, PAGE_PADDING, BUTTON_FONT_SIZE, SEARCH_HINT_FONT_SIZE } from '../common/ui/StyleSpec';

const TAG = 'BookshelfView';

@Component
export struct BookshelfView {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @StorageLink('bookshelfHasSearch') @Watch('onSearchOverlayChanged') hasSearchOverlay: boolean = false;
  @State keyword: string = ''; @State searching: boolean = false;
  /** 最近搜索词（与结果缓存同一份老化，最多 MAX_KEYWORDS 个） */
  @State searchHistory: string[] = [];
  @State sources: BookSource[] = []; @State bookshelf: BookshelfItem[] = [];
  /** 书架列表：书多时同样走 LazyForEach */
  private shelfDs: LazyArray<BookshelfItem> = new LazyArray<BookshelfItem>();
  @State showMoreActions: boolean = false; @State searchResults: SearchResult[] = [];
  @State searchProgress: string = ''; @State statusBarInset: number = 36;
  /** 上次真正搜过的关键词：同词再点搜索 = 强制重搜（否则直接用缓存结果） */
  private lastSearchKeyword: string = '';
  private srcMgr: BookSourceManager = BookSourceManager.getInstance();
  private resultSourceMap: Map<string, SourceInfo> = new Map();
  private searchRefreshTimer: number = 0;

  onRefresh(): void {
    this.sources = this.srcMgr.getSources();
    this.refreshShelf();
  }

  aboutToDisappear(): void {
    this.cancelSearch();
  }

  async aboutToAppear() {
    this.sources = this.srcMgr.getSources();
    this.refreshShelf();
    this.refreshSearchHistory();
    try {
      const mainWin = await window.getLastWindow(getContext(this));
      this.statusBarInset = px2vp(mainWin.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height);
    } catch (e) { this.statusBarInset = 36; }
  }

  onPageShow(): void {
    this.refreshShelf();
    this.refreshSearchHistory();
  }

  /** 重新读书架并同步 LazyForEach 数据源（@State 赋值不会自动通知 IDataSource） */
  private refreshShelf(): void {
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();
    this.shelfDs.reset(this.bookshelf);
  }

  onSearchOverlayChanged(): void {
    if (!this.hasSearchOverlay) {
      this.cancelSearch(); // 离开搜索界面：后台搜索线程立即中断
      if (this.searchResults.length > 0) { this.searchResults = []; }
      this.searching = false;
      this.searchProgress = '';
    }
  }

  onBackPress(): boolean {
    if (this.hasSearchOverlay) {
      this.cancelSearch();
      this.searchResults = []; this.keyword = ''; this.hasSearchOverlay = false;
      this.searching = false; this.searchProgress = '';
      return true;
    }
    if (this.showMoreActions) { this.showMoreActions = false; return true; }
    return false;
  }

  /** 当前搜索会话：新搜索/离开界面时把旧会话置 cancelled，worker 下一源即退出 */
  private searchSession: SearchSession = new SearchSession();

  private stopSearchTimer(): void {
    if (this.searchRefreshTimer) {
      // doSearch 用 setInterval 起刷新，必须用 clearInterval 配平；clearTimeout 不会取消 interval
      clearInterval(this.searchRefreshTimer);
      this.searchRefreshTimer = 0;
    }
  }

  private cancelSearch(): void {
    this.stopSearchTimer();
    if (!this.searchSession.cancelled) {
      this.searchSession.cancelled = true;
      FileLogger.getInstance().log('BookshelfView', '[search] cancelled (leave search UI)');
    }
  }

  private async doSearchAction(): Promise<void> {
    const kw: string = this.keyword.trim();
    if (kw.length === 0) { return; }
    // 新搜索：先取消上一次（防两个会话并发刷同一列表）
    this.cancelSearch();
    const session = new SearchSession();
    this.searchSession = session;
    const force: boolean = kw === this.lastSearchKeyword;
    this.lastSearchKeyword = kw;
    await doSearch(
      kw,
      this.sources,
      this.resultSourceMap,
      (r: SearchResult[]): void => { this.searchResults = r; },
      (s: boolean): void => { this.searching = s; },
      (p: string): void => { this.searchProgress = p; },
      (o: boolean): void => { this.hasSearchOverlay = o; },
      (): number => this.searchRefreshTimer,
      (id: number): void => { this.searchRefreshTimer = id; },
      session,
      (): boolean => this.searchSession === session,
      force,
    );
    this.refreshSearchHistory();
  }

  private refreshSearchHistory(): void {
    this.searchHistory = SearchResultStore.getInstance().history();
  }

  /** 从历史词进入：允许走缓存；只有点搜索按钮/回车才强制重搜 */
  private searchFromHistory(kw: string): void {
    this.keyword = kw;
    this.lastSearchKeyword = '';
    this.doSearchAction();
  }

  private clearSearchHistory(): void {
    showAlert('清除搜索历史', '历史搜索词和对应的搜索结果缓存会一起清除。', '清除', () => {
      SearchResultStore.getInstance().clear();
      this.searchHistory = [];
      this.cancelSearch();
      this.searchResults = [];
      this.searchProgress = '';
      this.searching = false;
      this.keyword = '';
      this.lastSearchKeyword = '';
      this.hasSearchOverlay = false;
      this.resultSourceMap.clear();
    }, '取消', true);
  }

  private async pickLocalFileAction(): Promise<void> {
    pickLocalFile((): void => { this.refreshShelf(); });
  }

  private openSearchResult(item: SearchResult): void {
    BookshelfNavHelper.openSearchResult(item, this.resultSourceMap, this.sources, () => {
      this.refreshShelf();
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
      // 搜索栏：搜索框+搜索按钮+更多按钮，统一圆角20高度48
      Row({ space: TOP_BAR_PADDING_H }) {
        if (this.hasSearchOverlay) {
          Button(BACK_BUTTON_TEXT, { type: ButtonType.Normal })
            .width(BTN_UNIFORM_HEIGHT).height(BTN_UNIFORM_HEIGHT)
            .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textPrimary).borderRadius(BTN_UNIFORM_RADIUS)
            .onClick(() => { this.searchResults = []; this.keyword = ''; this.hasSearchOverlay = false; this.refreshSearchHistory(); })
        }
        TextInput({ placeholder: '搜索书名或作者', text: this.keyword })
          .layoutWeight(1).height(SEARCH_UNIFORM_HEIGHT)
          .backgroundColor(this.themeColors.bgButton)
          .borderRadius(SEARCH_UNIFORM_RADIUS)
          .fontColor(this.themeColors.textPrimary)
          .fontSize(SEARCH_HINT_FONT_SIZE)
          .placeholderColor(this.themeColors.textHint)
          .placeholderFont({ size: SEARCH_HINT_FONT_SIZE })
          .onChange((v: string) => {
            this.keyword = v;
            if (v.trim().length === 0) {
              this.searchResults = []; this.hasSearchOverlay = false; this.refreshSearchHistory(); return;
            }
            const localMatch = this.bookshelf.filter((b: BookshelfItem) =>
              b.bookName.includes(v) || b.author.includes(v) || v.includes(b.bookName)
            );
            if (localMatch.length > 0) {
              this.searchResults = localMatch.map((b: BookshelfItem): SearchResult => {
                return { name: b.bookName, author: b.author, bookUrl: b.bookUrls[b.activeSourceUrl] || '',
                  coverUrl: b.coverUrl, lastChapter: b.lastChapterName,
                  sourceCount: b.sourceUrls.length, isLocal: b.activeSourceUrl === 'local', chapterCount: -1 };
              });
              this.hasSearchOverlay = true;
            } else { this.searchResults = []; this.hasSearchOverlay = false; }
          })
          .onSubmit(() => { this.doSearchAction(); })
        Button('搜索', { type: ButtonType.Normal })
          .width(SEARCH_BUTTON_WIDTH).height(BTN_UNIFORM_HEIGHT)
          .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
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
          .width(MORE_BUTTON_WIDTH).height(BTN_UNIFORM_HEIGHT).fontSize(ICON_BUTTON_FONT_SIZE)
          .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
          .onClick(() => { this.showMoreActions = !this.showMoreActions; })
      }
      .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 4, bottom: 4 })

      if (this.showMoreActions) {
        Row({ space: TOP_BAR_PADDING_H }) {
          Button('导入本地', { type: ButtonType.Normal })
            .height(BTN_UNIFORM_HEIGHT)
            .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
            .onClick(() => { this.showMoreActions = false; this.pickLocalFileAction(); })
        }
        .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, bottom: 4 })
      }

      if (this.keyword.trim().length === 0 && !this.hasSearchOverlay && this.searchHistory.length > 0) {
        Column({ space: 4 }) {
          Row() {
            Text('最近搜索')
              .fontSize(HINT_SMALL_FONT_SIZE).fontColor(this.themeColors.textSecondary)
            Blank()
            Button('清除历史', { type: ButtonType.Normal })
              .height(28).fontSize(HINT_SMALL_FONT_SIZE)
              .backgroundColor(Color.Transparent).fontColor(this.themeColors.accent)
              .onClick(() => { this.clearSearchHistory(); })
          }.width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.searchHistory, (kw: string) => {
              Button(kw, { type: ButtonType.Normal })
                .height(30).fontSize(HINT_SMALL_FONT_SIZE)
                .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textPrimary)
                .borderRadius(15).margin({ right: 8, bottom: 6 }).padding({ left: 12, right: 12 })
                .onClick(() => { this.searchFromHistory(kw); })
            }, (kw: string) => kw)
          }.width('100%')
        }
        .width('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 2, bottom: 4 })
      }

      if (!this.hasSearchOverlay) {
        if (this.searching && this.searchProgress) {
          Text(this.searchProgress)
            .width('100%').fontSize(STATUS_LINE_FONT_SIZE).fontColor(this.themeColors.accent)
            .padding({ left: PAGE_PADDING, top: 4, bottom: 4 })
        } else {
          Text(`${this.bookshelf.length}本书 · ${this.sources.length}个书源 · 长按删除`)
            .width('100%').fontSize(STATUS_LINE_FONT_SIZE).fontColor(this.themeColors.textSecondary)
            .padding({ left: PAGE_PADDING, top: 4, bottom: 4 })
        }
      }

      if (this.hasSearchOverlay) {
        SearchResultsList({
          results: this.searchResults, progress: this.searchProgress,
          searching: this.searching, onSelect: (item: SearchResult) => this.openSearchResult(item)
        })
      } else if (this.bookshelf.length > 0) {
        // 书列表：无色块，每行直接在背景上，极淡分割线分隔
        List() {
          LazyForEach(this.shelfDs, (item: BookshelfItem) => {
            ListItem() {
              Row({ space: 12 }) {
                Column() {
                  // 三级文字：书名白色粗→作者中灰→进度暗灰
                  Text(item.bookName).fontSize(TITLE_FONT_SIZE).fontWeight(FontWeight.Medium).fontColor(this.themeColors.textPrimary).maxLines(1)
                  Row({ space: 6 }) {
                    Text(item.author).fontSize(SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textSecondary).maxLines(1).layoutWeight(1)
                    if (item.sourceUrls.length > 1) {
                      Text(`${item.sourceUrls.length}源`).fontSize(META_FONT_SIZE).fontColor(this.themeColors.textSecondary)
                    }
                  }
                  if (item.lastChapterName) {
                    Text('读到: ' + item.lastChapterName).fontSize(HINT_SMALL_FONT_SIZE).fontColor(this.themeColors.textHint).maxLines(1)
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
              }
              .width('100%').height(72).padding({ left: PAGE_PADDING, right: PAGE_PADDING })
              .onClick(() => { this.openBookshelfItem(item); })
              .gesture(
                LongPressGesture().onAction(() => {
                  showAlert('移出书架', `确定将「${item.bookName}」移出书架？`, '移出', () => {
                    BookshelfManager.getInstance().removeBook(item.bookKey);
                    this.refreshShelf();
                  }, '取消', true);
                })
              )
            }
          }, (item: BookshelfItem) => item.bookKey)
        }
        .width('100%').layoutWeight(1)
        .divider({ strokeWidth: 1, color: this.themeColors.divider, startMargin: PAGE_PADDING, endMargin: PAGE_PADDING })
      } else if (!this.searching) {
        // 空状态：居中紧凑，不撑满
        Column({ space: 12 }) {
          Text('📚')
            .fontSize(48)
          Text($r('app.string.empty_bookshelf_title')).fontSize(EMPTY_STATE_FONT_SIZE).fontColor(this.themeColors.textSecondary)
          Text($r('app.string.empty_bookshelf_hint')).fontSize(EMPTY_STATE_SUB_FONT_SIZE).fontColor(this.themeColors.textHint)
          Button('搜索小说', { type: ButtonType.Normal })
            .height(BTN_UNIFORM_HEIGHT).fontSize(BUTTON_FONT_SIZE)
            .backgroundColor(this.themeColors.accent).fontColor(this.themeColors.onButton)
            .borderRadius(BTN_UNIFORM_RADIUS).padding({ left: 32, right: 32 })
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
            Text(this.searchProgress).fontSize(HINT_SMALL_FONT_SIZE).fontColor(this.themeColors.textSecondary)
          }
        }
        .width('100%').margin({ bottom: 12 })
      }
    }
    .width('100%').height('100%').backgroundColor(this.themeColors.bgMain)
  }
}
