import { router, window, display } from '@kit.ArkUI';
import { BookSourceEngine, ChapterItem, BookItem } from '../common/BookSourceEngine';
import { TTSManager, TTSState } from '../common/TTSManager';
import { BookshelfManager, BookshelfItem } from '../common/BookshelfManager';
import { BookSourceManager } from '../common/BookSourceManager';
import { paginate } from '../common/Pagination';
import { ContentCache } from '../common/ContentCache';
import { AVSessionManager } from '../common/AVSessionManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ReaderPage';
const SPEEDS: number[] = [1.0, 1.5, 2.0];

interface PagePara {
  text: string;
  isReading: boolean;
}

interface ReaderParams {
  chapterIndex: number;
  chapterName: string;
  chapterUrl: string;
  bookUrl: string;
  bookName: string;
  bookKey: string;
  sourceCode: string;
  totalChapters: number;
  chapterList: ChapterItem[];
  startChunk: number;
  startPage: number;
}

interface SourceOption {
  url: string;
  name: string;
  isCurrent: boolean;
  isAssociated: boolean;
  status: string; // '', '搜索中...', '已找到', '未找到'
}

@Entry
@Component
struct ReaderPage {
  @State content: string = '';
  @State paragraphs: string[] = [];
  @State currentParagraph: number = -1;
  @State loading: boolean = true;
  @State errorMsg: string = '';
  @State statusMsg: string = '';
  @State isPlaying: boolean = false;
  @State speedIdx: number = 0;
  @State sleepMinutes: number = 0;
  @State sleepRemaining: number = 0;
  @State showControls: boolean = false;
  @State showSwitchPanel: boolean = false;
  @State sourceOptions: SourceOption[] = [];
  @State switchLoading: boolean = false;
  private sleepTimerId: number = -1;
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private tts: TTSManager = TTSManager.getInstance();
  private params: ReaderParams = {} as ReaderParams;
  private currentIdx: number = 0;
  private autoContinue: boolean = false;
  private resumeChunkIndex: number = 0;
  @State isToggling: boolean = false;
  @State currentPage: number = 0;
  @State totalPages: number = 1;
  @State statusBarInset: number = 36; // vp, dynamic from system
  private pageContent: string[] = [];
  private pageParaStart: number[] = []; // starting paragraph index per page
  @State currentPageParas: PagePara[] = []; // current page paragraphs with highlight state
  @State readingParaIdx: number = -1;
  private readonly FONT_SIZE: number = 24;
  private readonly LINE_HEIGHT: number = 42;
  private readonly PADDING_H: number = 12; // left/right padding
  private readonly INDENT_CHARS: number = 2; // \u3000\u3000 = 2 full-width spaces
  private readonly PADDING_TOP: number = 14; // content top padding (beyond statusBarInset)
  private readonly PADDING_BOTTOM: number = 8; // content bottom padding
  private readonly PAGE_INDICATOR_HEIGHT: number = 20; // approximate page indicator area
  private charsPerLine: number = 38; // calculated at runtime
  private linesPerPage: number = 20; // calculated at runtime
  private isSwipping: boolean = false;
  private savedPage: number = 0;

  async aboutToAppear() {
    const args = router.getParams() as ReaderParams;
    if (args) {
      this.params = args;
      this.currentIdx = args.chapterIndex;
      this.resumeChunkIndex = args.startChunk || 0;
      this.savedPage = args.startPage || 0;
      this.calcPageLayout();
      this.loadContent();
    } else {
      this.loading = false;
      this.errorMsg = '参数错误：无法加载章节';
    }
    const savedSpeed = this.tts.getSpeed();
    this.speedIdx = SPEEDS.indexOf(savedSpeed) >= 0 ? SPEEDS.indexOf(savedSpeed) : 0;

    // Get actual status bar height for universal layout
    try {
      const win = await window.getLastWindow(getContext(this));
      const area = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.statusBarInset = px2vp(area.topRect.height);
      this.calcPageLayout(); // recalculate with actual statusBarInset
    } catch (e) {
      hilog.error(0x9901, TAG, 'getWindowAvoidArea failed: %s', (e as Error).message);
    }

    this.tts.onStateChange((state: TTSState) => {
      this.isPlaying = state.isPlaying;
      if (state.isPlaying) {
        // TTS speaks current page only — paragraph index is direct, no offset
        this.readingParaIdx = this.tts.getCurrentParagraphIdx();
        this.applyHighlight();
      } else {
        this.readingParaIdx = -1;
        this.applyHighlight();
      }
    });
    this.tts.onChapterComplete(() => {
      this.handlePageComplete();
    });
    // Register chapter navigation for AVSession notification controls
    AVSessionManager.getInstance().onChapterNavigate(
      () => { this.nextChapter(); },
      () => { this.prevChapter(); }
    );
  }

  private nextChapter(): void {
    if (this.currentIdx < this.params.totalChapters - 1) {
      this.currentIdx++;
      this.loadContent();
    }
  }

  private prevChapter(): void {
    if (this.currentIdx > 0) {
      this.currentIdx--;
      this.loadContent();
    }
  }

  onBackPress(): boolean {
    if (this.showSwitchPanel) {
      this.showSwitchPanel = false;
      return true;
    }
    if (this.showControls) {
      this.showControls = false;
      return true;
    }
    if (this.isPlaying) {
      this.togglePlay();
      return true;
    }
    return false;
  }

  aboutToDisappear() {
    this.stopSleepTimer();
    this.tts.onChapterComplete(() => {});
    this.tts.onStateChange(() => {});
    if (this.params.bookKey && this.params.chapterList && this.params.chapterList.length > 0) {
      const chapterName = this.params.chapterList[this.currentIdx]?.name || '';
      BookshelfManager.getInstance().updatePosition(
        this.params.bookKey, this.currentIdx, chapterName, this.tts.getCurrentChunk()
      );
      // Save current page
      BookshelfManager.getInstance().updatePage(this.params.bookKey, this.currentPage);
    }
    this.tts.pause();
    AVSessionManager.getInstance().setPlaying(false).catch((e: Error) => {
      hilog.error(0x9901, TAG, 'aboutToDisappear setPlaying failed: %s', e.message);
    });
  }

  async loadContent() {
    this.loading = true;
    this.errorMsg = '';
    this.currentParagraph = -1;
    this.tts.pause();
    try {
      const url = this.params.chapterList[this.currentIdx].url;
      let text: string = '';

      // Local book — read from LocalBookManager
      if (this.params.sourceCode === 'local') {
        const localKey = this.params.bookUrl || this.params.bookKey;
        text = LocalBookManager.getInstance().getChapterContent(localKey, this.currentIdx);
      } else {
        // Remote book — cache first, then fetch
        const cache = ContentCache.getInstance();
        text = cache.getChapterContent(url) || '';
        if (!text) {
          text = await this.engine.chapterContent(this.params.sourceCode, url) || '';
          if (text) cache.putChapterContent(url, text);
        }
      }
      this.content = text;
      this.paragraphs = text ? text.split(/\n+/).filter((p: string) => p.trim().length > 0) : [];
      // Prepend chapter title as first paragraph — same format as body text
      const chName = this.params.chapterList[this.currentIdx].name;
      const titleLine = (this.params.sourceCode === 'local' || chName.startsWith('第'))
        ? chName
        : `第${this.currentIdx + 1}章 ${chName}`;
      this.paragraphs.unshift(titleLine);
      this.buildPages();
      this.currentPage = Math.min(this.savedPage, Math.max(0, this.totalPages - 1));
      this.savedPage = 0;
      // Preload adjacent chapters
      this.preloadAdjacent();
      if (this.params.bookKey) {
        BookshelfManager.getInstance().updatePosition(
          this.params.bookKey, this.currentIdx,
          this.params.chapterList[this.currentIdx].name, 0
        );
      }
      // Always update AVSession metadata (even when paused — notification should show current chapter)
      this.updateAVSession();
      if (this.autoContinue && this.content) {
        this.speakCurrentPage();
        this.isPlaying = true;
        AVSessionManager.getInstance().setPlaying(true);
      } else if (this.autoContinue && !this.content) {
        setTimeout(() => { this.handlePageComplete(); }, 0);
      }
    } catch (e) {
      this.errorMsg = '加载失败: ' + (e as Error).message;
      this.autoContinue = false;
    } finally {
      this.loading = false;
    }
  }

  /** TTS finished current page — flip to next page or next chapter */
  private handlePageComplete(): void {
    hilog.info(0x9901, TAG, 'handlePageComplete: page=%d/%d chapter=%d/%d sleep=%d',
      this.currentPage, this.totalPages, this.currentIdx, this.params.totalChapters, this.sleepMinutes);
    if (this.sleepMinutes === -1) {
      this.autoContinue = false;
      this.stopSleepTimer();
      this.tts.pause();
      this.isPlaying = false;
      this.statusMsg = '本节已播完，定时停止';
      return;
    }
    if (this.currentPage < this.totalPages - 1) {
      // Next page in same chapter
      this.currentPage++;
      this.updatePageParas();
      hilog.info(0x9901, TAG, 'Auto-flip to page %d, speaking', this.currentPage);
      this.isPlaying = true;
      this.speakCurrentPage();
    } else if (this.currentIdx < this.params.totalChapters - 1) {
      // Last page — go to next chapter
      hilog.info(0x9901, TAG, 'Chapter complete, loading next');
      this.autoContinue = true;
      this.currentIdx++;
      this.loadContent();
    } else {
      // Last page of last chapter
      this.autoContinue = false;
      this.isPlaying = false;
      this.statusMsg = '本书已读完';
    }
  }

  /** Speak current page text only */
  private speakCurrentPage(): void {
    const pageText = this.pageContent[this.currentPage] || '';
    hilog.info(0x9901, TAG, 'speakCurrentPage: page=%d textLen=%d engineReady=%s',
      this.currentPage, pageText.length, this.tts.isEngineReady());
    if (!pageText) return;
    this.updateAVSession();
    if (this.tts.isEngineReady()) {
      this.tts.speak(pageText);
    } else {
      this.tts.init().then(() => {
        this.tts.speak(pageText);
      }).catch((e: Error) => {
        this.errorMsg = 'TTS初始化失败: ' + e.message;
        this.isPlaying = false;
      });
    }
  }

  /** Calculate exact charsPerLine and linesPerPage from actual screen dimensions */
  private calcPageLayout(): void {
    try {
      const disp = display.getDefaultDisplaySync();
      const screenWidthVp = disp.width / disp.densityPixels;
      const screenHeightVp = disp.height / disp.densityPixels;

      // Available width for text = screen - left/right padding (indent only affects first line of each paragraph)
      const availableWidth = screenWidthVp - this.PADDING_H * 2;
      this.charsPerLine = Math.floor(availableWidth / this.FONT_SIZE);

      // Available height = screen - statusBar - top padding - bottom padding - page indicator
      const availableHeight = screenHeightVp - this.statusBarInset - this.PADDING_TOP - this.PADDING_BOTTOM - this.PAGE_INDICATOR_HEIGHT;
      this.linesPerPage = Math.floor(availableHeight / this.LINE_HEIGHT);

      hilog.info(0x9901, TAG, 'calcPageLayout: screen=%dx%dvp charsPerLine=%d linesPerPage=%d',
        screenWidthVp, screenHeightVp, this.charsPerLine, this.linesPerPage);
    } catch (e) {
      hilog.error(0x9901, TAG, 'calcPageLayout failed: %s', (e as Error).message);
      // Keep default values
    }
  }

  private buildPages(): void {
    const result = paginate(this.paragraphs, this.charsPerLine, this.linesPerPage, this.INDENT_CHARS);
    this.pageContent = result.content;
    this.pageParaStart = result.paraStart;
    this.totalPages = this.pageContent.length;
    this.updatePageParas();
  }

  private updatePageParas(): void {
    const raw = this.pageContent[this.currentPage] || '';
    const paras = raw.split('\n').filter((s: string) => s.length > 0);
    this.currentPageParas = paras.map((p: string): PagePara => {
      return { text: p, isReading: false };
    });
    this.applyHighlight();
  }

  private applyHighlight(): void {
    if (this.readingParaIdx < 0 || this.readingParaIdx >= this.currentPageParas.length) {
      this.currentPageParas = this.currentPageParas.map((p: PagePara): PagePara => {
        return { text: p.text, isReading: false };
      });
      return;
    }
    this.currentPageParas = this.currentPageParas.map((p: PagePara, idx: number): PagePara => {
      return { text: p.text, isReading: idx === this.readingParaIdx };
    });
  }

  private async preloadAdjacent(): Promise<void> {
    // Skip preloading for local books (content is already local)
    if (this.params.sourceCode === 'local') return;
    const cache = ContentCache.getInstance();
    const total = this.params.totalChapters;
    // Preload 5 chapters ahead and 5 behind
    for (let offset = -5; offset <= 5; offset++) {
      if (offset === 0) continue; // current chapter already loaded
      const idx = this.currentIdx + offset;
      if (idx < 0 || idx >= total) continue;
      const url = this.params.chapterList[idx].url;
      if (!cache.getChapterContent(url)) {
        try {
          const text = await this.engine.chapterContent(this.params.sourceCode, url);
          if (text) cache.putChapterContent(url, text);
        } catch (e) { /* ignore preload errors */ }
      }
    }
  }

  private flipLeft(): void {
    if (this.currentPage > 0) {
      this.currentPage--;
      this.updatePageParas();
      if (this.isPlaying) { this.speakCurrentPage(); }
    } else if (this.currentIdx > 0) {
      this.currentIdx--;
      this.autoContinue = false;
      this.loadContent().then(() => {
        this.currentPage = this.totalPages - 1;
        this.updatePageParas();
        if (this.isPlaying) { this.speakCurrentPage(); }
      });
    }
  }

  private flipRight(): void {
    if (this.currentPage < this.totalPages - 1) {
      this.currentPage++;
      this.updatePageParas();
      if (this.isPlaying) { this.speakCurrentPage(); }
    } else if (this.currentIdx < this.params.totalChapters - 1) {
      this.currentIdx++;
      this.autoContinue = false;
      this.loadContent().then(() => {
        this.currentPage = 0;
        this.updatePageParas();
        if (this.isPlaying) { this.speakCurrentPage(); }
      });
    }
  }

  build() {
    Column() {
      if (this.showSwitchPanel) {
        this.SwitchSourcePanel()
      } else {
        this.ReaderContent()
      }
    }
    .width('100%').height('100%').backgroundColor('#000000')
  }

  @Builder ReaderContent() {
    Stack() {
      // Content — always full screen, never affected by controls
      if (this.loading) {
        Column({ space: 8 }) {
          LoadingProgress().width(40).height(40)
          Text('正在加载...').fontSize(14).fontColor('#888')
          Button('返回', { type: ButtonType.Normal })
            .height(36).margin({ top: 8 })
            .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
            .onClick(() => { router.back({ url: 'pages/MainPage' }); })
        }
        .width('100%').height('100%').justifyContent(FlexAlign.Center)
      } else if (this.errorMsg) {
        Column({ space: 8 }) {
          Text(this.errorMsg).fontSize(14).fontColor('#ef5350')
          Button('重试', { type: ButtonType.Normal })
            .height(36)
            .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
            .onClick(() => { this.loadContent(); })
        }
        .width('100%').height('100%').justifyContent(FlexAlign.Center)
      } else {
        // Paged content — per-paragraph Text, current reading paragraph highlighted
        Column() {
          Column() {
            ForEach(this.currentPageParas, (item: PagePara) => {
              Text(item.text)
                .fontSize(24)
                .lineHeight(42)
                .fontColor(item.isReading ? '#64b5f6' : '#e0e0e0')
                .textAlign(TextAlign.Start)
                .width('100%')
            })
          }
          .padding({ left: 12, right: 12, top: this.statusBarInset + 14, bottom: 8 })
          .width('100%')
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          // Page indicator
          if (this.totalPages > 1) {
            Text(`${this.currentPage + 1}/${this.totalPages}`)
              .fontSize(11).fontColor('#555')
              .margin({ bottom: 16 })
          }
        }
        .width('100%').height('100%')
        .alignItems(HorizontalAlign.Start)
        .justifyContent(FlexAlign.Start)
        .onClick(() => {
          if (!this.isSwipping) { this.showControls = !this.showControls; }
        })
        .parallelGesture(
          SwipeGesture({ direction: SwipeDirection.Horizontal })
            .onAction((e: GestureEvent) => {
              this.isSwipping = true;
              this.showControls = false;
              if (Math.abs(e.angle) < 90) {
                this.flipLeft();
              } else {
                this.flipRight();
              }
              setTimeout(() => { this.isSwipping = false; }, 500);
            })
        )
      }

      // Top bar overlay — visible when controls shown OR loading OR error
      if (this.showControls || this.loading || !!this.errorMsg) {
        Column() {
          Row() {
            Button('返回', { type: ButtonType.Normal })
              .height(36)
              .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
              .onClick(() => { router.back({ url: 'pages/MainPage' }); })

            if (!this.loading && !this.errorMsg) {
              Button('目录', { type: ButtonType.Normal })
                .height(36).layoutWeight(1).margin({ left: 8, right: 8 })
                .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
                .onClick(() => { this.openChapterList(); })

              Button('换源', { type: ButtonType.Normal })
                .height(36)
                .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
                .onClick(() => { this.openSwitchPanel(); })
            }
          }
          .width('100%').padding({ left: 8, right: 8, top: this.statusBarInset })

          if (!this.loading && !this.errorMsg) {
            Row() {
              Column() {
                Text(this.params.chapterList?.[this.currentIdx]?.name || '')
                  .fontSize(16).fontWeight(FontWeight.Medium).fontColor('#e0e0e0').maxLines(1)
                Row({ space: 8 }) {
                  Text(this.params.bookName || '')
                    .fontSize(12).fontColor('#666').maxLines(1).layoutWeight(1)
                  Text(`${this.currentIdx + 1}/${this.params.totalChapters}章`)
                  .fontSize(12).fontColor('#666').maxLines(1)
              }
            }
            .alignItems(HorizontalAlign.Start).layoutWeight(1)
            }
            .width('100%').padding({ left: 16, right: 16, top: 4, bottom: 8 })
          }
        }
        .width('100%')
        .backgroundColor('#000000')
        .border({ width: { bottom: 0.5 }, color: '#1A1A1A' })
        .position({ x: 0, y: 0 })
      }

      // Bottom control bar overlay — position:100% = screen bottom (full screen layout)
      if (this.showControls && this.content && !this.loading) {
        Row() {
            if (this.isPlaying) {
              Button(`${SPEEDS[this.speedIdx]}x`, { type: ButtonType.Normal })
                .width(72).height(44)
                .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
                .fontSize(15)
                .onClick(() => { this.cycleSpeed(); })

              Button('暂停', { type: ButtonType.Normal })
                .layoutWeight(1).height(48)
                .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(12)
                .fontSize(18).margin({ left: 8, right: 8 })
                .enabled(!this.isToggling)
                .onClick(() => { this.togglePlay(); })

              if (this.sleepMinutes > 0) {
                Button(`${this.sleepRemaining}min`, { type: ButtonType.Normal })
                  .width(72).height(44)
                  .backgroundColor('#1E1E1E').fontColor('#64b5f6').borderRadius(8)
                  .fontSize(13)
                  .onClick(() => { this.toggleSleepTimer(); })
              } else if (this.sleepMinutes === -1) {
                Button('本节后', { type: ButtonType.Normal })
                  .width(72).height(44)
                  .backgroundColor('#1E1E1E').fontColor('#64b5f6').borderRadius(8)
                  .fontSize(13)
                  .onClick(() => { this.toggleSleepTimer(); })
              } else {
                Button('定时', { type: ButtonType.Normal })
                  .width(72).height(44)
                  .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
                  .onClick(() => { this.toggleSleepTimer(); })
              }
            } else {
              Button('听书', { type: ButtonType.Normal })
                .width('100%').height(48)
                .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(12)
                .fontSize(18)
                .enabled(!this.isToggling)
                .onClick(() => { this.togglePlay(); })
            }
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceEvenly)
          .padding({ top: 8, bottom: 32, left: 16, right: 16 })
          .backgroundColor('#0A0A0A')
          .border({ width: { top: 0.5 }, color: '#1A1A1A' })
          .position({ x: 0, y: '100%' })
          .markAnchor({ x: 0, y: '100%' })
      }

      // Status message overlay
      if (this.statusMsg) {
        Text(this.statusMsg)
          .fontSize(13).fontColor('#888')
          .backgroundColor('#000000')
          .padding({ left: 12, right: 12, top: 4, bottom: 4 })
          .borderRadius(4)
          .position({ x: '50%', y: '100%' })
          .markAnchor({ x: '50%', y: '100%' })
          .offset({ y: -70 })
      }
    }
    .width('100%').height('100%').expandSafeArea()
  }

  @Builder SwitchSourcePanel() {
    Column() {
      // Header
      Row({ space: 8 }) {
        Button('返回', { type: ButtonType.Normal })
          .height(36)
          .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
          .onClick(() => { this.showSwitchPanel = false; })

        Text('换源 - ' + (this.params.bookName || ''))
          .fontSize(16).fontWeight(FontWeight.Medium).fontColor('#e0e0e0')
          .layoutWeight(1).maxLines(1)
      }
      .width('100%').padding(8)

      // Source list
      if (this.switchLoading) {
        Column({ space: 8 }) {
          LoadingProgress().width(40).height(40)
          Text('正在搜索书源...').fontSize(14).fontColor('#888')
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        List({ space: 4 }) {
          ForEach(this.sourceOptions, (opt: SourceOption, idx: number) => {
            ListItem() {
              Row({ space: 12 }) {
                Column() {
                  Text(opt.name)
                    .fontSize(16).fontWeight(FontWeight.Medium)
                    .fontColor(opt.isCurrent ? '#666' : '#e0e0e0').maxLines(1)
                  if (opt.isCurrent) {
                    Text('当前书源').fontSize(11).fontColor('#666')
                  } else if (opt.status) {
                    Text(opt.status).fontSize(11).fontColor(opt.status === '未找到' ? '#ef5350' : '#64b5f6')
                  } else if (!opt.isAssociated) {
                    Text('未关联').fontSize(11).fontColor('#666')
                  } else {
                    Text('已关联').fontSize(11).fontColor('#64b5f6')
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
              }
              .width('100%').padding(12).borderRadius(8)
              .backgroundColor(opt.isCurrent ? '#0A0A0A' : '#121212')
              .opacity(opt.isCurrent || opt.status === '未找到' ? 0.5 : 1.0)
              .onClick(() => {
                if (!opt.isCurrent && opt.status !== '未找到') {
                  this.selectSource(opt, idx);
                }
              })
            }
          })
        }
        .width('100%').layoutWeight(1).padding({ left: 8, right: 8 })
      }
    }
  }

  private openSwitchPanel(): void {
    const bookKey = this.params.bookKey;
    if (!bookKey) {
      this.statusMsg = '无法获取书籍信息';
      return;
    }
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (!item) {
      this.statusMsg = '书架中未找到此书';
      return;
    }
    const srcMgr = BookSourceManager.getInstance();
    const allSources = srcMgr.getSources(); // only enabled && available

    // Build options: current source first, then associated, then unassociated
    const options: SourceOption[] = [];
    // Current source
    const currentSrc = srcMgr.getSource(item.activeSourceUrl);
    if (currentSrc) {
      options.push({
        url: item.activeSourceUrl,
        name: currentSrc.name,
        isCurrent: true,
        isAssociated: true,
        status: '',
      });
    }
    // Other associated sources (only available ones)
    for (const url of item.sourceUrls) {
      if (url === item.activeSourceUrl) continue;
      const s = srcMgr.getSource(url);
      if (s && s.available) {
        options.push({ url: url, name: s.name, isCurrent: false, isAssociated: true, status: '' });
      }
    }
    // Unassociated sources (only available ones)
    for (const s of allSources) {
      if (!item.sourceUrls.includes(s.url)) {
        options.push({ url: s.url, name: s.name, isCurrent: false, isAssociated: false, status: '搜索中...' });
      }
    }

    this.sourceOptions = options.sort((a: SourceOption, b: SourceOption) => {
      // Sort: current source first, then associated/found, then searching, then not found
      if (a.isCurrent) return -1;
      if (b.isCurrent) return 1;
      const aPriority = a.isAssociated || a.status === '已找到' ? 0 : a.status === '搜索中...' ? 1 : 2;
      const bPriority = b.isAssociated || b.status === '已找到' ? 0 : b.status === '搜索中...' ? 1 : 2;
      return aPriority - bPriority;
    });
    this.showSwitchPanel = true;
    // Auto-search all unassociated sources in parallel
    this.autoSearchUnassociated(item, options);
  }

  private async autoSearchUnassociated(item: BookshelfItem, options: SourceOption[]): Promise<void> {
    const srcMgr = BookSourceManager.getInstance();
    const promises = options.map(async (opt: SourceOption, idx: number) => {
      if (opt.isAssociated || opt.isCurrent) return;
      const sourceCode = srcMgr.getSourceCode(opt.url);
      if (!sourceCode) {
        this.updateSourceStatus(idx, '未找到');
        return;
      }
      try {
        const results = await this.engine.search(sourceCode, item.bookName, 1);
        if (results.length === 0) {
          this.updateSourceStatus(idx, '未找到');
          return;
        }
        const match = results.find((b: BookItem) => b.name === item.bookName) || results[0];
        BookshelfManager.getInstance().addBook(item.bookName, item.author, opt.url, match.bookUrl, match.coverUrl);
        this.updateSourceStatus(idx, '已找到', true);
      } catch (e) {
        this.updateSourceStatus(idx, '未找到');
      }
    });
    await Promise.all(promises);
  }

  private updateSourceStatus(idx: number, status: string, isAssociated?: boolean): void {
    this.sourceOptions = this.sourceOptions.map((s: SourceOption, i: number) => {
      if (i === idx) {
        return {
          url: s.url, name: s.name, isCurrent: s.isCurrent,
          isAssociated: isAssociated !== undefined ? isAssociated : s.isAssociated,
          status: status
        };
      }
      return s;
    });
  }

  private async selectSource(opt: SourceOption, idx: number): Promise<void> {
    const bookKey = this.params.bookKey;
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (!item) return;

    // If already associated (found), switch directly
    if (opt.isAssociated) {
      this.switchSource(bookKey, opt.url);
      this.showSwitchPanel = false;
      return;
    }

    // Not associated — manual click triggers search (in case auto-search didn't finish)
    if (opt.status === '搜索中...') return; // already searching
    if (opt.status === '未找到') return; // already searched, not found
    // Status empty or other — search now
    this.updateSourceStatus(idx, '搜索中...');
    const srcMgr = BookSourceManager.getInstance();
    const sourceCode = srcMgr.getSourceCode(opt.url);
    if (!sourceCode) {
      this.updateSourceStatus(idx, '未找到');
      return;
    }
    try {
      const results = await this.engine.search(sourceCode, item.bookName, 1);
      if (results.length === 0) {
        this.updateSourceStatus(idx, '未找到');
        return;
      }
      const match = results.find((b: BookItem) => b.name === item.bookName) || results[0];
      BookshelfManager.getInstance().addBook(item.bookName, item.author, opt.url, match.bookUrl, match.coverUrl);
      this.updateSourceStatus(idx, '已找到', true);
      setTimeout(() => {
        this.switchSource(bookKey, opt.url);
        this.showSwitchPanel = false;
      }, 800);
    } catch (e) {
      this.updateSourceStatus(idx, '未找到');
    }
  }

  private togglePlay() {
    if (this.isToggling) return;
    this.isToggling = true;
    if (this.isPlaying) {
      this.autoContinue = false;
      this.isPlaying = false;
      this.currentParagraph = -1;
      this.readingParaIdx = -1;
      this.tts.pause();
      AVSessionManager.getInstance().setPlaying(false);
    } else {
      this.autoContinue = true;
      this.isPlaying = true;
      this.showControls = false; // Hide controls when starting playback
      this.updateAVSession();
      // TTS reads current page only — simple, no cross-page mapping
      const pageText = this.pageContent[this.currentPage] || this.content;
      if (this.tts.isEngineReady()) {
        if (this.tts.hasContent()) {
          this.tts.resume();
        } else {
          this.tts.speak(pageText);
        }
      } else {
        this.tts.init().then(() => {
          this.tts.speak(pageText);
        }).catch((e: Error) => {
          this.errorMsg = 'TTS初始化失败: ' + e.message;
          this.isPlaying = false;
        });
      }
      AVSessionManager.getInstance().setPlaying(true);
    }
    setTimeout(() => { this.isToggling = false; }, 100);
  }

  private cycleSpeed() {
    this.speedIdx = (this.speedIdx + 1) % SPEEDS.length;
    this.tts.setSpeed(SPEEDS[this.speedIdx]);
  }

  private updateAVSession(): void {
    const chapterName = this.params.chapterList?.[this.currentIdx]?.name || '';
    AVSessionManager.getInstance().setMetadata(this.params.bookName || '听书', chapterName);
  }

  private openChapterList(): void {
    const chapterName = this.params.chapterList?.[this.currentIdx]?.name || '';
    const params: Record<string, Object> = {
      'bookUrl': this.params.bookUrl,
      'bookName': this.params.bookName,
      'author': '',
      'bookKey': this.params.bookKey,
      'sourceCode': this.params.sourceCode,
      'lastChapterIndex': this.currentIdx,
      'lastChapterName': chapterName,
      'lastChunkIndex': this.tts.getCurrentChunk(),
      'autoOpenReader': false,
    };
    router.pushUrl({ url: 'pages/ChapterListPage', params: params });
  }

  private async switchSource(bookKey: string, newSourceUrl: string): Promise<void> {
    BookshelfManager.getInstance().switchSource(bookKey, newSourceUrl);
    const srcMgr = BookSourceManager.getInstance();
    const newSourceCode = srcMgr.getSourceCode(newSourceUrl);
    const newBookUrl = BookshelfManager.getInstance().getBookUrl(bookKey, newSourceUrl);
    this.params.sourceCode = newSourceCode;
    this.params.bookUrl = newBookUrl;
    // Save current position before switching
    const savedChapterIdx = this.currentIdx;
    this.loading = true;
    try {
      const info = await this.engine.bookInfo(newSourceCode, newBookUrl);
      const tocUrl = (info && info.tocUrl) ? info.tocUrl : newBookUrl;
      const list = await this.engine.chapterList(newSourceCode, tocUrl);
      if (list.length > 0) {
        this.params.chapterList = list;
        this.params.totalChapters = list.length;
        // Try to keep the same chapter index, clamp to new list length
        this.currentIdx = Math.min(savedChapterIdx, list.length - 1);
        this.loadContent();
      } else {
        this.loading = false;
        this.statusMsg = '该书源未返回章节';
      }
    } catch (e) {
      this.loading = false;
      this.statusMsg = '换源失败: ' + (e as Error).message;
    }
  }

  private toggleSleepTimer(): void {
    this.stopSleepTimer();
    if (this.sleepMinutes === 0) { this.sleepMinutes = 30; }
    else if (this.sleepMinutes === 30) { this.sleepMinutes = 60; }
    else if (this.sleepMinutes === 60) { this.sleepMinutes = 90; }
    else if (this.sleepMinutes === 90) { this.sleepMinutes = 120; }
    else if (this.sleepMinutes === 120) { this.sleepMinutes = -1; }
    else { this.sleepMinutes = 0; }
    if (this.sleepMinutes > 0) {
      this.sleepRemaining = this.sleepMinutes;
      this.sleepTimerId = setInterval(() => {
        this.sleepRemaining--;
        if (this.sleepRemaining <= 0) {
          this.stopSleepTimer();
          this.autoContinue = false;
    this.tts.pause();
    this.tts.clear();
          this.isPlaying = false;
          this.statusMsg = '定时结束';
        }
      }, 60000) as number;
    }
  }

  private stopSleepTimer(): void {
    if (this.sleepTimerId !== -1) {
      clearInterval(this.sleepTimerId);
      this.sleepTimerId = -1;
    }
    if (this.sleepMinutes !== -1) {
      this.sleepMinutes = 0;
      this.sleepRemaining = 0;
    }
  }
}
