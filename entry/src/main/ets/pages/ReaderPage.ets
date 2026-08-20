import { router, window, display } from '@kit.ArkUI';
import { BookSourceEngine, ChapterItem } from '../common/BookSourceEngine';
import { TTSManager, TTSState } from '../common/TTSManager';
import { BookshelfManager } from '../common/BookshelfManager';
import { paginate } from '../common/Pagination';
import { clampChapterIndex } from '../common/ReadingFlow';
import { sanitizeChapterHtml } from '../common/HtmlSanitizer';
import { SleepTimerHelper } from '../common/SleepTimerHelper';
import { ContentCache } from '../common/ContentCache';
import { AVSessionManager } from '../common/AVSessionManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { SwitchSourceManager, SourceOption } from '../common/SwitchSourceManager';
import { loadChapterListWithFallback, preloadAdjacentChapters } from '../common/ChapterListLoader';
import { ReaderPageControls } from '../common/ReaderPageControls';
import { shouldShowReaderTopBar, shouldShowReaderActionButtons } from '../common/UiVisibility';
import { ProgressBar } from './components/ProgressBar';
import { SwitchSourcePanel } from './components/SwitchSourcePanel';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BACK_BUTTON_TEXT, BACK_BUTTON_SIZE, BUTTON_RADIUS, TOP_BAR_PADDING_H,
  EMPTY_STATE_FONT_SIZE, LOADING_HINT_FONT_SIZE, TEXT_ON_BUTTON } from '../common/StyleSpec';

const TAG = 'ReaderPage';
const SPEEDS: number[] = [1.0, 1.5, 2.0];

interface PagePara { text: string; isReading: boolean; }
interface ReaderParams {
  chapterIndex: number; chapterName: string; chapterUrl: string;
  bookUrl: string; bookName: string; bookKey: string; sourceCode: string;
  totalChapters: number; chapterList: ChapterItem[]; startChunk: number; startPage: number;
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
  private sleepTimerHelper: SleepTimerHelper | null = null;
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private tts: TTSManager = TTSManager.getInstance();
  private controls: ReaderPageControls = new ReaderPageControls(this.engine, this.tts);
  private params: ReaderParams = {} as ReaderParams;
  @State currentIdx: number = 0;
  private autoContinue: boolean = false;
  @State isToggling: boolean = false;
  @State currentPage: number = 0;
  @State totalPages: number = 1;
  @State statusBarInset: number = 36;
  private pageContent: string[] = [];
  private pageParaStart: number[] = [];
  @State currentPageParas: PagePara[] = [];
  @State readingParaIdx: number = -1;
  private readonly FONT_SIZE: number = 24;
  private readonly LINE_HEIGHT: number = 42;
  private readonly PADDING_H: number = 12;
  private readonly INDENT_CHARS: number = 2;
  private readonly PADDING_TOP: number = 14;
  private readonly PADDING_BOTTOM: number = 8;
  private readonly PAGE_INDICATOR_HEIGHT: number = 32;
  private charsPerLine: number = 38;
  private linesPerPage: number = 20;
  @State isSwipping: boolean = false;
  @State savedPage: number = 0;
  @State listLoading: boolean = false;
  private isAlive: boolean = true;
  private preloadForward: boolean = true;

  async aboutToAppear() {
    this.sleepTimerHelper = new SleepTimerHelper({
      onTick: (remaining: number): void => { this.sleepRemaining = remaining; },
      onExpire: (): void => {
        this.autoContinue = false; this.tts.pause(); this.tts.clear();
        this.isPlaying = false; this.statusMsg = '定时结束';
      }
    });
    const args = router.getParams() as ReaderParams;
    hilog.info(0x9901, TAG, '[aboutToAppear] chapterIndex=%d startChunk=%d startPage=%d chapterListLen=%d',
      args?.chapterIndex, args?.startChunk, args?.startPage, args?.chapterList?.length || 0);
    if (args) {
      this.params = args;
      this.currentIdx = args.chapterIndex;
      this.savedPage = args.startPage || 0;
      this.calcPageLayout();
      if (args.chapterList && args.chapterList.length > 0) { this.loadContent(); }
      else { this.loading = false; this.loadChapterList(); }
    } else { this.loading = false; this.loadChapterList(); }
    const savedSpeed = this.tts.getSpeed();
    this.speedIdx = SPEEDS.indexOf(savedSpeed) >= 0 ? SPEEDS.indexOf(savedSpeed) : 0;
    try {
      const win = await window.getLastWindow(getContext(this));
      const area = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.statusBarInset = px2vp(area.topRect.height);
      this.calcPageLayout();
    } catch (e) { hilog.error(0x9901, TAG, 'getWindowAvoidArea failed: %s', (e as Error).message); }
    this.tts.onStateChange((state: TTSState) => {
      this.isPlaying = state.isPlaying;
      if (state.isPlaying) {
        this.readingParaIdx = this.tts.getCurrentParagraphIdx();
        this.applyHighlight();
        if (state.totalChunks > 1 && state.currentChunk >= state.totalChunks - 2) { this.preloadNextPageText(); }
      } else { this.readingParaIdx = -1; this.applyHighlight(); }
    });
    this.tts.onChapterComplete(() => { this.handlePageComplete(); });
    AVSessionManager.getInstance().onChapterNavigate(
      () => { this.nextChapter(); }, () => { this.prevChapter(); });
  }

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
        if (r.chapters.length === 0) {
          // 放宽：空目录不弹错误，展示空白阅读页（不调用 loadContent 避免越界）
          this.loading = false;
          this.content = '';
          this.paragraphs = [];
        } else {
          this.currentIdx = Math.min(this.currentIdx, r.chapters.length - 1);
          this.loadContent();
        }
      } else { this.errorMsg = ''; }
    } catch (e) {
      if (!this.isAlive) return;
      // 超放宽：加载异常也不拒绝用户，显示空目录
      this.errorMsg = '';
      this.loading = false;
      this.content = '';
      this.paragraphs = [];
      hilog.error(0x9901, TAG, 'loadChapterList failed: %s', (e as Error).message);
    } finally { if (this.isAlive) this.listLoading = false; }
  }

  onPageShow(): void {
    if (!this.params.bookKey || !this.params.chapterList?.length) return;
    const item = BookshelfManager.getInstance().getItem(this.params.bookKey);
    if (item && item.lastChapterIndex !== this.currentIdx && item.lastChapterIndex < this.params.totalChapters) {
      this.setChapter(item.lastChapterIndex);
      this.savedPage = item.lastPageIndex || 0;
      this.loadContent();
    }
  }

  private setChapter(idx: number): void {
    const clamped = clampChapterIndex(idx, this.params.totalChapters);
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
    if (this.showSwitchPanel) { this.showSwitchPanel = false; return true; }
    if (this.showControls) { this.showControls = false; return true; }
    if (this.isPlaying) { this.togglePlay(); return true; }
    return false;
  }

  aboutToDisappear() {
    this.isAlive = false;
    this.stopSleepTimer();
    this.tts.onChapterComplete(() => {});
    this.tts.onStateChange(() => {});
    if (this.params.bookKey) { hilog.info(0x9901, TAG, '[aboutToDisappear] chapter=%d page=%d', this.currentIdx, this.currentPage); }
  }

  async loadContent() {
    this.loading = true;
    this.errorMsg = '';
    this.tts.pause();
    this.tts.clear();
    try {
      const url = this.params.chapterList[this.currentIdx].url;
      let text: string = '';
      if (this.params.sourceCode === 'local') {
        text = LocalBookManager.getInstance().getChapterContent(this.params.bookUrl || this.params.bookKey, this.currentIdx);
      } else {
        const cache = ContentCache.getInstance();
        text = cache.getChapterContent(url) || '';
        if (!text) { text = await this.engine.chapterContent(this.params.sourceCode, url) || ''; if (text) cache.putChapterContent(url, text); }
      }
      if (!this.isAlive) return;
      text = sanitizeChapterHtml(text);
      this.content = text;
      this.paragraphs = text ? text.split(/\n+/).filter((p: string) => p.trim().length > 0) : [];
      const chName = this.params.chapterList[this.currentIdx].name;
      const titleLine = (this.params.sourceCode === 'local' || chName.startsWith('第')) ? chName : `第${this.currentIdx + 1}章 ${chName}`;
      this.paragraphs.unshift(titleLine);
      this.buildPages();
      this.setPage(Math.min(this.savedPage, Math.max(0, this.totalPages - 1)));
      this.savedPage = 0;
      this.preloadAdjacent();
      if (this.params.bookKey) {
        BookshelfManager.getInstance().updatePositionAndPage(this.params.bookKey, this.currentIdx, this.params.chapterList[this.currentIdx].name, 0, this.currentPage);
      }
      this.updateAVSession();
      if (this.autoContinue && this.content) { this.speakChapter(); this.isPlaying = true; }
      else if (this.autoContinue && !this.content) { setTimeout(() => { this.handlePageComplete(); }, 0); }
    } catch (e) {
      // 超放宽：内容加载失败也不拒绝用户，显示空白
      this.errorMsg = '';
      this.content = '';
      this.paragraphs = [];
      this.autoContinue = false;
    } finally { this.loading = false; }
  }

  private handlePageComplete(): void {
    if (this.sleepMinutes === -1) {
      this.autoContinue = false; this.stopSleepTimer(); this.tts.pause(); this.tts.clear();
      this.isPlaying = false; this.statusMsg = '本节已播完，定时停止'; return;
    }
    if (this.currentPage < this.totalPages - 1) {
      this.isPlaying = true;
      if (!this.tts.speakPreloaded()) { this.speakChapter(); }
      this.setPage(this.currentPage + 1);
    } else if (this.currentIdx < this.params.totalChapters - 1) {
      this.autoContinue = true; this.setChapter(this.currentIdx + 1); this.loadContent();
    } else { this.autoContinue = false; this.isPlaying = false; this.statusMsg = '本书已读完'; }
  }

  private speakChapter(): void {
    const pageText = this.pageContent[this.currentPage] || '';
    if (!pageText) return;
    this.updateAVSession();
    let readChars = 0;
    for (let i = 0; i < this.currentPage; i++) { readChars += (this.pageContent[i] || '').replace(/\s/g, '').length; }
    if (this.tts.isEngineReady()) {
      this.tts.speak(pageText); AVSessionManager.getInstance().setPlaying(true, readChars);
    } else {
      this.tts.init().then(() => { this.tts.speak(pageText); }).catch((e: Error) => {
        this.isPlaying = false; AVSessionManager.getInstance().setPlaying(false, readChars);
      });
    }
  }

  private preloadNextPageText(): void {
    if (this.currentPage < this.totalPages - 1) { const t = this.pageContent[this.currentPage + 1] || ''; if (t) this.tts.preloadNextChunks(t); }
  }

  private calcPageLayout(): void {
    try {
      const disp = display.getDefaultDisplaySync();
      const sw = disp.width / disp.densityPixels;
      const sh = disp.height / disp.densityPixels;
      this.charsPerLine = Math.floor((sw - this.PADDING_H * 2) / this.FONT_SIZE);
      this.linesPerPage = Math.floor((sh - this.statusBarInset - this.PADDING_TOP - this.PADDING_BOTTOM - this.PAGE_INDICATOR_HEIGHT) / this.LINE_HEIGHT) - 1;
    } catch (e) { hilog.error(0x9901, TAG, 'calcPageLayout failed: %s', (e as Error).message); }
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
    if (this.params.bookKey) {
      const chapterName = this.params.chapterList && this.currentIdx < this.params.chapterList.length
        ? (this.params.chapterList[this.currentIdx]?.name || '') : '';
      BookshelfManager.getInstance().updatePositionAndPage(this.params.bookKey, this.currentIdx, chapterName, this.tts.getCurrentChunk(), clamped);
    }
    hilog.info(0x9901, TAG, '[setPage] %d→%d (persisted)', old, clamped);
  }

  private updatePageParas(): void {
    const raw = this.pageContent[this.currentPage] || '';
    const paras = raw.split('\n').filter((s: string) => s.length > 0);
    this.currentPageParas = paras.map((p: string): PagePara => { return { text: p, isReading: false }; });
    this.applyHighlight();
  }

  private applyHighlight(): void {
    const highlightIdx = (this.readingParaIdx >= 0 && this.readingParaIdx < this.currentPageParas.length) ? this.readingParaIdx : -1;
    this.currentPageParas = this.currentPageParas.map((p: PagePara, idx: number): PagePara => { return { text: p.text, isReading: idx === highlightIdx }; });
  }

  private preloadAdjacent(): void {
    preloadAdjacentChapters(this.engine, this.params.sourceCode, this.params.chapterList, this.currentIdx, this.params.totalChapters, this.preloadForward);
  }

  private flipLeft(): void {
    hilog.info(0x9901, TAG, '[flipLeft] page=%d isPlaying=%s', this.currentPage, String(this.isPlaying));
    if (this.currentPage > 0) {
      this.setPage(this.currentPage - 1);
      if (this.isPlaying) { this.speakChapter(); }
    } else if (this.currentIdx > 0) {
      this.setChapter(this.currentIdx - 1); this.preloadForward = false; this.autoContinue = false;
      this.loadContent().then(() => { this.setPage(this.totalPages - 1); if (this.isPlaying) { this.speakChapter(); } })
        .catch(() => { /* 超放宽：翻页加载失败不拒绝用户 */ });
    }
  }

  private flipRight(): void {
    hilog.info(0x9901, TAG, '[flipRight] page=%d/%d isPlaying=%s', this.currentPage, this.totalPages, String(this.isPlaying));
    if (this.currentPage < this.totalPages - 1) {
      this.setPage(this.currentPage + 1);
      if (this.isPlaying) { this.speakChapter(); }
    } else if (this.currentIdx < this.params.totalChapters - 1) {
      this.setChapter(this.currentIdx + 1); this.preloadForward = true; this.autoContinue = false;
      this.loadContent().then(() => { this.setPage(0); if (this.isPlaying) { this.speakChapter(); } })
        .catch(() => { /* 超放宽：翻页加载失败不拒绝用户 */ });
    }
  }
  build() {
    Column() {
      if (this.showSwitchPanel) {
        SwitchSourcePanel({
          bookName: this.params.bookName || '',
          switchLoading: this.switchLoading,
          sourceOptions: this.sourceOptions,
          statusBarInset: this.statusBarInset,
          onClose: () => { this.showSwitchPanel = false; },
          onSelect: (opt: SourceOption, idx: number) => { this.selectSource(opt, idx); }
        })
      } else { this.ReaderContent() }
    }
    .width('100%').height('100%').backgroundColor($r('app.color.bg_main')).expandSafeArea()
  }
  @Builder ReaderContent() {
    Stack() {
      ProgressBar({ active: this.listLoading || this.loading })
      if (this.listLoading) {
        Column() { Text('正在加载目录...').fontSize(LOADING_HINT_FONT_SIZE).fontColor($r('app.color.text_secondary')) }
          .width('100%').height('100%').justifyContent(FlexAlign.Center)
      } else if (this.loading && !this.content) {
        Column() { Text('正在加载...').fontSize(LOADING_HINT_FONT_SIZE).fontColor($r('app.color.text_secondary')) }
          .width('100%').height('100%').justifyContent(FlexAlign.Center)
      } else if (this.params.totalChapters === 0 && !this.content) {
        // 放宽：书源返回0章（无目录），显示中性提示，不弹错误
        // 框架固定：点击空状态区域可切换菜单栏（与有内容时一致）
        Column() { Text('无目录').fontSize(LOADING_HINT_FONT_SIZE).fontColor($r('app.color.text_hint')) }
          .width('100%').height('100%').justifyContent(FlexAlign.Center)
          .onClick(() => { this.showControls = !this.showControls; })
      } else if (this.params.totalChapters > 0 && !this.content && !this.loading) {
        // 放宽：有章节但内容为空（书源返回章节但首章内容抓不到），显示"无章节"
        Column() { Text('无章节').fontSize(LOADING_HINT_FONT_SIZE).fontColor($r('app.color.text_hint')) }
          .width('100%').height('100%').justifyContent(FlexAlign.Center)
          .onClick(() => { this.showControls = !this.showControls; })
      } else if (this.errorMsg) {
        Column({ space: 12 }) {
          Text(this.errorMsg).fontSize(LOADING_HINT_FONT_SIZE).fontColor($r('app.color.danger_red')).textAlign(TextAlign.Center)
          Row({ space: TOP_BAR_PADDING_H }) {
            Button('重试', { type: ButtonType.Normal }).height(36)
              .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
              .onClick(() => { if (this.params.totalChapters === 0) { this.loadChapterList(); } else { this.loadContent(); } })
            Button('换源', { type: ButtonType.Normal }).height(36)
              .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue')).borderRadius(BUTTON_RADIUS)
              .onClick(() => { this.openSwitchPanel(); })
          }
        }.width('100%').height('100%').justifyContent(FlexAlign.Center)
      } else {
        Column() {
          Column() {
            ForEach(this.currentPageParas, (item: PagePara) => {
              Text(item.text).fontSize(24).lineHeight(42)
                .fontColor(item.isReading ? $r('app.color.accent_blue') : $r('app.color.text_primary'))
                .textAlign(TextAlign.Start).width('100%')
            })
          }.padding({ left: 12, right: 12, top: this.statusBarInset + 14, bottom: 8 })
          .width('100%').layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (this.totalPages > 1) {
            Text(`${this.currentPage + 1}/${this.totalPages}`).fontSize(12).fontColor($r('app.color.text_hint'))
              .width('100%').textAlign(TextAlign.Center).margin({ bottom: 16 })
          }
        }.width('100%').height('100%').alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Start)
        .onClick(() => { if (!this.isSwipping) { this.showControls = !this.showControls; } })
        .parallelGesture(
          SwipeGesture({ direction: SwipeDirection.Horizontal })
            .onAction((e: GestureEvent) => {
              this.isSwipping = true; this.showControls = false;
              if (Math.abs(e.angle) < 90) { this.flipLeft(); } else { this.flipRight(); }
              setTimeout(() => { this.isSwipping = false; }, 500);
            })
        )
      }
      if (shouldShowReaderTopBar(this.showControls, this.listLoading, this.loading, this.errorMsg)) {
        Column() {
          Row() {
            Button(BACK_BUTTON_TEXT, { type: ButtonType.Normal })
              .width(BACK_BUTTON_SIZE).height(BACK_BUTTON_SIZE)
              .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_primary')).borderRadius(BUTTON_RADIUS)
              .onClick(() => { router.back({ url: 'pages/MainPage' }); })
            if (shouldShowReaderActionButtons(this.listLoading, this.loading, this.errorMsg)) {
              Button('目录', { type: ButtonType.Normal }).height(40).layoutWeight(1).margin({ left: TOP_BAR_PADDING_H, right: TOP_BAR_PADDING_H })
                .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
                .onClick(() => { this.openChapterList(); })
              Button('换源', { type: ButtonType.Normal }).height(40)
                .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
                .onClick(() => { this.openSwitchPanel(); })
            }
          }.width('100%').padding({ left: TOP_BAR_PADDING_H, right: TOP_BAR_PADDING_H, top: this.statusBarInset })
          if (shouldShowReaderActionButtons(this.listLoading, this.loading, this.errorMsg)) {
            Row() {
              Column() {
                Text(this.params.chapterList?.[this.currentIdx]?.name || '')
                  .fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(1)
                Text(`${this.params.bookName || ''} · ${this.currentIdx + 1}/${this.params.totalChapters}章`)
                  .fontSize(12).fontColor($r('app.color.text_hint')).maxLines(1)
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            }.width('100%').padding({ left: 16, right: 16, top: 4, bottom: 8 })
          }
        }.width('100%').backgroundColor($r('app.color.bg_main'))
        .border({ width: { bottom: 0.5 }, color: $r('app.color.divider') }).position({ x: 0, y: 0 })
      }
      if (this.showControls && this.content && !this.loading) {
        Row() {
          if (this.isPlaying) {
            Button(`${SPEEDS[this.speedIdx]}x`, { type: ButtonType.Normal })
              .width(72).height(44).backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS).fontSize(15)
              .onClick(() => { this.cycleSpeed(); })
            Button('暂停', { type: ButtonType.Normal })
              .layoutWeight(1).height(44).backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS).fontSize(18)
              .margin({ left: TOP_BAR_PADDING_H, right: TOP_BAR_PADDING_H }).enabled(!this.isToggling).onClick(() => { this.togglePlay(); })
            if (this.sleepMinutes > 0) {
              Button(`${this.sleepRemaining}min`, { type: ButtonType.Normal })
                .width(72).height(44).backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue')).borderRadius(BUTTON_RADIUS).fontSize(13)
                .onClick(() => { this.toggleSleepTimer(); })
            } else if (this.sleepMinutes === -1) {
              Button('本节后', { type: ButtonType.Normal })
                .width(72).height(44).backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue')).borderRadius(BUTTON_RADIUS).fontSize(13)
                .onClick(() => { this.toggleSleepTimer(); })
            } else {
              Button('定时', { type: ButtonType.Normal })
                .width(72).height(44).backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
                .onClick(() => { this.toggleSleepTimer(); })
            }
          } else {
            Button('听书', { type: ButtonType.Normal })
              .width('100%').height(44).backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS).fontSize(18)
              .enabled(!this.isToggling).onClick(() => { this.togglePlay(); })
          }
        }.width('100%').justifyContent(FlexAlign.SpaceEvenly).padding({ top: 8, bottom: 32, left: 16, right: 16 })
        .backgroundColor($r('app.color.bg_card')).border({ width: { top: 0.5 }, color: $r('app.color.divider') })
        .position({ x: 0, y: '100%' }).markAnchor({ x: 0, y: '100%' })
      }
      if (this.statusMsg) {
        Text(this.statusMsg).fontSize(13).fontColor($r('app.color.text_secondary')).backgroundColor($r('app.color.bg_main'))
          .padding({ left: 12, right: 12, top: 4, bottom: 4 }).borderRadius(4)
          .position({ x: '50%', y: '100%' }).markAnchor({ x: '50%', y: '100%' }).offset({ y: -70 })
      }
    }.width('100%').height('100%').expandSafeArea()
  }
  private openSwitchPanel(): void {
    if (!this.params.bookKey) { return; }
    this.sourceOptions = this.controls.buildOptions(this.params.bookKey);
    if (!BookshelfManager.getInstance().getItem(this.params.bookKey)) { return; }
    this.showSwitchPanel = true;
    this.controls.autoSearchUnassociated(this.params.bookKey, this.sourceOptions, (idx: number, status: string, isAssociated?: boolean) => {
      this.sourceOptions = SwitchSourceManager.updateSourceStatus(this.sourceOptions, idx, status, isAssociated);
    });
  }
  private async selectSource(opt: SourceOption, idx: number): Promise<void> {
    await this.controls.selectSource(opt, idx, this.params.bookKey, this.sourceOptions,
      (opts: SourceOption[]) => { this.sourceOptions = opts; },
      (bookKey: string, url: string) => { this.switchSource(bookKey, url); },
      () => { this.showSwitchPanel = false; });
  }
  private async switchSource(bookKey: string, newSourceUrl: string): Promise<void> {
    const savedChapterName = this.params.chapterList?.[this.currentIdx]?.name || '';
    await this.controls.switchSource(bookKey, newSourceUrl, this.params.sourceCode, this.params.bookUrl,
      this.currentIdx, this.params.chapterList, savedChapterName, this.isAlive,
      (sourceCode: string, bookUrl: string, chapters: ChapterItem[], total: number) => {
        this.params.sourceCode = sourceCode; this.params.bookUrl = bookUrl;
        this.params.chapterList = chapters; this.params.totalChapters = total;
      },
      (idx: number) => { this.setChapter(idx); },
      () => { this.loadContent(); },
      (loading: boolean) => { this.listLoading = loading; },
      (msg: string) => { this.errorMsg = msg; },
      (msg: string) => { this.statusMsg = msg; });
  }
  private togglePlay() {
    if (this.isToggling) return;
    this.isToggling = true;
    this.controls.togglePlay(this.currentPage, this.pageContent, this.isPlaying,
      (playing: boolean) => {
        this.isPlaying = playing;
        if (!playing) { this.autoContinue = false; this.readingParaIdx = -1; this.showControls = false; }
        else { this.showControls = false; this.updateAVSession(); }
      },
      () => { this.speakChapter(); });
    setTimeout(() => { this.isToggling = false; }, 100);
  }
  private cycleSpeed() { this.controls.cycleSpeed(SPEEDS, this.speedIdx, (idx: number) => { this.speedIdx = idx; }); }
  private updateAVSession(): void {
    this.controls.updateAVSession(this.params.bookName, this.params.chapterList, this.currentIdx, this.pageContent);
  }
  private openChapterList(): void {
    this.controls.openChapterList(this.params.bookUrl, this.params.bookName, this.params.bookKey, this.params.sourceCode, this.currentIdx, this.params.chapterList);
  }
  private toggleSleepTimer(): void {
    if (!this.sleepTimerHelper) return;
    this.sleepTimerHelper.toggle();
    this.sleepMinutes = this.sleepTimerHelper.getMinutes();
    this.sleepRemaining = this.sleepTimerHelper.getRemaining();
  }
  private stopSleepTimer(): void {
    if (!this.sleepTimerHelper) return;
    this.sleepTimerHelper.stop();
    this.sleepMinutes = this.sleepTimerHelper.getMinutes();
    this.sleepRemaining = this.sleepTimerHelper.getRemaining();
  }
}
