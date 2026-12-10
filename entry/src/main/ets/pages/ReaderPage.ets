import { ReaderContentController, ReaderContentHost, ReaderParams, ReaderContentUi } from '../common/reader/ReaderContentController';
import { router, window } from '@kit.ArkUI';
import { TTSManager, TTSState } from '@audiobook/playback-adapter';
import { BookshelfManager } from '../common/bookshelf/BookshelfManager';
import { SleepTimerHelper } from '@audiobook/playback-adapter';
import { startPlaybackHeartbeat, stopPlaybackHeartbeat } from '../common/platform/CrashForensics';
import { AVSessionManager } from '@audiobook/playback-adapter';
import { SourceOption } from '../common/source/SwitchSourceManager';
import { ReaderPageControls } from '../common/reader/ReaderPageControls';
import { PagePara, calcPageLayout, buildPages as buildPagesFn, updatePageParas as updateParasFn,
  speakChapterPage, preloadNextPageText, warmNextChapterFirstPage, NextChapterWarmInput,
  PageState } from '../common/reader/ReaderPageHelper';
import { lineHeightForFontSize, clampFontSize, parseStoredFontSize,
  locatePageByParagraph, captureReadingAnchor, shouldCommitFontSize, READER_FONT_SIZE_KEY } from '@audiobook/reader-core';
import { buildPageSpeechUnits, SpeechUnitPlan, clampSpeedStep, clampSleepMinutes, SPEED_DEFAULT, SLEEP_AFTER_SECTION,
  OnlineTtsConfig, onlineSummaryText } from '@audiobook/playback-core';
import { RULE_MODE_LINE, RULE_MODE_FRAGMENT, RULE_MAX_CHARS, isValidRuleText } from '@audiobook/source-core';
import { addPurifyRule, getUserRuleCount } from '../common/reader/TextPurifySetting';
import { showAlert } from '../common/ui/AlertDialogHelper';
import { pasteboard } from '@kit.BasicServicesKit';
import { ProgressBar } from './components/ProgressBar';
import { SwitchSourcePanel } from './components/SwitchSourcePanel';
import { ReaderTopBar } from './components/ReaderTopBar';
import { ReaderControls } from './components/ReaderControls';
import { OnlineVoicePanel } from './components/OnlineVoicePanel';
import { ReaderStateView } from './components/ReaderStateView';
import { FileLogger, ThemeColors } from '@audiobook/shared-infra';
import { shouldShowReaderOverlay } from '../common/ui/UiVisibility';
import { SwitchUpdate, SwitchUpdateBuffer } from '@audiobook/source-core';
import { TimerRegistry } from '@audiobook/shared-infra';
import { Storage } from '@audiobook/shared-infra';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PAGE_INDICATOR_FONT_SIZE,
  BTN_UNIFORM_RADIUS, PAGE_PADDING, READER_FONT_DEFAULT } from '../common/ui/StyleSpec';

const TAG = 'ReaderPage';
const FONT_COMMIT_DEBOUNCE_MS: number = 200; // 松手静默期：拖动中只预览，静默后一次落盘+重排（简报19 B4）
const SPEED_EPS: number = 0.05; // 语速按 0.1 取整，小于半步即视为没变（不重读当前段）
const SEL_MENU_BTN_HEIGHT: number = 32; // 选中菜单按钮高（菜单本身贴文字，别太厚）
const SEL_MENU_FONT_SIZE: number = 14;

@Entry
@Component
struct ReaderPage {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @State content: string = ''; @State paragraphs: string[] = [];
  @State loading: boolean = true; @State errorMsg: string = '';
  @State statusMsg: string = ''; @State isListening: boolean = false;
  @State speed: number = SPEED_DEFAULT; @State sleepMinutes: number = 0;
  @State sleepRemaining: number = 0; @State showControls: boolean = false;

  @State isAutoSkipping: boolean = false;
  private emptySkipCount: number = 0;
  @State showSwitchPanel: boolean = false;
  /** 面板更新攒批：换源/回放时会有几十上百次回调，逐条 setState 会把 UI 卡住 */
  private switchBatch: SwitchUpdateBuffer = new SwitchUpdateBuffer();
  private timers: TimerRegistry = new TimerRegistry();
  @State sourceOptions: SourceOption[] = [];
  @State switchRefreshing: boolean = false;
  @State switchProbeDone: number = 0; @State switchProbeTotal: number = 0;
  @State currentIdx: number = 0;
  @State isToggling: boolean = false; @State currentPage: number = 0;
  @State totalPages: number = 1; @State statusBarInset: number = 36;
  @State currentPageParas: PagePara[] = []; @State readingParaIdx: number = -1;
  @State isSwipping: boolean = false; @State savedPage: number = 0;
  @State listLoading: boolean = false;
  /** 在线语音参数面板（底部弹层）：草稿在面板里，保存后从下一段起换新参数 */
  @State showOnlinePanel: boolean = false;
  /** 在线语音是否在用 + 控制栏那一行的摘要（音色 · 语速） */
  @State onlineActive: boolean = false; @State onlineSummary: string = '';
  private sleepTimerHelper: SleepTimerHelper | null = null;
  private tts: TTSManager = TTSManager.getInstance();
  private controls: ReaderPageControls = new ReaderPageControls(this.tts);
  private params: ReaderParams = {} as ReaderParams;
  private autoContinue: boolean = false;
  private pageContent: string[] = [];
  @State fontSize: number = READER_FONT_DEFAULT; // 设计27：字号可调（Storage 持久化，16~32 步长2）
  /** 正文长按选中的原文：选中菜单（整段删除/只删这段/复制）直接拿它落规则 */
  @State selText: string = '';
  private selParaIdx: number = -1;
  private committedFont: number = READER_FONT_DEFAULT; // 已落盘字号（提交门基线，区别于实时预览的 fontSize）
  private ttsPageStartPara: number = 0; // 当前朗读页的全局起始段（字号重排后高亮换算基准）
  private readonly PADDING_H: number = 12; private readonly INDENT_CHARS: number = 2;
  private readonly PADDING_TOP: number = 14; private readonly PADDING_BOTTOM: number = 8;
  private readonly PAGE_INDICATOR_HEIGHT: number = 32;
  private charsPerLine: number = 38; private linesPerPage: number = 20;
  private isAlive: boolean = true; private preloadForward: boolean = true;
  private lastPreloadedPage: number = -1; // 上次触发预读的页码（审计A4：防同一页重复切分）
  private warmedNextCh: number = -1; // 已预热过「下一章首页」的章号（章末一次即可，避免反复分页）
  private pageState: PageState = { paragraphs: [], pageContent: [], pageParaStart: [], totalPages: 0 };
  private contentController: ReaderContentController = new ReaderContentController(new ReaderContentHostImpl(this));

  async aboutToAppear() {
    startPlaybackHeartbeat((): string => {
      if (!this.tts.isCurrentlyListening()) { return ''; }
      return `listening chunk=${this.tts.getCurrentChunk()}/${this.tts.getTotalChunks()}`;
    });
    // 设计27：字号从 Storage 读（非法/越界回落默认 24；prefs 未就绪 → 默认）
    this.fontSize = parseStoredFontSize(
      Storage.getInstance().get(READER_FONT_SIZE_KEY, String(READER_FONT_DEFAULT)));
    this.committedFont = this.fontSize; // 预览基线 = 启动落盘值
    this.sleepTimerHelper = new SleepTimerHelper({
      onTick: (remaining: number): void => { this.sleepRemaining = remaining; },
      onExpire: (): void => {
        this.autoContinue = false; this.tts.pause(); this.tts.clear();
        this.isListening = false; this.statusMsg = '定时结束';
        this.sleepMinutes = 0; this.sleepRemaining = 0;
        AVSessionManager.getInstance().setPlaying(false).catch((e: Error) => {
          FileLogger.getInstance().logCritical(TAG, `[onExpire] setPlaying(false) failed: ${e.message}`);
        });
      }
    });
    const args = router.getParams() as ReaderParams;
    if (args) {
      this.params = args; this.currentIdx = args.chapterIndex;
      this.savedPage = args.startPage || 0; this.calcPageLayout();
      if (args.chapterList && args.chapterList.length > 0) { this.loadContent(); }
      else { this.loading = false; this.loadChapterList(); }
    } else { this.loading = false; this.loadChapterList(); }
    // 语速：引擎落盘值是唯一真源，按 0.1 精度回填滑杆（旧版是 1.0/1.5/2.0 三档）
    this.speed = clampSpeedStep(this.tts.getSpeed());
    this.syncOnlineSummary();
    try {
      const win = await window.getLastWindow(getContext(this));
      this.statusBarInset = px2vp(win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height);
      this.calcPageLayout();
    } catch (e) { hilog.error(0x9901, TAG, 'getWindowAvoidArea failed: %s', (e as Error).message); }
    this.tts.onStateChange((state: TTSState) => {
      FileLogger.getInstance().log(TAG, `[onStateChange] isListening=${state.isListening} chunk=${state.currentChunk}/${state.totalChunks}`);
      this.isListening = state.isListening;
      // TTS 首次 init 之后在线通道才建起来（aboutToAppear 时可能还没 init），这里每次都同步一下，
      // 否则起播后控制栏仍会显示「语速」行、拿不到在线语音入口。
      this.syncOnlineSummary();
      if (state.isListening) {
        // 朗读中的 chunks 是字号变化前"旧页"的段落：全局段 = 朗读页起始段 + 页内段下标，
        // 再换算到当前（可能已重排）页的局部下标 → 字号变了正在读的段仍保持高亮（设计27）
        this.readingParaIdx = this.ttsPageStartPara + this.tts.getCurrentParagraphIdx()
          - (this.pageState.pageParaStart[this.currentPage] || 0);
        this.applyHighlight();
        // 页末 speakPreloaded 必失败 → 回落 speakChapter 重读刚读完的当前页（整页复读）。
        // lastPreloadedPage 去重，避免每次状态变化都重切下一页。
        if (state.currentChunk >= Math.max(0, state.totalChunks - 2) && this.lastPreloadedPage !== this.currentPage) {
          this.lastPreloadedPage = this.currentPage;
          this.preloadNextPageText();
          this.warmNextChapterPage();
        }
      } else { this.readingParaIdx = -1; this.applyHighlight(); }
    });
    this.tts.onChapterComplete(() => {
      FileLogger.getInstance().log(TAG, `[onChapterComplete] → handlePageComplete currentPage=${this.currentPage}/${this.totalPages} currentIdx=${this.currentIdx}/${this.params.totalChapters} isListening=${this.isListening} autoContinue=${this.autoContinue}`);
      this.handlePageComplete();
    });
    this.tts.onAbort((reason: string) => {
      FileLogger.getInstance().logCritical(TAG, `[TTS abort] ${reason}`);
      this.isListening = false; this.statusMsg = `朗读已停止：${reason}`;
      AVSessionManager.getInstance().setPlaying(false).catch((e: Error) => {
        FileLogger.getInstance().logCritical(TAG, `[abort] setPlaying(false) failed: ${e.message}`);
      });
    });
    AVSessionManager.getInstance().onChapterNavigate(() => { this.nextChapter(); }, () => { this.prevChapter(); });
  }

  /** ReaderContentHost：把页面状态与设备编排暴露给 Controller，Controller 不碰组件树 */
  ui(): ReaderContentUi { return this; }
  readerParams(): ReaderParams { return this.params; }
  readerControls(): ReaderPageControls { return this.controls; }
  isPageAlive(): boolean { return this.isAlive; }
  getAutoContinue(): boolean { return this.autoContinue; }
  setAutoContinue(v: boolean): void { this.autoContinue = v; }
  getEmptySkipCount(): number { return this.emptySkipCount; }
  setEmptySkipCount(v: number): void { this.emptySkipCount = v; }
  completePageNow(): void { this.handlePageComplete(); }
  buildPagesAndSetPage(savedPage: number): void {
    this.buildPages(); this.setPage(Math.min(savedPage, Math.max(0, this.totalPages - 1))); this.savedPage = 0;
  }
  preloadAdjacentNow(): void { this.preloadAdjacent(); }
  updateAVSessionNow(): void { this.updateAVSession(); }
  speakChapterNow(): void { this.speakChapter(); }
  stopPlaybackBeforeLoad(): void { this.tts.pause(); this.tts.clear(); }
  getSwitchBatch(): SwitchUpdateBuffer { return this.switchBatch; }
  getTimers(): TimerRegistry { return this.timers; }

  private async loadChapterList(): Promise<void> {
    return this.contentController.loadChapterList();
  }

  onPageShow(): void {
    FileLogger.getInstance().log(TAG, `onPageShow bookKey=${this.params.bookKey} currentIdx=${this.currentIdx} isListening=${this.isListening}`);
    // 设置页可能改了音色/开关，回阅读页同步控制栏那一行
    this.syncOnlineSummary();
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
  setChapter(idx: number): void {
    const clamped = Math.max(0, Math.min(idx, Math.max(0, this.params.totalChapters - 1)));
    FileLogger.getInstance().log(TAG, `[setChapter] ${this.currentIdx}→${clamped} (req=${idx})`);
    this.currentIdx = clamped; this.savedPage = 0;
    this.warmedNextCh = -1; // 换章后「下一章首页」要重新预热
    if (this.params.bookKey) {
      const chapterName = this.params.chapterList && clamped < this.params.chapterList.length
        ? (this.params.chapterList[clamped]?.name || '') : '';
      BookshelfManager.getInstance().updatePositionAndPage(this.params.bookKey, clamped, chapterName, 0, 0);
    }
  }
  private nextChapter(): void {
    this.contentController.nextChapter();
  }
  private prevChapter(): void {
    this.contentController.prevChapter();
  }
  onBackPress(): boolean {
    FileLogger.getInstance().log(TAG, `[onBackPress] showSwitchPanel=${this.showSwitchPanel} showControls=${this.showControls} isListening=${this.isListening} ch=${this.currentIdx} page=${this.currentPage}/${this.totalPages}`);
    if (this.showOnlinePanel) { this.showOnlinePanel = false; return true; }
    if (this.showSwitchPanel) { this.showSwitchPanel = false; return true; }
    if (this.showControls) { this.showControls = false; return true; }
    if (this.isListening) { this.togglePlay(); return true; }
    return false;
  }
  aboutToDisappear() {
    stopPlaybackHeartbeat();
    FileLogger.getInstance().log(TAG, `[aboutToDisappear] isAlive→false ch=${this.currentIdx} isListening=${this.isListening}`);
    this.isAlive = false; this.stopSleepTimer();
    this.timers.cancelAll();
    this.tts.onChapterComplete(() => {}); this.tts.onStateChange(() => {});
    this.tts.onAbort(() => {});
    AVSessionManager.getInstance().clearChapterNavigate();
  }

  async loadContent() {
    return this.contentController.loadContent();
  }

  private handlePageComplete(): void {
    if (this.sleepMinutes === SLEEP_AFTER_SECTION) {
      this.autoContinue = false; this.stopSleepTimer(); this.tts.pause(); this.tts.clear();
      this.isListening = false; this.statusMsg = '本节已播完，定时停止';
      AVSessionManager.getInstance().setPlaying(false).catch((e: Error) => {
        FileLogger.getInstance().logCritical(TAG, `[handlePageComplete] setPlaying(false) failed: ${e.message}`);
      });
      return;
    }
    if (this.currentPage < this.totalPages - 1) {
      this.isListening = true;
      // 旧序是「先读后翻」：预读失效时 speakChapter 读的是刚读完的当前页（整页复读），
      // 且 ttsPageStartPara 用 currentPage+1 计算、翻页后基准错位一页。
      const nextPageIdx: number = this.currentPage + 1;
      this.setPage(nextPageIdx, 0); // 书签直接写新页第0段（读的就是新页）
      this.ttsPageStartPara = this.pageState.pageParaStart[nextPageIdx] || 0;
      const pageToken: string = `${this.currentIdx}:${nextPageIdx}`;
      if (!this.tts.speakPreloadedWithToken(pageToken)) { this.speakChapter(); }
    } else if (this.currentIdx < this.params.totalChapters - 1) {
      this.autoContinue = true; this.setChapter(this.currentIdx + 1); this.loadContent();
    } else {
      this.autoContinue = false; this.isListening = false; this.statusMsg = '本书已读完';
      this.tts.pause(); this.tts.clear();
      AVSessionManager.getInstance().setPlaying(false).catch((e: Error) => {
        FileLogger.getInstance().logCritical(TAG, `[handlePageComplete] setPlaying(false) failed: ${e.message}`);
      });
    }
  }

  private speakChapter(): void {
    this.ttsPageStartPara = this.pageState.pageParaStart[this.currentPage] || 0; // 朗读文本=当前页（onStateChange 同步触发前先记基准）
    FileLogger.getInstance().log(TAG, `[speakChapter] ch=${this.currentIdx} page=${this.currentPage}/${this.totalPages} paras=${this.pageContent?.length || 0}`);
    const started: boolean = speakChapterPage(this.tts, this.controls, this.pageContent, this.currentPage,
      this.params.bookName, this.params.chapterList, this.currentIdx, this.INDENT_CHARS);
    if (!started) {
      // 这页只有分隔线/页码（没有可朗读段落）：不发请求也不朗读，按「本页读完」继续下一页。
      // 不跳的话在线通道连请求都不会发，朗读会静默停在这里。
      FileLogger.getInstance().logCritical(TAG,
        `[speakChapter] no speakable unit → skip page ${this.currentPage}/${this.totalPages}`);
      this.handlePageComplete();
    }
  }
  private preloadNextPageText(): void { preloadNextPageText(this.tts, this.pageContent, this.currentPage, this.totalPages, this.currentIdx, this.INDENT_CHARS); }
  /** 章末：本页是本章最后一页时，顺手把下一章首页的音频也预热掉（翻章不再等首次合成）。 */
  private warmNextChapterPage(): void {
    if (this.currentPage !== this.totalPages - 1) { return; }
    if (this.currentIdx >= this.params.totalChapters - 1) { return; }
    if (this.warmedNextCh === this.currentIdx) { return; }
    this.warmedNextCh = this.currentIdx;
    const input: NextChapterWarmInput = {
      sourceCode: this.params.sourceCode, chapterList: this.params.chapterList,
      bookKey: this.params.bookKey, bookUrl: this.params.bookUrl,
      currentIdx: this.currentIdx, totalChapters: this.params.totalChapters,
      charsPerLine: this.charsPerLine, linesPerPage: this.linesPerPage, indentChars: this.INDENT_CHARS,
    };
    warmNextChapterFirstPage(this.tts, input);
  }
  /** 翻页朗读明路统一封装：先记朗读页全局起始段再 flipToPage（设计27：重排后高亮换算基准） */
  private flipTtsToPage(): void {
    this.ttsPageStartPara = this.pageState.pageParaStart[this.currentPage] || 0;
    const plan: SpeechUnitPlan = buildPageSpeechUnits(this.pageContent, this.currentPage, this.INDENT_CHARS);
    if (plan.units.length === 0) {
      // 手动翻到只有符号的页（分隔线、插图页）：不发请求也不朗读，并把上一页的声音停掉 ——
      // 不停止的话旧 chunks 会继续读完，听得见的声音和眼睛看到的页面不是同一页。
      FileLogger.getInstance().logCritical(TAG, `[flipToPage] no speakable unit → stop on page ${this.currentPage}`);
      this.tts.stopOnly();
      this.isListening = false; this.readingParaIdx = -1; this.applyHighlight();
      AVSessionManager.getInstance().setPlaying(false).catch((e: Error) => {
        FileLogger.getInstance().logCritical(TAG, `[flipToPage] setPlaying(false) failed: ${e.message}`);
      });
      return;
    }
    this.tts.flipToPage(plan);
  }
  /**
   * 设计27/简报19 B4：字号提交拆两步 — 拖动中轻量预览，松手后重提交。
   * setFontSizePreview（轻）：仅更新 @State fontSize，正文按新字号即时渲染（UI 系统自动），
   * 不落盘不重排不打日志（拖动中 FileLogger 写文件会卡）。
   * commitFontSize（重）：整章重排 + 段落锚点定位回当前阅读段 + 落盘。
   * 朗读不中断：TTS chunks 是按段落切的文本，与渲染字号无关；当前页文本不动，
   * 只刷新预读队列（旧布局 nextChunks 已过时）。
   */
  private handleFontSizeChange(size: number): void {
    this.setFontSizePreview(size);
    this.scheduleFontCommit(size);
  }
  private setFontSizePreview(size: number): void {
    const next = clampFontSize(size);
    if (next === this.fontSize) { return; }
    this.fontSize = next;
  }
  private scheduleFontCommit(size: number): void {
    this.timers.after('fontCommit', FONT_COMMIT_DEBOUNCE_MS, (): void => {
      if (!this.isAlive) { return; }
      this.commitFontSize(size);
    });
  }
  private commitFontSize(size: number): void {
    const next = clampFontSize(size);
    if (!shouldCommitFontSize(next, this.committedFont)) { return; } // 提交门：预览值即已提交值 → 不落盘不重排
    FileLogger.getInstance().log(TAG, `[commitFontSize] ${this.fontSize}→${next} page=${this.currentPage}/${this.totalPages} readingPara=${this.readingParaIdx} anchorBase=${this.pageState.pageParaStart[this.currentPage] || 0}`);
    const anchor = captureReadingAnchor(this.pageState.pageParaStart, this.currentPage, this.readingParaIdx);
    this.fontSize = next;
    this.calcPageLayout();
    this.buildPages();
    const newPage = locatePageByParagraph(this.pageState.pageParaStart, anchor);
    // 高亮段锚定到新页局部下标（暂停态保持无高亮）
    this.readingParaIdx = this.readingParaIdx >= 0
      ? anchor - (this.pageState.pageParaStart[newPage] || 0) : -1;
    this.setPage(newPage);
    // 正在朗读时直接按新页重读一次（重读量=当前页），比"继续读旧 chunks 再消费新预读"可控。
    if (this.isListening) {
      this.tts.clearPreload();
      this.speakChapter();
    } else {
      this.preloadNextPageText();
    }
    this.committedFont = next;
    Storage.getInstance().put(READER_FONT_SIZE_KEY, String(next)); // 松手防抖到期落盘（杀App重开保持）
  }
  private calcPageLayout(): void {
    const result = calcPageLayout(this.statusBarInset, this.fontSize, lineHeightForFontSize(this.fontSize),
      this.PADDING_H, this.PADDING_TOP, this.PADDING_BOTTOM, this.PAGE_INDICATOR_HEIGHT);
    this.charsPerLine = result.charsPerLine;
    this.linesPerPage = result.linesPerPage;
  }
  private buildPages(): void {
    this.pageState.paragraphs = this.paragraphs;
    buildPagesFn(this.pageState, this.paragraphs, this.charsPerLine, this.linesPerPage, this.INDENT_CHARS);
    this.pageContent = this.pageState.pageContent; this.totalPages = this.pageState.totalPages;
  }
  private setPage(page: number, bookmarkChunk: number = -1): void {
    this.currentPage = Math.max(0, Math.min(page, Math.max(0, this.totalPages - 1))); this.updatePageParas();
    this.lastPreloadedPage = -1; // 换页后允许重新预读下一页
    if (this.params.bookKey) {
      const cn = this.params.chapterList && this.currentIdx < this.params.chapterList.length ? (this.params.chapterList[this.currentIdx]?.name || '') : '';
      // bookmarkChunk>=0 时显式指定（翻页瞬间 TTS 的 chunk 还停在上页末段，直接取会写错）
      const chunk: number = bookmarkChunk >= 0 ? bookmarkChunk : this.tts.getCurrentChunk();
      BookshelfManager.getInstance().updatePositionAndPage(this.params.bookKey, this.currentIdx, cn, chunk, this.currentPage);
    }
  }
  private updatePageParas(): void { this.currentPageParas = updateParasFn(this.pageContent, this.currentPage, this.readingParaIdx); }
  private applyHighlight(): void {
    const hi = (this.readingParaIdx >= 0 && this.readingParaIdx < this.currentPageParas.length) ? this.readingParaIdx : -1;
    this.currentPageParas = this.currentPageParas.map((p: PagePara, idx: number): PagePara => { return { text: p.text, isReading: idx === hi }; });
  }
  private preloadAdjacent(): void { this.controls.preloadAdjacent(this.params.sourceCode, this.params.chapterList, this.currentIdx, this.params.totalChapters, this.preloadForward); }
  private flipLeft(): void {
    if (!this.isListening) {
      if (this.currentPage > 0) { this.setPage(this.currentPage - 1); return; }
      if (this.currentIdx > 0) {
        this.setChapter(this.currentIdx - 1); this.preloadForward = false; this.autoContinue = false;
        this.loadContent().then(() => { this.setPage(this.totalPages - 1); }).catch(() => {});
      }
      return;
    }
    if (this.currentPage > 0) {
      this.setPage(this.currentPage - 1);
      this.flipTtsToPage();
      this.updateAVSession();
    } else if (this.currentIdx > 0) {
      const wasListening = this.isListening;
      this.tts.stopOnly();
      this.setChapter(this.currentIdx - 1); this.preloadForward = false; this.autoContinue = false;
      this.loadContent().then(() => {
        this.setPage(this.totalPages - 1);
        if (wasListening) { this.flipTtsToPage(); }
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
      this.flipTtsToPage();
      this.updateAVSession();
    } else if (this.currentIdx < this.params.totalChapters - 1) {
      const wasListening = this.isListening;
      this.tts.stopOnly();
      this.setChapter(this.currentIdx + 1); this.preloadForward = true; this.autoContinue = false;
      this.loadContent().then(() => {
        this.setPage(0);
        if (wasListening) { this.flipTtsToPage(); }
      }).catch(() => {});
    }
  }

  /**
   * 正文长按选中菜单。用自定义菜单替掉系统菜单，所以「复制」要自己带上，
   * 另两个动作直接把选中的文字落成净化规则（user rules 见 source-core/PurifyRules）。
   */
  @Builder
  PurifySelMenu() {
    Row({ space: 2 }) {
      Button($r('app.string.purify_rule_mode_line'), { type: ButtonType.Normal })
        .height(SEL_MENU_BTN_HEIGHT).fontSize(SEL_MENU_FONT_SIZE).padding({ left: 10, right: 10 })
        .backgroundColor(Color.Transparent).fontColor(this.themeColors.accent)
        .onClick(() => { this.applySelectionRule(RULE_MODE_LINE); })
      Button($r('app.string.purify_rule_mode_fragment'), { type: ButtonType.Normal })
        .height(SEL_MENU_BTN_HEIGHT).fontSize(SEL_MENU_FONT_SIZE).padding({ left: 10, right: 10 })
        .backgroundColor(Color.Transparent).fontColor(this.themeColors.accent)
        .onClick(() => { this.applySelectionRule(RULE_MODE_FRAGMENT); })
      Button($r('app.string.purify_rule_copy'), { type: ButtonType.Normal })
        .height(SEL_MENU_BTN_HEIGHT).fontSize(SEL_MENU_FONT_SIZE).padding({ left: 10, right: 10 })
        .backgroundColor(Color.Transparent).fontColor(this.themeColors.textPrimary)
        .onClick(() => { this.copySelection(); })
    }
    .padding({ left: 4, right: 4, top: 2, bottom: 2 })
    .backgroundColor(this.themeColors.bgCard)
    .borderRadius(BTN_UNIFORM_RADIUS)
  }

  /** 长按选中：只记原文；取消选择(0,0) 不清空 —— 菜单点击可能晚于选择收起 */
  private captureSelection(idx: number, start: number, end: number): void {
    const paras: PagePara[] = this.currentPageParas;
    if (idx < 0 || idx >= paras.length) { return; }
    const raw: string = paras[idx].text;
    const s: number = Math.max(0, Math.min(start, raw.length));
    const e: number = Math.max(0, Math.min(end, raw.length));
    if (e <= s) { return; }
    this.selParaIdx = idx;
    this.selText = raw.substring(s, e);
  }

  private copySelection(): void {
    const text: string = this.selText;
    if (!text) { return; }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data).catch((e: Error) => {
        FileLogger.getInstance().logCritical(TAG, `[copy] setData failed: ${e.message}`);
      });
    } catch (e) {
      FileLogger.getInstance().logCritical(TAG, `[copy] createData failed: ${(e as Error).message}`);
    }
  }

  /**
   * 选中 → 净化规则。整段删除 = 该自然段整段消失；只删这段 = 只抹掉这几个字。
   * 朗读中不重排（重排会打断当前段），提示下次加载生效；未朗读时按原页码重新加载，当场看效果。
   */
  private applySelectionRule(mode: string): void {
    const raw: string = this.selText;
    if (!isValidRuleText(raw)) {
      if (raw.trim().length > 0) {
        showAlert('规则无效', `• 最多 ${RULE_MAX_CHARS} 个字\n• 纯标点不能作为规则`, '知道了', () => {});
      }
      return;
    }
    addPurifyRule(raw, mode);
    // 副标题数的是自定义规则条数（内置词固定 38 条，不算进来）
    const customCount: number = getUserRuleCount();
    AppStorage.setOrCreate('purifyRuleCount', customCount);
    this.selText = '';
    FileLogger.getInstance().log(TAG,
      `[purifyRule] add mode=${mode} chars=${raw.length} para=${this.selParaIdx} custom=${customCount} ch=${this.currentIdx} listening=${this.isListening}`);
    if (this.isListening) {
      showAlert('已加入净化规则', '正在朗读，规则会在换页或重进本章后生效。', '知道了', () => {});
      return;
    }
    this.savedPage = this.currentPage;
    this.loadContent().catch((e: Error) => {
      FileLogger.getInstance().logCritical(TAG, `[purifyRule] reload failed: ${e.message}`);
    });
  }

  build() {
    Column() {
      if (this.showSwitchPanel) {
        SwitchSourcePanel({
          bookName: this.params.bookName || '',
          sourceOptions: this.sourceOptions, statusBarInset: this.statusBarInset,
          refreshing: this.switchRefreshing,
          probeDone: this.switchProbeDone, probeTotal: this.switchProbeTotal,
          onClose: () => { this.showSwitchPanel = false; },
          onSelect: (opt: SourceOption) => { this.selectSource(opt); },
          onRefreshCache: () => { this.refreshSwitchCache(); }
        })
      } else { this.ReaderContent() }
    }.width('100%').height('100%').backgroundColor(this.themeColors.bgMain).expandSafeArea()
  }
  @Builder ReaderContent() {
    Stack() {
      ProgressBar({ active: !this.isAutoSkipping && (this.listLoading || this.loading) })
      // 自动跳空章期间不渲染覆盖层（否则每跳一章闪一次 —— 真机实测 5.6 秒闪 63 次）
      if (shouldShowReaderOverlay(this.isAutoSkipping, this.listLoading, this.content, this.errorMsg)) {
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
            ForEach(this.currentPageParas, (item: PagePara, idx: number) => {
              Text(item.text).fontSize(this.fontSize).lineHeight(lineHeightForFontSize(this.fontSize))
                .fontColor(item.isReading ? this.themeColors.accent : this.themeColors.textPrimary)
                .textAlign(TextAlign.Start).width('100%')
                // 长按选中正文 → 自带菜单换成「整段删除 / 只删这段 / 复制」，选中即建净化规则
                .copyOption(CopyOptions.LocalDevice)
                .onTextSelectionChange((start: number, end: number) => { this.captureSelection(idx, start, end); })
                .bindSelectionMenu(TextSpanType.TEXT, this.PurifySelMenu, TextResponseType.LONG_PRESS)
            })
          }.padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: this.statusBarInset + 20, bottom: 16 })
          .width('100%').layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (this.totalPages > 1) {
            Text(`${this.currentPage + 1}/${this.totalPages}`).fontSize(PAGE_INDICATOR_FONT_SIZE).fontColor(this.themeColors.textHint)
              .width('100%').textAlign(TextAlign.Center).margin({ bottom: 20 })
          }
        }.width('100%').height('100%').alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Start)
        .onClick(() => { if (!this.isSwipping) { this.showControls = !this.showControls; } })
        .parallelGesture(SwipeGesture({ direction: SwipeDirection.Horizontal }).onAction((e: GestureEvent) => {
          this.isSwipping = true; this.showControls = false;
          if (Math.abs(e.angle) < 90) { this.flipLeft(); } else { this.flipRight(); }
          this.timers.after('swipeReset', 500, (): void => { this.isSwipping = false; });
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
        isListening: this.isListening, isToggling: this.isToggling, speed: this.speed,
        sleepMinutes: this.sleepMinutes, sleepRemaining: this.sleepRemaining,
        onlineActive: this.onlineActive, onlineSummary: this.onlineSummary,
        onSpeedChange: (v: number, commit: boolean) => { this.handleSpeedChange(v, commit); },
        onSleepChange: (v: number, commit: boolean) => { this.handleSleepChange(v, commit); },
        onTogglePlay: () => { this.togglePlay(); },
        onOpenOnline: () => { this.openOnlinePanel(); },
        fontSize: this.fontSize,
        onFontSizeChange: (v: number) => { this.handleFontSizeChange(v); }
      })
      if (this.showOnlinePanel) {
        OnlineVoicePanel({
          cfg: this.tts.getOnlineConfig(),
          onClose: () => { this.showOnlinePanel = false; },
          onSave: (cfg: OnlineTtsConfig) => { this.applyOnlineVoice(cfg); }
        })
      }
    }.width('100%').height('100%').expandSafeArea()
  }
  private openSwitchPanel(): void {
    this.contentController.openSwitchPanel();
  }

  private async refreshSwitchCache(): Promise<void> {
    return this.contentController.refreshSwitchCache();
  }

  private queueSwitchUpdate(url: string, status: string, isAssociated: boolean, chapterCount: number, lastChapter: string): void {
    this.contentController.queueSwitchUpdate(url, status, isAssociated, chapterCount, lastChapter);
  }

  private flushSwitchUpdates(): void {
    this.contentController.flushSwitchUpdates();
  }

  private replaySwitchUpdates(bookKey: string): void {
    this.contentController.replaySwitchUpdates(bookKey);
  }

  private applySwitchUpdate(u: SwitchUpdate): void {
    this.contentController.applySwitchUpdate(u);
  }

  private markSwitchMiss(url: string): void {
    this.contentController.markSwitchMiss(url);
  }
  private async selectSource(opt: SourceOption): Promise<void> {
    return this.contentController.selectSource(opt);
  }
  private async switchSource(bookKey: string, newSourceUrl: string): Promise<void> {
    return this.contentController.switchSource(bookKey, newSourceUrl);
  }
  private togglePlay() {
    if (this.isToggling) return; this.isToggling = true;
    this.controls.togglePlay(this.currentPage, this.pageContent, this.isListening,
      (listening: boolean) => {
        this.isListening = listening;
        if (!listening) { this.autoContinue = false; this.readingParaIdx = -1; this.showControls = false; }
        else { this.showControls = false; this.updateAVSession(); }
      }, () => { this.speakChapter(); });
    this.timers.after('toggleReset', 100, (): void => { this.isToggling = false; });
  }
  /**
   * 语速：拖动中只更新行尾标签（轻），松手/点击才落到引擎（重）。
   * 引擎 setSpeed 会落盘并重读当前段，拖动中逐帧调用会不停打断朗读。
   */
  private handleSpeedChange(value: number, commit: boolean): void {
    const next: number = clampSpeedStep(value);
    if (next !== this.speed) { this.speed = next; }
    if (!commit || Math.abs(next - this.tts.getSpeed()) < SPEED_EPS) { return; }
    this.tts.setSpeed(next);
  }
  /** 控制栏「在线语音」那一行：开关态与摘要都从引擎取（设置页改完回来也对得上） */
  private syncOnlineSummary(): void {
    this.onlineActive = this.tts.isOnlineActive();
    this.onlineSummary = this.onlineActive ? onlineSummaryText(this.tts.getOnlineConfig()) : '';
  }
  /** 只有在线通道在用才给参数入口；系统引擎没有音色/音调这些可调项 */
  private openOnlinePanel(): void {
    if (!this.tts.isOnlineActive()) { return; }
    this.showOnlinePanel = true;
  }
  /**
   * 面板保存：参数就地生效 —— 当前段不打断，紧跟其后的几段用新参数重新预取。
   * 不重排、不重读、不换页，正在听的位置一点不动。
   */
  private applyOnlineVoice(cfg: OnlineTtsConfig): void {
    this.showOnlinePanel = false;
    this.tts.applyOnlineConfigLive(cfg).then(() => {
      this.syncOnlineSummary();
      const c: OnlineTtsConfig = this.tts.getOnlineConfig();
      FileLogger.getInstance().log(TAG,
        `[onlineVoice] saved voice=${c.voice} style=${c.style} speed=${c.speed} pitch=${c.pitch} volume=${c.volume} prefetch=${c.prefetch} ch=${this.currentIdx} listening=${this.isListening}`);
    }).catch((e: Error) => {
      FileLogger.getInstance().logCritical(TAG, `[onlineVoice] apply failed: ${e.message}`);
    });
  }
  private updateAVSession(): void { this.controls.updateAVSession(this.params.bookName, this.params.chapterList, this.currentIdx, this.pageContent); }
  private openChapterList(): void { this.controls.openChapterList(this.params.bookUrl, this.params.bookName, this.params.bookKey, this.params.sourceCode, this.currentIdx, this.params.chapterList); }
  /**
   * 定时：拖动中只改行尾数值，松手/点击才真正起倒计时（-1=本节后，0=关闭）。
   * 落值会先撤旧 interval 再起新的，拖动中逐帧落值等于把倒计时一直拨回起点。
   */
  private handleSleepChange(value: number, commit: boolean): void {
    const next: number = clampSleepMinutes(value);
    this.sleepMinutes = next;
    this.sleepRemaining = next > 0 ? next : 0;
    if (!commit || !this.sleepTimerHelper) { return; }
    this.sleepTimerHelper.setMinutes(next);
  }
  private stopSleepTimer(): void {
    if (!this.sleepTimerHelper) return;
    this.sleepTimerHelper.stop();
    this.sleepMinutes = this.sleepTimerHelper.getMinutes(); this.sleepRemaining = this.sleepTimerHelper.getRemaining();
  }
}

/** ArkUI struct 不能 implements 接口，用适配类把页面包装成 Controller 的宿主。 */
class ReaderContentHostImpl implements ReaderContentHost {
  private page: ReaderPage;

  constructor(page: ReaderPage) { this.page = page; }

  ui(): ReaderContentUi { return this.page as ReaderContentUi; }
  readerParams(): ReaderParams { return this.page.readerParams(); }
  readerControls(): ReaderPageControls { return this.page.readerControls(); }
  isPageAlive(): boolean { return this.page.isPageAlive(); }
  getAutoContinue(): boolean { return this.page.getAutoContinue(); }
  setAutoContinue(v: boolean): void { this.page.setAutoContinue(v); }
  getEmptySkipCount(): number { return this.page.getEmptySkipCount(); }
  setEmptySkipCount(v: number): void { this.page.setEmptySkipCount(v); }
  setChapter(idx: number): void { this.page.setChapter(idx); }
  completePageNow(): void { this.page.completePageNow(); }
  buildPagesAndSetPage(savedPage: number): void { this.page.buildPagesAndSetPage(savedPage); }
  preloadAdjacentNow(): void { this.page.preloadAdjacentNow(); }
  updateAVSessionNow(): void { this.page.updateAVSessionNow(); }
  speakChapterNow(): void { this.page.speakChapterNow(); }
  stopPlaybackBeforeLoad(): void { this.page.stopPlaybackBeforeLoad(); }
  getSwitchBatch(): SwitchUpdateBuffer { return this.page.getSwitchBatch(); }
  getTimers(): TimerRegistry { return this.page.getTimers(); }
}
