import { router, window, display } from '@kit.ArkUI';
import { BookSourceEngine, ChapterItem } from '../common/BookSourceEngine';
import { TTSManager, TTSState } from '../common/TTSManager';
import { BookshelfManager } from '../common/BookshelfManager';
import { BookSourceManager } from '../common/BookSourceManager';
import { paginate } from '../common/Pagination';
import { sleepTimerNextState, clampChapterIndex } from '../common/ReadingFlow';
import { ContentCache } from '../common/ContentCache';
import { AVSessionManager } from '../common/AVSessionManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { SwitchSourceManager, SourceOption } from '../common/SwitchSourceManager';
import { findChapterByName } from '../common/ChapterMatch';
import { loadChapterListWithFallback, fetchChapterListForSource, preloadAdjacentChapters } from '../common/ChapterListLoader';
import { ProgressBar } from './components/ProgressBar';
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

@Entry
@Component
struct ReaderPage {
  @State content: string = '';
  @State paragraphs: string[] = [];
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
  @State currentIdx: number = 0;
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
  @State isSwipping: boolean = false;
  @State savedPage: number = 0;
  @State listLoading: boolean = false; // chapter list loading (separate from content loading)
  private isAlive: boolean = true; // UX: cancel async work when page disappears

  async aboutToAppear() {
    const args = router.getParams() as ReaderParams;
    hilog.info(0x9901, TAG, '[aboutToAppear] chapterIndex=%d startChunk=%d startPage=%d chapterListLen=%d',
      args?.chapterIndex, args?.startChunk, args?.startPage, args?.chapterList?.length || 0);
    if (args) {
      this.params = args;
      this.currentIdx = args.chapterIndex;
      this.resumeChunkIndex = args.startChunk || 0;
      this.savedPage = args.startPage || 0;
      hilog.info(0x9901, TAG, 'aboutToAppear: savedPage=%d', this.savedPage);
      this.calcPageLayout();
      // UX refactor: if chapterList provided (cache/bookshelf), load content directly.
      // If empty (new search/import), load chapter list async — UI shows immediately with progress bar.
      if (args.chapterList && args.chapterList.length > 0) {
        this.loadContent();
      } else {
        this.loading = false;
        this.loadChapterList();
      }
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

  /** UX: Load chapter list async — called when params.chapterList is empty. Shows progress bar, doesn't block UI. */
  private async loadChapterList(): Promise<void> {
    this.listLoading = true;
    this.errorMsg = '';
    try {
      const r = await loadChapterListWithFallback(this.engine, this.params.sourceCode, this.params.bookUrl, this.params.bookKey);
      if (!this.isAlive) return;
      if (r.ok) {
        this.params.chapterList = r.chapters;
        this.params.totalChapters = r.chapters.length;
        this.params.sourceCode = r.sourceCode;
        this.params.bookUrl = r.bookUrl;
        this.currentIdx = Math.min(this.currentIdx, r.chapters.length - 1);
        this.loadContent();
      } else {
        this.errorMsg = r.error;
      }
    } catch (e) {
      if (!this.isAlive) return;
      this.errorMsg = '章节加载失败: ' + (e as Error).message;
      hilog.error(0x9901, TAG, 'loadChapterList failed: %s', (e as Error).message);
    } finally {
      if (this.isAlive) this.listLoading = false;
    }
  }

  /** UX: Detect chapter change when returning from ChapterListPage (user selected a chapter). */
  onPageShow(): void {
    if (!this.params.bookKey || !this.params.chapterList?.length) return;
    const item = BookshelfManager.getInstance().getItem(this.params.bookKey);
    hilog.info(0x9901, TAG, '[onPageShow] currentIdx=%d item.chapter=%d item.page=%d item.chunk=%d',
      this.currentIdx, item?.lastChapterIndex ?? -1, item?.lastPageIndex ?? -1, item?.lastChunkIndex ?? -1);
    if (item && item.lastChapterIndex !== this.currentIdx && item.lastChapterIndex < this.params.totalChapters) {
      hilog.info(0x9901, TAG, 'onPageShow: chapter changed %d→%d', this.currentIdx, item.lastChapterIndex);
      this.setChapter(item.lastChapterIndex);
      this.savedPage = item.lastPageIndex || 0;
      this.loadContent();
    }
  }

  private setChapter(idx: number): void {
    const clamped = clampChapterIndex(idx, this.params.totalChapters);
    hilog.info(0x9901, TAG, '[setChapter] %d→%d savedPage=0', this.currentIdx, clamped);
    this.currentIdx = clamped;
    this.savedPage = 0;
  }

  private nextChapter(): void {
    if (this.currentIdx < this.params.totalChapters - 1) {
      this.setChapter(this.currentIdx + 1);
      this.loadContent();
    }
  }

  private prevChapter(): void {
    if (this.currentIdx > 0) {
      this.setChapter(this.currentIdx - 1);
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
    this.isAlive = false;
    this.stopSleepTimer();
    this.tts.onChapterComplete(() => {});
    this.tts.onStateChange(() => {});
    if (this.params.bookKey && this.params.chapterList && this.params.chapterList.length > 0) {
      const chapterName = this.params.chapterList[this.currentIdx]?.name || '';
      const chunk = this.tts.getCurrentChunk();
      hilog.info(0x9901, TAG, '[aboutToDisappear] chapter=%d page=%d chunk=%d chapterName=%s → savePosition',
        this.currentIdx, this.currentPage, chunk, chapterName);
      BookshelfManager.getInstance().updatePosition(
        this.params.bookKey, this.currentIdx, chapterName, chunk
      );
      BookshelfManager.getInstance().updatePage(this.params.bookKey, this.currentPage);
      const verify = BookshelfManager.getInstance().getItem(this.params.bookKey);
      hilog.info(0x9901, TAG, '[aboutToDisappear] verify: bookKey=%s chapter=%d page=%d chunk=%d',
        this.params.bookKey, verify?.lastChapterIndex ?? -1, verify?.lastPageIndex ?? -1, verify?.lastChunkIndex ?? -1);
    }
  }

  async loadContent() {
    this.loading = true;
    this.errorMsg = '';
    this.tts.pause();
    this.tts.clear(); // clear old chapter chunks so resume won't replay previous chapter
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
      if (!this.isAlive) return; // UX: cancel if user navigated away during fetch
      // 清理 HTML 标签和实体
      text = text.replace(/<br\s*\/?>/g, '\n').replace(/<p[^>]*>/g, '').replace(/<\/p>/g, '\n')
        .replace(/<[^>]+>/g, '')
        .replace(/&nbsp;/g, ' ').replace(/&ensp;/g, ' ').replace(/&emsp;/g, ' ')
        .replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>')
        .replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&apos;/g, "'")
        .replace(/&#\d+;/g, '').replace(/&#x[0-9a-fA-F]+;/g, '')
        .replace(/\u00a0/g, ' ').replace(/\u2002/g, ' ').replace(/\u2003/g, ' ').replace(/\u2009/g, ' ')
        .replace(/\(第\d+\/\d+页\)/g, '');
      this.content = text;
      this.paragraphs = text ? text.split(/\n+/).filter((p: string) => p.trim().length > 0) : [];
      // Prepend chapter title as first paragraph — same format as body text
      const chName = this.params.chapterList[this.currentIdx].name;
      const titleLine = (this.params.sourceCode === 'local' || chName.startsWith('第'))
        ? chName
        : `第${this.currentIdx + 1}章 ${chName}`;
      this.paragraphs.unshift(titleLine);
      this.buildPages();
      hilog.info(0x9901, TAG, '[loadContent] savedPage=%d totalPages=%d → currentPage=%d',
        this.savedPage, this.totalPages, Math.min(this.savedPage, Math.max(0, this.totalPages - 1)));
      this.setPage(Math.min(this.savedPage, Math.max(0, this.totalPages - 1)));
      this.savedPage = 0;
      // Preload adjacent chapters
      this.preloadAdjacent();
      if (this.params.bookKey) {
        hilog.info(0x9901, TAG, '[loadContent] updatePosition: bookKey=%s chapter=%d page=%d chunk=0(重置)',
          this.params.bookKey, this.currentIdx, this.currentPage);
        BookshelfManager.getInstance().updatePosition(
          this.params.bookKey, this.currentIdx,
          this.params.chapterList[this.currentIdx].name, 0
        );
        // 同步保存页码——确保 loadContent 后位置一致
        BookshelfManager.getInstance().updatePage(this.params.bookKey, this.currentPage);
        hilog.info(0x9901, TAG, '[loadContent] updatePage: page=%d saved', this.currentPage);
      }
      // Always update AVSession metadata (even when paused — notification should show current chapter)
      this.updateAVSession();
      if (this.autoContinue && this.content) {
        this.speakChapter(); // speakChapter 内部已调 setPlaying(true, readChars)
        this.isPlaying = true;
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
    hilog.info(0x9901, TAG, '[handlePageComplete] currentPage=%d totalPages=%d autoContinue=%s',
      this.currentPage, this.totalPages, String(this.autoContinue));
    hilog.info(0x9901, TAG, 'handlePageComplete: page=%d/%d chapter=%d/%d sleep=%d',
      this.currentPage, this.totalPages, this.currentIdx, this.params.totalChapters, this.sleepMinutes);
    if (this.sleepMinutes === -1) {
      this.autoContinue = false;
      this.stopSleepTimer();
      this.tts.pause();
      this.tts.clear();
      this.isPlaying = false;
      this.statusMsg = '本节已播完，定时停止';
      return;
    }
    if (this.currentPage < this.totalPages - 1) {
      // Next page in same chapter
      this.setPage(this.currentPage + 1);
      hilog.info(0x9901, TAG, 'Auto-flip to page %d, speaking', this.currentPage);
      this.isPlaying = true;
      this.speakChapter();
    } else if (this.currentIdx < this.params.totalChapters - 1) {
      // Last page — go to next chapter
      hilog.info(0x9901, TAG, 'Chapter complete, loading next');
      this.autoContinue = true;
      this.setChapter(this.currentIdx + 1);
      this.loadContent();
    } else {
      // Last page of last chapter
      this.autoContinue = false;
      this.isPlaying = false;
      this.statusMsg = '本书已读完';
    }
  }

  /** Speak entire chapter text (all paragraphs including title) — 整章一次性 speak */
  private speakChapter(): void {
    // 逐页 speak：当前页内容交给 TTS
    // 整章 speak 会导致 chunk 过多累积偏差 → 吞字
    // 逐页 speak 每次只有几个 chunk，更可靠
    const pageText = this.pageContent[this.currentPage] || '';
    if (!pageText) return;
    this.updateAVSession();
    // 已读字数 = 当前页之前所有页的字数
    let readChars = 0;
    for (let i = 0; i < this.currentPage; i++) {
      readChars += (this.pageContent[i] || '').replace(/\s/g, '').length;
    }
    hilog.info(0x9901, TAG, '[speakChapter] page=%d textLen=%d engineReady=%s readChars=%d',
      this.currentPage, pageText.length, String(this.tts.isEngineReady()), readChars);
    if (this.tts.isEngineReady()) {
      this.tts.speak(pageText);
      AVSessionManager.getInstance().setPlaying(true, readChars);
    } else {
      this.tts.init().then(() => {
        this.tts.speak(pageText);
      }).catch((e: Error) => {
        hilog.error(0x9901, TAG, '[speakChapter] TTS init failed — 阅读不受影响，仅听书不可用: %s', e.message);
        this.isPlaying = false;
        AVSessionManager.getInstance().setPlaying(false, readChars);
      });
    }
  }

  /** Find which page contains the given global paragraph index. Returns currentPage if not found. */
  private findPageForPara(paraIdx: number): number {
    if (paraIdx < 0 || this.totalPages === 0) return this.currentPage;
    for (let p = this.totalPages - 1; p >= 0; p--) {
      if (this.pageParaStart[p] <= paraIdx) return p;
    }
    return 0;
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
  }

  private setPage(page: number): void {
    const old = this.currentPage;
    const clamped = Math.max(0, Math.min(page, Math.max(0, this.totalPages - 1)));
    this.currentPage = clamped;
    this.updatePageParas();
    hilog.info(0x9901, TAG, '[setPage] %d→%d', old, clamped);
  }

  private updatePageParas(): void {
    const raw = this.pageContent[this.currentPage] || '';
    hilog.info(0x9901, TAG, '[updatePageParas] page=%d/%d contentLen=%d', this.currentPage, this.totalPages, raw.length);
    const paras = raw.split('\n').filter((s: string) => s.length > 0);
    this.currentPageParas = paras.map((p: string): PagePara => {
      return { text: p, isReading: false };
    });
    this.applyHighlight();
  }

  private applyHighlight(): void {
    // 逐页 speak: readingParaIdx 是当前页内局部段落索引（speakChapter 每次从 0 开始）
    const highlightIdx = (this.readingParaIdx >= 0 && this.readingParaIdx < this.currentPageParas.length) ? this.readingParaIdx : -1;
    this.currentPageParas = this.currentPageParas.map((p: PagePara, idx: number): PagePara => {
      return { text: p.text, isReading: idx === highlightIdx };
    });
  }

  private preloadAdjacent(): void {
    preloadAdjacentChapters(this.engine, this.params.sourceCode, this.params.chapterList, this.currentIdx, this.params.totalChapters, this.preloadForward);
  }

  private flipLeft(): void {
    hilog.info(0x9901, TAG, '[flipLeft] currentPage=%d isPlaying=%s', this.currentPage, String(this.isPlaying));
    if (this.currentPage > 0) {
      this.setPage(this.currentPage - 1);
      if (this.isPlaying) { hilog.info(0x9901, TAG, '[flipLeft] page→%d → speakChapter', this.currentPage); this.speakChapter(); }
    } else if (this.currentIdx > 0) {
      this.setChapter(this.currentIdx - 1);
      this.preloadForward = false;
      this.autoContinue = false;
      this.loadContent().then(() => {
         this.setPage(this.totalPages - 1);
         if (this.isPlaying) { this.speakChapter(); }
      }).catch((e: Error) => { this.errorMsg = '加载失败: ' + e.message; });
    }
  }

  private flipRight(): void {
    hilog.info(0x9901, TAG, '[flipRight] currentPage=%d totalPages=%d isPlaying=%s', this.currentPage, this.totalPages, String(this.isPlaying));
    if (this.currentPage < this.totalPages - 1) {
      this.setPage(this.currentPage + 1);
      if (this.isPlaying) { hilog.info(0x9901, TAG, '[flipRight] page→%d → speakChapter', this.currentPage); this.speakChapter(); }
    } else if (this.currentIdx < this.params.totalChapters - 1) {
      this.setChapter(this.currentIdx + 1);
      this.preloadForward = true;
      this.autoContinue = false;
      this.loadContent().then(() => {
         this.setPage(0);
         if (this.isPlaying) { this.speakChapter(); }
      }).catch((e: Error) => { this.errorMsg = '加载失败: ' + e.message; });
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
    .width('100%').height('100%').backgroundColor($r('app.color.bg_main'))
  }

  @Builder ReaderContent() {
    Stack() {
      // UX: top progress bar — 2px overlay, doesn't block UI
      ProgressBar({ active: this.listLoading || this.loading })
      if (this.listLoading) {
        Column() { Text('正在加载目录...').fontSize(14).fontColor($r('app.color.text_secondary')) }
          .width('100%').height('100%').justifyContent(FlexAlign.Center)
      } else if (this.loading && !this.content) {
        Column() { Text('正在加载...').fontSize(14).fontColor($r('app.color.text_secondary')) }
          .width('100%').height('100%').justifyContent(FlexAlign.Center)
      } else if (this.errorMsg) {
        Column({ space: 12 }) {
          Text(this.errorMsg).fontSize(14).fontColor($r('app.color.danger_red')).textAlign(TextAlign.Center)
          Row({ space: 8 }) {
            Button('重试', { type: ButtonType.Normal }).height(36)
              .backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
              .onClick(() => { if (this.params.totalChapters === 0) { this.loadChapterList(); } else { this.loadContent(); } })
            Button('换源', { type: ButtonType.Normal }).height(36)
              .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue')).borderRadius(8)
              .onClick(() => { this.openSwitchPanel(); })
          }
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
                .fontColor(item.isReading ? $r('app.color.accent_blue') : $r('app.color.text_primary'))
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
              .fontSize(12).fontColor('#555')
              .width('100%').textAlign(TextAlign.Center)
              .margin({ bottom: 16 })
          }
        }
        .width('100%').height('100%')
        .alignItems(HorizontalAlign.Start)
        .justifyContent(FlexAlign.Start)
        .onClick(() => { if (!this.isSwipping) { hilog.info(0x9901, TAG, '[onClick] toggle controls'); this.showControls = !this.showControls; } })
        .parallelGesture(
          SwipeGesture({ direction: SwipeDirection.Horizontal })
            .onAction((e: GestureEvent) => {
              hilog.info(0x9901, TAG, '[swipe] angle=%d → flipLeft or flipRight', e.angle);
              this.isSwipping = true; this.showControls = false;
              if (Math.abs(e.angle) < 90) { this.flipLeft(); } else { this.flipRight(); }
              setTimeout(() => { this.isSwipping = false; }, 500);
            })
        )
      }

      // Top bar overlay — visible when controls shown OR loading OR error
      if (this.showControls || this.listLoading || this.loading || !!this.errorMsg) {
        Column() {
          Row() {
            Button('返回', { type: ButtonType.Normal })
              .height(36)
              .backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
              .onClick(() => { router.back({ url: 'pages/MainPage' }); })

            if (!this.listLoading && !this.loading && !this.errorMsg) {
              Button('目录', { type: ButtonType.Normal })
                .height(36).layoutWeight(1).margin({ left: 8, right: 8 })
                .backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
                .onClick(() => { this.openChapterList(); })

              Button('换源', { type: ButtonType.Normal })
                .height(36)
                .backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
                .onClick(() => { this.openSwitchPanel(); })
            }
          }
          .width('100%').padding({ left: 8, right: 8, top: this.statusBarInset })

          if (!this.listLoading && !this.loading && !this.errorMsg) {
            Row() {
              Column() {
                Text(this.params.chapterList?.[this.currentIdx]?.name || '')
                  .fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(1)
                Text(`${this.params.bookName || ''} · ${this.currentIdx + 1}/${this.params.totalChapters}章`)
                  .fontSize(12).fontColor($r('app.color.text_hint')).maxLines(1)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            }
            .width('100%').padding({ left: 16, right: 16, top: 4, bottom: 8 })
          }
        }
        .width('100%')
        .backgroundColor($r('app.color.bg_main'))
        .border({ width: { bottom: 0.5 }, color: $r('app.color.divider') })
        .position({ x: 0, y: 0 })
      }

      // Bottom control bar overlay — position:100% = screen bottom (full screen layout)
      if (this.showControls && this.content && !this.loading) {
        Row() {
            if (this.isPlaying) {
              Button(`${SPEEDS[this.speedIdx]}x`, { type: ButtonType.Normal })
                .width(72).height(44).backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8).fontSize(15)
                .onClick(() => { this.cycleSpeed(); })
              Button('暂停', { type: ButtonType.Normal })
                .layoutWeight(1).height(48).backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(12).fontSize(18)
                .margin({ left: 8, right: 8 }).enabled(!this.isToggling).onClick(() => { this.togglePlay(); })

              if (this.sleepMinutes > 0) {
                Button(`${this.sleepRemaining}min`, { type: ButtonType.Normal })
                  .width(72).height(44).backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue')).borderRadius(8).fontSize(13)
                  .onClick(() => { this.toggleSleepTimer(); })
              } else if (this.sleepMinutes === -1) {
                Button('本节后', { type: ButtonType.Normal })
                  .width(72).height(44).backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue')).borderRadius(8).fontSize(13)
                  .onClick(() => { this.toggleSleepTimer(); })
              } else {
                Button('定时', { type: ButtonType.Normal })
                  .width(72).height(44).backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
                  .onClick(() => { this.toggleSleepTimer(); })
              }
            } else {
              Button('听书', { type: ButtonType.Normal })
                .width('100%').height(48).backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(12).fontSize(18)
                .enabled(!this.isToggling).onClick(() => { this.togglePlay(); })
            }
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceEvenly)
          .padding({ top: 8, bottom: 32, left: 16, right: 16 })
          .backgroundColor('#0A0A0A')
          .border({ width: { top: 0.5 }, color: $r('app.color.divider') })
          .position({ x: 0, y: '100%' })
          .markAnchor({ x: 0, y: '100%' })
      }

      // Status message overlay
      if (this.statusMsg) {
        Text(this.statusMsg).fontSize(13).fontColor($r('app.color.text_secondary')).backgroundColor($r('app.color.bg_main'))
          .padding({ left: 12, right: 12, top: 4, bottom: 4 }).borderRadius(4)
          .position({ x: '50%', y: '100%' }).markAnchor({ x: '50%', y: '100%' }).offset({ y: -70 })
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
          .backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
          .onClick(() => { this.showSwitchPanel = false; })

        Text('换源 - ' + (this.params.bookName || ''))
          .fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          .layoutWeight(1).maxLines(1)
      }
      .width('100%').padding(8)

      // Source list
      if (this.switchLoading) {
        Column({ space: 8 }) {
          LoadingProgress().width(40).height(40)
          Text('正在搜索书源...').fontSize(14).fontColor($r('app.color.text_secondary'))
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
                    .fontColor(opt.isCurrent ? $r('app.color.text_hint') : $r('app.color.text_primary')).maxLines(1)
                  if (opt.isCurrent) {
                    Text('当前书源').fontSize(11).fontColor($r('app.color.text_hint'))
                  } else if (opt.status) {
                    Text(opt.status).fontSize(11).fontColor(opt.status === '未找到' ? $r('app.color.danger_red') : $r('app.color.accent_blue'))
                  } else if (!opt.isAssociated) {
                    Text('未关联').fontSize(11).fontColor($r('app.color.text_hint'))
                  } else {
                    Text('已关联').fontSize(11).fontColor($r('app.color.accent_blue'))
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
              }
              .width('100%').padding(12).borderRadius(8)
              .backgroundColor(opt.isCurrent ? '#0A0A0A' : $r('app.color.bg_card'))
              .opacity(opt.isCurrent ? 0.5 : 1.0)
              .onClick(() => {
                if (!opt.isCurrent) {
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

  private switchSourceMgr: SwitchSourceManager = new SwitchSourceManager();
  private preloadForward: boolean = true;

  private openSwitchPanel(): void {
    const bookKey = this.params.bookKey;
    if (!bookKey) { this.statusMsg = '无法获取书籍信息'; return; }
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (!item) { this.statusMsg = '书架中未找到此书'; return; }
    this.sourceOptions = this.switchSourceMgr.buildOptions(bookKey);
    this.showSwitchPanel = true;
    this.switchSourceMgr.autoSearchUnassociated(item, this.sourceOptions, (idx: number, status: string, isAssociated?: boolean) => {
      this.sourceOptions = SwitchSourceManager.updateSourceStatus(this.sourceOptions, idx, status, isAssociated);
    });
  }

  private async selectSource(opt: SourceOption, idx: number): Promise<void> {
    await this.switchSourceMgr.selectSource(opt, idx, this.params.bookKey,
      (idx: number, status: string, isAssociated?: boolean) => {
        this.sourceOptions = SwitchSourceManager.updateSourceStatus(this.sourceOptions, idx, status, isAssociated);
      },
      (bookKey: string, url: string) => { this.switchSource(bookKey, url); },
      () => { this.showSwitchPanel = false; }
    );
  }

  private togglePlay() {
    if (this.isToggling) return;
    this.isToggling = true;
    if (this.isPlaying) {
      this.autoContinue = false;
      this.isPlaying = false;
      this.readingParaIdx = -1;
      this.tts.pause();
      AVSessionManager.getInstance().setPlaying(false);
    } else {
      this.autoContinue = true;
      this.isPlaying = true;
      this.showControls = false;
      this.updateAVSession();
      // 逐页 speak: resume if paused mid-page, else start fresh page speak
      if (this.tts.isEngineReady() && this.tts.hasContent()) {
        this.tts.resume();
        let rc = 0;
        for (let i = 0; i < this.currentPage; i++) rc += (this.pageContent[i] || '').replace(/\s/g, '').length;
        AVSessionManager.getInstance().setPlaying(true, rc);
      } else {
        this.speakChapter(); // speakChapter 内部已调 setPlaying
      }
    }
    setTimeout(() => { this.isToggling = false; }, 100);
  }

  private cycleSpeed() {
    this.speedIdx = (this.speedIdx + 1) % SPEEDS.length;
    this.tts.setSpeed(SPEEDS[this.speedIdx]);
  }

  private updateAVSession(): void {
    const chapterName = this.params.chapterList?.[this.currentIdx]?.name || '';
    const totalChars = this.pageContent.join('').replace(/\s/g, '').length;
    AVSessionManager.getInstance().setMetadata(this.params.bookName || '听书', chapterName, totalChars);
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
      'chapterList': this.params.chapterList,
      'autoOpenReader': false,
    };
    router.pushUrl({ url: 'pages/ChapterListPage', params: params });
  }

  private async switchSource(bookKey: string, newSourceUrl: string): Promise<void> {
    this.errorMsg = '';
    this.statusMsg = '正在切换书源...';
    const savedChapterName = this.params.chapterList?.[this.currentIdx]?.name || '';
    BookshelfManager.getInstance().switchSource(bookKey, newSourceUrl);
    const newSourceCode = BookSourceManager.getInstance().getSourceCode(newSourceUrl);
    const newBookUrl = BookshelfManager.getInstance().getBookUrl(bookKey, newSourceUrl);
    this.params.sourceCode = newSourceCode;
    this.params.bookUrl = newBookUrl;
    this.listLoading = true;
    const r = await fetchChapterListForSource(this.engine, newSourceCode, newBookUrl);
    if (!this.isAlive) return;
    this.listLoading = false;
    if (r.ok) {
      this.params.chapterList = r.chapters;
      this.params.totalChapters = r.chapters.length;
      ContentCache.getInstance().putChapterList(bookKey, JSON.stringify(r.chapters));
      const matchedIdx = findChapterByName(r.chapters, savedChapterName);
      this.setChapter(matchedIdx >= 0 ? matchedIdx : 0);
      hilog.info(0x9901, TAG, 'findChapterByName: matched at %d for %s', matchedIdx, savedChapterName);
      BookshelfManager.getInstance().updatePosition(bookKey, this.currentIdx, r.chapters[this.currentIdx].name, 0);
      this.statusMsg = '';
      this.loadContent();
    } else {
      this.errorMsg = r.error;
      this.statusMsg = '';
    }
  }

  private toggleSleepTimer(): void {
    const prev = this.sleepMinutes;
    this.stopSleepTimer();
    this.sleepMinutes = sleepTimerNextState(prev);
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
    this.sleepMinutes = 0;
    this.sleepRemaining = 0;
  }
}
