import { router, window } from '@kit.ArkUI';
import { BookSourceEngine, ChapterItem } from '../common/BookSourceEngine';
import { TTSManager, TTSState } from '../common/TTSManager';
import { BookshelfManager } from '../common/BookshelfManager';
import { sanitizeChapterHtml } from '../common/HtmlSanitizer';
import { SleepTimerHelper } from '../common/SleepTimerHelper';
import { ContentCache } from '../common/ContentCache';
import { AVSessionManager } from '../common/AVSessionManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { SwitchSourceManager, SourceOption, sortSourceOptions } from '../common/SwitchSourceManager';
import { loadChapterListWithFallback } from '../common/ChapterListLoader';
import { ReaderPageControls } from '../common/ReaderPageControls';
import { PagePara, calcPageLayout, buildPages as buildPagesFn, updatePageParas as updateParasFn,
  preloadAdjacent as preloadAdjacentFn, speakChapterPage, preloadNextPageText,
  PageState, shouldSkipAutoAdvance } from '../common/ReaderPageHelper';
import { ProgressBar } from './components/ProgressBar';
import { SwitchSourcePanel } from './components/SwitchSourcePanel';
import { ReaderTopBar } from './components/ReaderTopBar';
import { ReaderControls } from './components/ReaderControls';
import { ReaderStateView } from './components/ReaderStateView';
import { FileLogger } from '../common/FileLogger';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PAGE_INDICATOR_FONT_SIZE, STATUS_MSG_FONT_SIZE,
  BTN_UNIFORM_RADIUS, PAGE_PADDING } from '../common/StyleSpec';

const TAG = 'ReaderPage';
const SPEEDS: number[] = [1.0, 1.5, 2.0];

interface ReaderParams {
  chapterIndex: number; chapterName: string; chapterUrl: string;
  bookUrl: string; bookName: string; bookKey: string; sourceCode: string;
  totalChapters: number; chapterList: ChapterItem[]; startChunk: number; startPage: number;
}

@Entry
@Component
struct ReaderPage {
  @State content: string = ''; @State paragraphs: string[] = [];
  @State loading: boolean = true; @State errorMsg: string = '';
  @State statusMsg: string = ''; @State isListening: boolean = false;
  @State speedIdx: number = 0; @State sleepMinutes: number = 0;
  @State sleepRemaining: number = 0; @State showControls: boolean = false;
  @State showSwitchPanel: boolean = false; @State sourceOptions: SourceOption[] = [];
  @State switchLoading: boolean = false; @State currentIdx: number = 0;
  @State isToggling: boolean = false; @State currentPage: number = 0;
  @State totalPages: number = 1; @State statusBarInset: number = 36;
  @State currentPageParas: PagePara[] = []; @State readingParaIdx: number = -1;
  @State isSwipping: boolean = false; @State savedPage: number = 0;
  @State listLoading: boolean = false;
  private sleepTimerHelper: SleepTimerHelper | null = null;
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private tts: TTSManager = TTSManager.getInstance();
  private controls: ReaderPageControls = new ReaderPageControls(this.engine, this.tts);
  private params: ReaderParams = {} as ReaderParams;
  private autoContinue: boolean = false;
  private pageContent: string[] = [];
  private readonly FONT_SIZE: number = 24; private readonly LINE_HEIGHT: number = 42;
  private readonly PADDING_H: number = 12; private readonly INDENT_CHARS: number = 2;
  private readonly PADDING_TOP: number = 14; private readonly PADDING_BOTTOM: number = 8;
  private readonly PAGE_INDICATOR_HEIGHT: number = 32;
  private charsPerLine: number = 38; private linesPerPage: number = 20;
  private isAlive: boolean = true; private preloadForward: boolean = true;
  /** 用户手势跨章导航豁免标记：flipLeft/flipRight跨章时置位，handlePageComplete消费后清除（SSOT一次性） */
  private userNavPending: boolean = false;
  private pageState: PageState = { paragraphs: [], pageContent: [], pageParaStart: [], totalPages: 0 };

  async aboutToAppear() {
    this.sleepTimerHelper = new SleepTimerHelper({
      onTick: (remaining: number): void => { this.sleepRemaining = remaining; },
      onExpire: (): void => {
        this.autoContinue = false; this.tts.pause(); this.tts.clear();
        this.isListening = false; this.statusMsg = '定时结束';
      }
    });
    const args = router.getParams() as ReaderParams;
    if (args) {
      this.params = args; this.currentIdx = args.chapterIndex;
      this.savedPage = args.startPage || 0; this.calcPageLayout();
      if (args.chapterList && args.chapterList.length > 0) { this.loadContent(); }
      else { this.loading = false; this.loadChapterList(); }
    } else { this.loading = false; this.loadChapterList(); }
    const savedSpeed = this.tts.getSpeed();
    this.speedIdx = SPEEDS.indexOf(savedSpeed) >= 0 ? SPEEDS.indexOf(savedSpeed) : 0;
    try {
      const win = await window.getLastWindow(getContext(this));
      this.statusBarInset = px2vp(win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height);
      this.calcPageLayout();
    } catch (e) { hilog.error(0x9901, TAG, 'getWindowAvoidArea failed: %s', (e as Error).message); }
    this.tts.onStateChange((state: TTSState) => {
      FileLogger.getInstance().log(TAG, `[onStateChange] isListening=${state.isListening} chunk=${state.currentChunk}/${state.totalChunks}`);
      this.isListening = state.isListening;
      if (state.isListening) {
        this.readingParaIdx = this.tts.getCurrentParagraphIdx(); this.applyHighlight();
        if (state.totalChunks > 1 && state.currentChunk >= state.totalChunks - 2) { this.preloadNextPageText(); }
      } else { this.readingParaIdx = -1; this.applyHighlight(); }
    });
    this.tts.onChapterComplete(() => {
      FileLogger.getInstance().log(TAG, `[onChapterComplete] → handlePageComplete currentPage=${this.currentPage}/${this.totalPages} currentIdx=${this.currentIdx}/${this.params.totalChapters} isListening=${this.isListening} autoContinue=${this.autoContinue}`);
      this.handlePageComplete();
    });
    this.tts.onNeedPrevChapter(() => { this.handleNeedPrevChapter(); });
    AVSessionManager.getInstance().onChapterNavigate(() => { this.nextChapter(); }, () => { this.prevChapter(); });
  }

  private async loadChapterList(): Promise<void> {
    this.listLoading = true; this.errorMsg = '';
    try {
      const r = await loadChapterListWithFallback(this.engine, this.params.sourceCode, this.params.bookUrl, this.params.bookKey);
      if (!this.isAlive) return;
      if (r.ok) {
        this.params.chapterList = r.chapters; this.params.totalChapters = r.chapters.length;
        this.params.sourceCode = r.sourceCode; this.params.bookUrl = r.bookUrl;
        if (r.chapters.length === 0) { this.loading = false; this.content = ''; this.paragraphs = []; }
        else { this.currentIdx = Math.min(this.currentIdx, r.chapters.length - 1); this.loadContent(); }
      } else { this.errorMsg = ''; }
    } catch (e) {
      if (!this.isAlive) return; this.errorMsg = ''; this.loading = false; this.content = ''; this.paragraphs = [];
      hilog.error(0x9901, TAG, 'loadChapterList failed: %s', (e as Error).message);
    } finally { if (this.isAlive) this.listLoading = false; }
  }

  onPageShow(): void {
    FileLogger.getInstance().log(TAG, `onPageShow bookKey=${this.params.bookKey} currentIdx=${this.currentIdx} isListening=${this.isListening}`);
    if (!this.params.bookKey || !this.params.chapterList?.length) return;
    const item = BookshelfManager.getInstance().getItem(this.params.bookKey);
    if (item) {
      FileLogger.getInstance().log(TAG, `onPageShow item.lastChapterIndex=${item.lastChapterIndex} currentIdx=${this.currentIdx} match=${item.lastChapterIndex === this.currentIdx}`);
    }
    if (item && item.lastChapterIndex !== this.currentIdx && item.lastChapterIndex < this.params.totalChapters) {
      FileLogger.getInstance().log(TAG, `onPageShow → loadContent (chapter changed)`);
      this.setChapter(item.lastChapterIndex); this.savedPage = item.lastPageIndex || 0; this.loadContent();
    }
  }
  private setChapter(idx: number): void {
    const clamped = Math.max(0, Math.min(idx, Math.max(0, this.params.totalChapters - 1)));
    FileLogger.getInstance().log(TAG, `[setChapter] ${this.currentIdx}→${clamped} (req=${idx})`);
    this.currentIdx = clamped; this.savedPage = 0;
    if (this.params.bookKey) {
      const chapterName = this.params.chapterList && clamped < this.params.chapterList.length
        ? (this.params.chapterList[clamped]?.name || '') : '';
      BookshelfManager.getInstance().updatePositionAndPage(this.params.bookKey, clamped, chapterName, 0, 0);
    }
  }
  private nextChapter(): void { if (this.currentIdx < this.params.totalChapters - 1) { this.setChapter(this.currentIdx + 1); this.loadContent(); } }
  private prevChapter(): void { if (this.currentIdx > 0) { this.setChapter(this.currentIdx - 1); this.loadContent(); } }
  onBackPress(): boolean {
    FileLogger.getInstance().log(TAG, `[onBackPress] showSwitchPanel=${this.showSwitchPanel} showControls=${this.showControls} isListening=${this.isListening} ch=${this.currentIdx} page=${this.currentPage}/${this.totalPages}`);
    if (this.showSwitchPanel) { this.showSwitchPanel = false; return true; }
    if (this.showControls) { this.showControls = false; return true; }
    if (this.isListening) { this.togglePlay(); return true; }
    return false;
  }
  aboutToDisappear() {
    FileLogger.getInstance().log(TAG, `[aboutToDisappear] isAlive→false ch=${this.currentIdx} isListening=${this.isListening}`);
    this.isAlive = false; this.stopSleepTimer();
    this.tts.onChapterComplete(() => {}); this.tts.onStateChange(() => {}); this.tts.onNeedPrevChapter(() => {});
  }

  async loadContent() {
    this.loading = true; this.errorMsg = ''; this.tts.pause(); this.tts.clear();
    try {
      const url = this.params.chapterList[this.currentIdx].url;
      let text: string = '';
      if (this.params.sourceCode === 'local') {
        const chName = this.params.chapterList[this.currentIdx].name;
        this.statusMsg = `正在加载：${chName}`;
        text = await LocalBookManager.getInstance().getChapterContentAsync(this.params.bookUrl || this.params.bookKey, this.currentIdx);
        this.statusMsg = '';
      } else {
        const cache = ContentCache.getInstance(); text = cache.getChapterContent(url) || '';
        if (!text) { text = await this.engine.chapterContent(this.params.sourceCode, url) || ''; if (text) cache.putChapterContent(url, text); }
      }
      if (!this.isAlive) { FileLogger.getInstance().log(TAG, `[loadContent] abort isAlive=false ch=${this.currentIdx}`); return; }
      FileLogger.getInstance().log(TAG, `[loadContent] ok ch=${this.currentIdx} len=${text.length} src=${this.params.sourceCode}`);
      text = sanitizeChapterHtml(text); this.content = text;
      this.paragraphs = text ? text.split(/\n+/).filter((p: string) => p.trim().length > 0) : [];
      const chName = this.params.chapterList[this.currentIdx].name;
      this.paragraphs.unshift((this.params.sourceCode === 'local' || chName.startsWith('第')) ? chName : `第${this.currentIdx + 1}章 ${chName}`);
      this.buildPages(); this.setPage(Math.min(this.savedPage, Math.max(0, this.totalPages - 1))); this.savedPage = 0;
      this.preloadAdjacent();
      if (this.params.bookKey) {
        BookshelfManager.getInstance().updatePositionAndPage(this.params.bookKey, this.currentIdx, this.params.chapterList[this.currentIdx].name, 0, this.currentPage);
      }
      this.updateAVSession();
      if (this.autoContinue && this.content) { this.speakChapter(); this.isListening = true; }
      else if (this.autoContinue && !this.content) { setTimeout(() => { this.handlePageComplete(); }, 0); }
    } catch (e) {
      FileLogger.getInstance().logCritical(TAG, `[loadContent] CATCH ch=${this.currentIdx} url=${this.params.chapterList[this.currentIdx]?.url || ''} err=${(e as Error).message}`);
      this.errorMsg = ''; this.content = ''; this.paragraphs = []; this.autoContinue = false;
    }
    finally { this.loading = false; }
  }

  private handlePageComplete(): void {
    // 用户手势跨章后的"最后一页读完"豁免：不自动跳章、不自动翻页，停在本页（防上翻跨章被劫持回下一章循环）
    if (shouldSkipAutoAdvance(this.userNavPending)) {
      this.userNavPending = false;
      FileLogger.getInstance().log(TAG, `[handlePageComplete] userNavPending consumed — stay on page ${this.currentPage}/${this.totalPages} ch=${this.currentIdx}`);
      return;
    }
    if (this.sleepMinutes === -1) {
      this.autoContinue = false; this.stopSleepTimer(); this.tts.pause(); this.tts.clear();
      this.isListening = false; this.statusMsg = '本节已播完，定时停止'; return;
    }
    if (this.currentPage < this.totalPages - 1) {
      this.isListening = true; if (!this.tts.speakPreloaded()) { this.speakChapter(); } this.setPage(this.currentPage + 1);
    } else if (this.currentIdx < this.params.totalChapters - 1) {
      this.autoContinue = true; this.setChapter(this.currentIdx + 1); this.loadContent();
    } else { this.autoContinue = false; this.isListening = false; this.statusMsg = '本书已读完'; }
  }

  /**
   * handleNeedPrevChapter: stepBack到targetChunk==0时，加载上一章最后一段。
   * 获取上一章最后一页文本 → splitText → stepBackToPrevChapter设targetChunk为最后一段。
   * 不主动speak，等onStop回调读。
   */
  private async handleNeedPrevChapter(): Promise<void> {
    FileLogger.getInstance().log(TAG, `[handleNeedPrevChapter] currentIdx=${this.currentIdx} → loading prev chapter`);
    if (this.currentIdx <= 0) {
      FileLogger.getInstance().log(TAG, `[handleNeedPrevChapter] already at chapter 0 — cannot go back further`);
      return;
    }
    const prevIdx: number = this.currentIdx - 1;
    try {
      const url: string = this.params.chapterList[prevIdx].url;
      let text: string = '';
      if (this.params.sourceCode === 'local') {
        text = await LocalBookManager.getInstance().getChapterContentAsync(this.params.bookUrl || this.params.bookKey, prevIdx);
      } else {
        const cache = ContentCache.getInstance(); text = cache.getChapterContent(url) || '';
        if (!text) { text = await this.engine.chapterContent(this.params.sourceCode, url) || ''; if (text) cache.putChapterContent(url, text); }
      }
      if (!this.isAlive) return;
      text = sanitizeChapterHtml(text);
      const prevParagraphs: string[] = text ? text.split(/\n+/).filter((p: string) => p.trim().length > 0) : [];
      const chName: string = this.params.chapterList[prevIdx].name;
      prevParagraphs.unshift((this.params.sourceCode === 'local' || chName.startsWith('第')) ? chName : `第${prevIdx + 1}章 ${chName}`);
      const prevState: PageState = { paragraphs: [], pageContent: [], pageParaStart: [], totalPages: 0 };
      prevState.paragraphs = prevParagraphs;
      buildPagesFn(prevState, prevParagraphs, this.charsPerLine, this.linesPerPage, this.INDENT_CHARS);
      if (prevState.pageContent.length === 0) {
        FileLogger.getInstance().log(TAG, `[handleNeedPrevChapter] prev chapter has no content`);
        return;
      }
      const lastPageText: string = prevState.pageContent[prevState.pageContent.length - 1] || '';
      if (!lastPageText) return;
      const chunks: string[] = this.tts.splitText(lastPageText);
      this.tts.stepBackToPrevChapter(chunks.length);
      FileLogger.getInstance().log(TAG, `[handleNeedPrevChapter] prev chapter last page → ${chunks.length} chunks, targetChunk=${chunks.length - 1}`);
    } catch (e) {
      FileLogger.getInstance().log(TAG, `[handleNeedPrevChapter] FAILED: ${(e as Error).message}`);
    }
  }
  private speakChapter(): void { FileLogger.getInstance().log(TAG, `[speakChapter] ch=${this.currentIdx} page=${this.currentPage}/${this.totalPages} paras=${this.pageContent?.length || 0}`); speakChapterPage(this.tts, this.controls, this.pageContent, this.currentPage, this.params.bookName, this.params.chapterList, this.currentIdx); }
  private preloadNextPageText(): void { preloadNextPageText(this.tts, this.pageContent, this.currentPage, this.totalPages); }
  private calcPageLayout(): void {
    const result = calcPageLayout(this.statusBarInset, this.FONT_SIZE, this.LINE_HEIGHT,
      this.PADDING_H, this.PADDING_TOP, this.PADDING_BOTTOM, this.PAGE_INDICATOR_HEIGHT);
    this.charsPerLine = result.charsPerLine;
    this.linesPerPage = result.linesPerPage;
  }
  private buildPages(): void {
    this.pageState.paragraphs = this.paragraphs;
    buildPagesFn(this.pageState, this.paragraphs, this.charsPerLine, this.linesPerPage, this.INDENT_CHARS);
    this.pageContent = this.pageState.pageContent; this.totalPages = this.pageState.totalPages;
  }
  private setPage(page: number): void {
    this.currentPage = Math.max(0, Math.min(page, Math.max(0, this.totalPages - 1))); this.updatePageParas();
    if (this.params.bookKey) {
      const cn = this.params.chapterList && this.currentIdx < this.params.chapterList.length ? (this.params.chapterList[this.currentIdx]?.name || '') : '';
      BookshelfManager.getInstance().updatePositionAndPage(this.params.bookKey, this.currentIdx, cn, this.tts.getCurrentChunk(), this.currentPage);
    }
  }
  private updatePageParas(): void { this.currentPageParas = updateParasFn(this.pageContent, this.currentPage, this.readingParaIdx); }
  private applyHighlight(): void {
    const hi = (this.readingParaIdx >= 0 && this.readingParaIdx < this.currentPageParas.length) ? this.readingParaIdx : -1;
    this.currentPageParas = this.currentPageParas.map((p: PagePara, idx: number): PagePara => { return { text: p.text, isReading: idx === hi }; });
  }
  private preloadAdjacent(): void { preloadAdjacentFn(this.engine, this.params.sourceCode, this.params.chapterList, this.currentIdx, this.params.totalChapters, this.preloadForward); }
  private flipLeft(): void {
    if (!this.isListening) {
      if (this.currentPage > 0) { this.setPage(this.currentPage - 1); return; }
      if (this.currentIdx > 0) {
        this.userNavPending = true;
        this.setChapter(this.currentIdx - 1); this.preloadForward = false; this.autoContinue = false;
        this.loadContent().then(() => { this.setPage(this.totalPages - 1); }).catch(() => {});
      }
      return;
    }
    if (this.currentPage > 0) {
      this.setPage(this.currentPage - 1);
      this.tts.flipToPage(this.pageContent[this.currentPage] || '');
      this.updateAVSession();
    } else if (this.currentIdx > 0) {
      const wasListening = this.isListening;
      this.tts.stopOnly();
      this.userNavPending = true;
      this.setChapter(this.currentIdx - 1); this.preloadForward = false; this.autoContinue = false;
      this.loadContent().then(() => {
        this.setPage(this.totalPages - 1);
        if (wasListening) { this.tts.flipToPage(this.pageContent[this.currentPage] || ''); }
      }).catch(() => {});
    }
  }
  private flipRight(): void {
    if (!this.isListening) {
      if (this.currentPage < this.totalPages - 1) { this.setPage(this.currentPage + 1); return; }
      if (this.currentIdx < this.params.totalChapters - 1) {
        this.setChapter(this.currentIdx + 1); this.preloadForward = true; this.autoContinue = false;
        this.loadContent().then(() => { this.setPage(0); }).catch(() => {});
      }
      return;
    }
    if (this.currentPage < this.totalPages - 1) {
      this.setPage(this.currentPage + 1);
      this.tts.flipToPage(this.pageContent[this.currentPage] || '');
      this.updateAVSession();
    } else if (this.currentIdx < this.params.totalChapters - 1) {
      const wasListening = this.isListening;
      this.tts.stopOnly();
      this.setChapter(this.currentIdx + 1); this.preloadForward = true; this.autoContinue = false;
      this.loadContent().then(() => {
        this.setPage(0);
        if (wasListening) { this.tts.flipToPage(this.pageContent[this.currentPage] || ''); }
      }).catch(() => {});
    }
  }

  build() {
    Column() {
      if (this.showSwitchPanel) {
        SwitchSourcePanel({
          bookName: this.params.bookName || '', switchLoading: this.switchLoading,
          sourceOptions: this.sourceOptions, statusBarInset: this.statusBarInset,
          onClose: () => { this.showSwitchPanel = false; },
          onSelect: (opt: SourceOption, idx: number) => { this.selectSource(opt, idx); }
        })
      } else { this.ReaderContent() }
    }.width('100%').height('100%').backgroundColor($r('app.color.bg_main')).expandSafeArea()
  }
  @Builder ReaderContent() {
    Stack() {
      ProgressBar({ active: this.listLoading || this.loading })
      if (this.listLoading || (this.loading && !this.content) ||
          (this.params.totalChapters === 0 && !this.content) ||
          (this.params.totalChapters > 0 && !this.content && !this.loading) || this.errorMsg) {
        ReaderStateView({
          listLoading: this.listLoading, loading: this.loading, content: this.content,
          errorMsg: this.errorMsg, totalChapters: this.params.totalChapters,
          onRetry: () => { if (this.params.totalChapters === 0) { this.loadChapterList(); } else { this.loadContent(); } },
          onSwitchSource: () => { this.openSwitchPanel(); },
          onToggleControls: () => { this.showControls = !this.showControls; }
        })
      } else {
        Column() {
          Column() {
            ForEach(this.currentPageParas, (item: PagePara) => {
              Text(item.text).fontSize(this.FONT_SIZE).lineHeight(this.LINE_HEIGHT)
                .fontColor(item.isReading ? $r('app.color.accent_blue') : $r('app.color.text_primary'))
                .textAlign(TextAlign.Start).width('100%')
            })
          }.padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: this.statusBarInset + 20, bottom: 16 })
          .width('100%').layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (this.totalPages > 1) {
            Text(`${this.currentPage + 1}/${this.totalPages}`).fontSize(PAGE_INDICATOR_FONT_SIZE).fontColor($r('app.color.text_hint'))
              .width('100%').textAlign(TextAlign.Center).margin({ bottom: 20 })
          }
        }.width('100%').height('100%').alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Start)
        .onClick(() => { if (!this.isSwipping) { this.showControls = !this.showControls; } })
        .parallelGesture(SwipeGesture({ direction: SwipeDirection.Horizontal }).onAction((e: GestureEvent) => {
          this.isSwipping = true; this.showControls = false;
          if (Math.abs(e.angle) < 90) { this.flipLeft(); } else { this.flipRight(); }
          setTimeout(() => { this.isSwipping = false; }, 500);
        }))
      }
      ReaderTopBar({
        showControls: this.showControls, listLoading: this.listLoading, loading: this.loading,
        errorMsg: this.errorMsg, statusBarInset: this.statusBarInset, currentIdx: this.currentIdx,
        totalChapters: this.params.totalChapters, bookName: this.params.bookName || '',
        chapterName: this.params.chapterList?.[this.currentIdx]?.name || '',
        onBack: () => { router.back({ url: 'pages/MainPage' }); },
        onChapterList: () => { this.openChapterList(); },
        onSwitchSource: () => { this.openSwitchPanel(); }
      })
      ReaderControls({
        showControls: this.showControls, content: this.content, loading: this.loading,
        isListening: this.isListening, isToggling: this.isToggling, speedLabel: `${SPEEDS[this.speedIdx]}x`,
        sleepMinutes: this.sleepMinutes, sleepRemaining: this.sleepRemaining,
        onCycleSpeed: () => { this.cycleSpeed(); },
        onTogglePlay: () => { this.togglePlay(); },
        onToggleSleepTimer: () => { this.toggleSleepTimer(); }
      })
      if (this.statusMsg) {
        Text(this.statusMsg).fontSize(STATUS_MSG_FONT_SIZE).fontColor($r('app.color.text_secondary')).backgroundColor($r('app.color.bg_button'))
          .padding({ left: 16, right: 16, top: 6, bottom: 6 }).borderRadius(BTN_UNIFORM_RADIUS)
          .position({ x: '50%', y: '100%' }).markAnchor({ x: '50%', y: '100%' }).offset({ y: -70 })
      }
    }.width('100%').height('100%').expandSafeArea()
  }
  private openSwitchPanel(): void {
    FileLogger.getInstance().log(TAG, `[openSwitchPanel] bookKey=${this.params.bookKey} ch=${this.currentIdx}`);
    if (!this.params.bookKey) { return; }
    const bookKey = this.params.bookKey;
    const item = BookshelfManager.getInstance().getItem(bookKey);
    // 缓存秒开：先读上次快照立即显示；无缓存才走全量构建
    const cached = this.controls.loadCachedOptions(bookKey);
    this.sourceOptions = cached.length > 0 ? cached : this.controls.buildOptions(bookKey);
    if (!item) { return; }
    this.showSwitchPanel = true;
    // 全部回调按 url 映射回当前数组下标，避免重排漂移；每笔变更写回缓存
    const persist = (): void => { this.controls.saveCachedOptions(bookKey, this.sourceOptions); };
    const applyUpdate = (url: string, status: string, isAssociated?: boolean, chapterCount?: number, lastChapter?: string) => {
      const curIdx = this.sourceOptions.findIndex((o: SourceOption) => o.url === url);
      if (curIdx < 0) { return; }
      let updated = SwitchSourceManager.updateSourceStatus(this.sourceOptions, curIdx, status, isAssociated, chapterCount, lastChapter);
      updated = sortSourceOptions(updated);
      this.sourceOptions = updated;
      persist();
    };
    const removeSource = (url: string) => {
      if (SwitchSourceManager.removeSourceOption(this.sourceOptions, url)) { persist(); }
    };
    const applyProbe = (url: string, chapterCount: number, lastChapter: string) => {
      applyUpdate(url, '', undefined, chapterCount, lastChapter);
    };
    // 搜索超时/异常：行内"搜索超时"状态（不移除，白名单制）
    const applyTimeout = (url: string) => {
      applyUpdate(url, '搜索超时');
    };
    // 已关联源（含当前源）异步探测章节数/最新章；探测失败→保留原状（白名单制：不移除，只是这次拿不到章节数）
    for (const url of item.sourceUrls) {
      const onUpdateByIdx = (idx: number, status: string, isAssociated?: boolean, chapterCount?: number, lastChapter?: string) => {
        // probeAssociatedSource 传入的是 options 当前快照下标，url 从快照取，防重排漂移
        const probedOpts = this.sourceOptions;
        if (idx < 0 || idx >= probedOpts.length) { return; }
        applyUpdate(probedOpts[idx].url, status, isAssociated, chapterCount, lastChapter);
      };
      this.controls.getSwitchSourceMgr().probeAssociatedSource(item, url, this.sourceOptions, onUpdateByIdx)
        .catch(() => { /* 探测异常：保留原状，不移除 */ });
    }
    // 后台全量刷新：全部启用源重搜（8并发）→严格匹配失败才移除→探测（8并发，失败保留），随到随刷覆盖缓存旧数据；搜索超时/异常置行内"搜索超时"
    this.controls.refreshAllSources(bookKey, applyProbe, removeSource, applyTimeout);
  }
  private async selectSource(opt: SourceOption, idx: number): Promise<void> {
    await this.controls.selectSource(opt, idx, this.params.bookKey, this.sourceOptions,
      (opts: SourceOption[]) => { this.sourceOptions = opts; },
      (bookKey: string, url: string) => { this.switchSource(bookKey, url); },
      () => { this.showSwitchPanel = false; });
  }
  private async switchSource(bookKey: string, newSourceUrl: string): Promise<void> {
    FileLogger.getInstance().log(TAG, `[switchSource] begin bookKey=${bookKey} newUrl=${newSourceUrl} fromCh=${this.currentIdx} name=${this.params.chapterList?.[this.currentIdx]?.name || ''}`);
    const savedChapterName = this.params.chapterList?.[this.currentIdx]?.name || '';
    await this.controls.switchSource(bookKey, newSourceUrl, this.params.sourceCode, this.params.bookUrl,
      this.currentIdx, this.params.chapterList, savedChapterName, this.isAlive,
      (sourceCode: string, bookUrl: string, chapters: ChapterItem[], total: number) => {
        this.params.sourceCode = sourceCode; this.params.bookUrl = bookUrl;
        this.params.chapterList = chapters; this.params.totalChapters = total;
      },
      (idx: number) => { this.setChapter(idx); }, () => { this.loadContent(); },
      (loading: boolean) => { this.listLoading = loading; },
      (msg: string) => { this.errorMsg = msg; }, (msg: string) => { this.statusMsg = msg; });
  }
  private togglePlay() {
    if (this.isToggling) return; this.isToggling = true;
    this.controls.togglePlay(this.currentPage, this.pageContent, this.isListening,
      (listening: boolean) => {
        this.isListening = listening;
        if (!listening) { this.autoContinue = false; this.readingParaIdx = -1; this.showControls = false; }
        else { this.showControls = false; this.updateAVSession(); }
      }, () => { this.speakChapter(); });
    setTimeout(() => { this.isToggling = false; }, 100);
  }
  private cycleSpeed() { this.controls.cycleSpeed(SPEEDS, this.speedIdx, (idx: number) => { this.speedIdx = idx; }); }
  private updateAVSession(): void { this.controls.updateAVSession(this.params.bookName, this.params.chapterList, this.currentIdx, this.pageContent); }
  private openChapterList(): void { this.controls.openChapterList(this.params.bookUrl, this.params.bookName, this.params.bookKey, this.params.sourceCode, this.currentIdx, this.params.chapterList); }
  private toggleSleepTimer(): void {
    if (!this.sleepTimerHelper) return;
    this.sleepTimerHelper.toggle();
    this.sleepMinutes = this.sleepTimerHelper.getMinutes(); this.sleepRemaining = this.sleepTimerHelper.getRemaining();
  }
  private stopSleepTimer(): void {
    if (!this.sleepTimerHelper) return;
    this.sleepTimerHelper.stop();
    this.sleepMinutes = this.sleepTimerHelper.getMinutes(); this.sleepRemaining = this.sleepTimerHelper.getRemaining();
  }
}
