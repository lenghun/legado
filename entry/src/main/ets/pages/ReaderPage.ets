import { router, window } from '@kit.ArkUI';
import { BookSourceEngine, ChapterItem } from '../common/BookSourceEngine';
import { TTSManager, TTSState } from '../common/TTSManager';
import { BookshelfManager } from '../common/BookshelfManager';
import { sanitizeChapterHtml } from '../common/HtmlSanitizer';
import { emptyContentHint } from '../common/ContentRuleSupport';
import { validateChapterText, isExternalLinkOnly } from '../common/ContentValidator';
import { decideEmptyChapterAction, MAX_EMPTY_SKIP } from '../common/ReadingFlow';
import { SleepTimerHelper } from '../common/SleepTimerHelper';
import { ContentCache } from '../common/ContentCache';
import { startPlaybackHeartbeat, stopPlaybackHeartbeat } from '../common/CrashForensics';
import { AVSessionManager } from '../common/AVSessionManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { SwitchSourceManager, SourceOption, sortSourceOptionsFlocked } from '../common/SwitchSourceManager';
import { loadChapterListWithFallback } from '../common/ChapterListLoader';
import { ReaderPageControls } from '../common/ReaderPageControls';
import { PagePara, calcPageLayout, buildPages as buildPagesFn, updatePageParas as updateParasFn,
  preloadAdjacent as preloadAdjacentFn, speakChapterPage, preloadNextPageText,
  PageState, lineHeightForFontSize, clampFontSize, parseStoredFontSize,
  locatePageByParagraph, captureReadingAnchor, shouldCommitFontSize, READER_FONT_SIZE_KEY } from '../common/ReaderPageHelper';
import { ProgressBar } from './components/ProgressBar';
import { SwitchSourcePanel } from './components/SwitchSourcePanel';
import { ReaderTopBar } from './components/ReaderTopBar';
import { ReaderControls } from './components/ReaderControls';
import { ReaderStateView } from './components/ReaderStateView';
import { FileLogger } from '../common/FileLogger';
import { shouldShowReaderOverlay } from '../common/UiVisibility';
import { TimerRegistry } from '../common/TimerRegistry';
import { Storage } from '../common/Storage';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PAGE_INDICATOR_FONT_SIZE,
  BTN_UNIFORM_RADIUS, PAGE_PADDING, READER_FONT_DEFAULT } from '../common/StyleSpec';

const TAG = 'ReaderPage';
/** 换源面板批量刷新间隔（首开逐源结果每 5s 合并刷一次） */
const SWITCH_REFRESH_BATCH_MS = 5000;
const SPEEDS: number[] = [1.0, 1.5, 2.0];
const FONT_COMMIT_DEBOUNCE_MS: number = 200; // 松手静默期：拖动中只预览，静默后一次落盘+重排（简报19 B4）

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
  /** 自动跳空章进行中：期间不渲染 loading/空态，避免界面连闪（真机实测 5.6s 闪 63 次） */
  @State isAutoSkipping: boolean = false;
  /** 连续空章计数（读到正文即归零） */
  private emptySkipCount: number = 0;
  @State showSwitchPanel: boolean = false;
  /** 面板更新攒批：换源/回放时会有几十上百次回调，逐条 setState 会把 UI 卡住 */
  private pendingSwitch: Map<string, string[]> = new Map<string, string[]>();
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
  private sleepTimerHelper: SleepTimerHelper | null = null;
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private tts: TTSManager = TTSManager.getInstance();
  private controls: ReaderPageControls = new ReaderPageControls(this.engine, this.tts);
  private params: ReaderParams = {} as ReaderParams;
  private autoContinue: boolean = false;
  private pageContent: string[] = [];
  @State fontSize: number = READER_FONT_DEFAULT; // 设计27：字号可调（Storage 持久化，16~32 步长2）
  private committedFont: number = READER_FONT_DEFAULT; // 已落盘字号（提交门基线，区别于实时预览的 fontSize）
  private ttsPageStartPara: number = 0; // 当前朗读页的全局起始段（字号重排后高亮换算基准）
  private readonly PADDING_H: number = 12; private readonly INDENT_CHARS: number = 2;
  private readonly PADDING_TOP: number = 14; private readonly PADDING_BOTTOM: number = 8;
  private readonly PAGE_INDICATOR_HEIGHT: number = 32;
  private charsPerLine: number = 38; private linesPerPage: number = 20;
  private isAlive: boolean = true; private preloadForward: boolean = true;
  private lastPreloadedPage: number = -1; // 上次触发预读的页码（审计A4：防同一页重复切分）
  private pageState: PageState = { paragraphs: [], pageContent: [], pageParaStart: [], totalPages: 0 };

  async aboutToAppear() {
    // 2026-11-19：播放心跳（20s）。被杀时最后一条 [hb] 与断点的间隔即死亡时刻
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
        // 2026-11-02审计A5：定时停必须同步 AVSession/长时任务，否则心跳仍每15s刷PLAY（通知栏卡播放、任务不释放）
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
        // 朗读中的 chunks 是字号变化前"旧页"的段落：全局段 = 朗读页起始段 + 页内段下标，
        // 再换算到当前（可能已重排）页的局部下标 → 字号变了正在读的段仍保持高亮（设计27）
        this.readingParaIdx = this.ttsPageStartPara + this.tts.getCurrentParagraphIdx()
          - (this.pageState.pageParaStart[this.currentPage] || 0);
        this.applyHighlight();
        // 2026-11-02审计A4：旧条件 totalChunks>1 让"只有1段的页"永不预读，
        // 页末 speakPreloaded 必失败 → 回落 speakChapter 重读刚读完的当前页（整页复读）。
        // lastPreloadedPage 去重，避免每次状态变化都重切下一页。
        if (state.currentChunk >= Math.max(0, state.totalChunks - 2) && this.lastPreloadedPage !== this.currentPage) {
          this.lastPreloadedPage = this.currentPage;
          this.preloadNextPageText();
        }
      } else { this.readingParaIdx = -1; this.applyHighlight(); }
    });
    this.tts.onChapterComplete(() => {
      FileLogger.getInstance().log(TAG, `[onChapterComplete] → handlePageComplete currentPage=${this.currentPage}/${this.totalPages} currentIdx=${this.currentIdx}/${this.params.totalChapters} isListening=${this.isListening} autoContinue=${this.autoContinue}`);
      this.handlePageComplete();
    });
    // 2026-11-02审计A3/B1：自动恢复放弃时必须收尾，否则 UI 与通知栏仍显示"播放中"而实际无声
    this.tts.onAbort((reason: string) => {
      FileLogger.getInstance().logCritical(TAG, `[TTS abort] ${reason}`);
      this.isListening = false; this.statusMsg = `朗读已停止：${reason}`;
      AVSessionManager.getInstance().setPlaying(false).catch((e: Error) => {
        FileLogger.getInstance().logCritical(TAG, `[abort] setPlaying(false) failed: ${e.message}`);
      });
    });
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
  private nextChapter(): void {
    this.emptySkipCount = 0; this.isAutoSkipping = false;
    if (this.currentIdx >= this.params.totalChapters - 1) { return; }
    this.autoContinue = this.isListening; // 锁屏/通知栏下一章：在播则继续播
    this.setChapter(this.currentIdx + 1); this.loadContent();
  }
  private prevChapter(): void {
    this.emptySkipCount = 0; this.isAutoSkipping = false;
    if (this.currentIdx <= 0) { return; }
    this.autoContinue = this.isListening;
    this.setChapter(this.currentIdx - 1); this.loadContent();
  }
  onBackPress(): boolean {
    FileLogger.getInstance().log(TAG, `[onBackPress] showSwitchPanel=${this.showSwitchPanel} showControls=${this.showControls} isListening=${this.isListening} ch=${this.currentIdx} page=${this.currentPage}/${this.totalPages}`);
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
    // 2026-11-05(D5)：单例持有本页回调会让整个页面对象（含整本目录）退出后不释放
    AVSessionManager.getInstance().clearChapterNavigate();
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
      text = sanitizeChapterHtml(text);
      // A 类源（正文就是章节链接）：不能拿去朗读，否则 TTS 会把 URL 一字一句念出来
      if (isExternalLinkOnly(text)) {
        this.errorMsg = `本章是外部链接（音视频/下载），当前版本不朗读链接章节：\n${text.trim()}`;
        FileLogger.getInstance().logCritical(TAG, `[loadContent] LINK_ONLY ch=${this.currentIdx} url=${text.trim()}`);
        text = '';
      }
      // 连续空章自动跳过（听书自动连播时）。
      // 2026-11-05 真机日志实证：某源连续 63 章正文为空，旧逻辑每章都 setChapter→loadContent→置 errorMsg，
      // 界面 5.6 秒内闪 63 次才落到有内容的章。这里改为：静默跳（不置 errorMsg、不渲染空页），
      // 连续 MAX_EMPTY_SKIP 章仍空就停下来提示换源，不再无限跳。
      if (!text.trim()) {
        this.emptySkipCount++;
        const skipAction = decideEmptyChapterAction(false, this.autoContinue, this.emptySkipCount);
        if (skipAction === 'skip') {
          this.isAutoSkipping = true;
          this.loading = false;
          FileLogger.getInstance().logCritical(TAG,
            `[skipEmpty] #${this.emptySkipCount} ch=${this.currentIdx + 1} 空正文 → 静默跳下一章`);
          this.timers.after('pageComplete', 0, (): void => { this.handlePageComplete(); });
          return;
        }
        if (skipAction === 'stop') {
          this.isAutoSkipping = false;
          if (this.emptySkipCount > MAX_EMPTY_SKIP) {
            this.isListening = false;
            this.autoContinue = false;
            FileLogger.getInstance().logCritical(TAG,
              `[skipEmpty] STOP 连续 ${MAX_EMPTY_SKIP} 章无正文，停在 ch=${this.currentIdx + 1}`);
          }
        }
      }
      if (text.trim()) { this.emptySkipCount = 0; this.isAutoSkipping = false; }
      // 空正文 / 反爬页：不再静默渲染空白，给出可解释的原因
      const verdictNow = validateChapterText(text);
      if (this.errorMsg) {
        // 链接型已在上面给出更贴切的提示，不再被「空正文」文案覆盖
      } else if (!text.trim()) {
        if (this.emptySkipCount > MAX_EMPTY_SKIP) {
          this.errorMsg = `连续 ${MAX_EMPTY_SKIP} 章都没取到正文（源站可能失效或改版），请换源或重试`;
        } else {
          this.errorMsg = this.params.sourceCode === 'local'
            ? '本地文件该章为空' : emptyContentHint(this.params.sourceCode);
        }
        FileLogger.getInstance().logCritical(TAG, `[loadContent] EMPTY ch=${this.currentIdx} → ${this.errorMsg}`);
      } else if (!verdictNow.ok) {
        this.errorMsg = `正文疑似反爬/错误页（${verdictNow.reason}），可重试或换源`;
        FileLogger.getInstance().logCritical(TAG, `[loadContent] SUSPECT ch=${this.currentIdx} reason=${verdictNow.reason}`);
      }
      this.content = text;
      // ArkUI 规则：@State 数组必须整体替换引用；先在局部数组拼好章节标题再一次赋值
      // （旧写法先赋值再 unshift 同一实例，UI 可能看不到标题行 —— 2026-11-08 审查发现）
      const chName = this.params.chapterList[this.currentIdx].name;
      const paras: string[] = text ? text.split(/[\n]+/).filter((p: string) => p.trim().length > 0) : [];
      paras.unshift((this.params.sourceCode === 'local' || chName.startsWith('第')) ? chName : `第${this.currentIdx + 1}章 ${chName}`);
      this.paragraphs = paras;
      this.buildPages(); this.setPage(Math.min(this.savedPage, Math.max(0, this.totalPages - 1))); this.savedPage = 0;
      this.preloadAdjacent();
      if (this.params.bookKey) {
        BookshelfManager.getInstance().updatePositionAndPage(this.params.bookKey, this.currentIdx, this.params.chapterList[this.currentIdx].name, 0, this.currentPage);
      }
      this.updateAVSession();
      if (this.autoContinue && this.content) { this.speakChapter(); this.isListening = true; }
      // 空章已在上面的 [skipEmpty] 分支处理（静默跳/超限停止），这里不再无条件翻页
    } catch (e) {
      FileLogger.getInstance().logCritical(TAG, `[loadContent] CATCH ch=${this.currentIdx} url=${this.params.chapterList[this.currentIdx]?.url || ''} err=${(e as Error).message}`);
      // 2026-11-02审计A7：失败不能静默——旧代码把 errorMsg 清空，用户听不到也看不到任何提示，
      // 本地书还会永久卡在"正在加载"。这里置错误文案，走已有覆盖层的"重试/换源"
      this.errorMsg = `第${this.currentIdx + 1}章加载失败，请重试或换源`;
      this.statusMsg = '';
      this.content = ''; this.paragraphs = []; this.autoContinue = false;
    }
    finally { this.loading = false; }
  }

  private handlePageComplete(): void {
    if (this.sleepMinutes === -1) {
      this.autoContinue = false; this.stopSleepTimer(); this.tts.pause(); this.tts.clear();
      this.isListening = false; this.statusMsg = '本节已播完，定时停止';
      // 2026-11-02审计A5：同上，定时停要同步 AVSession，不能留着心跳继续报 PLAY
      AVSessionManager.getInstance().setPlaying(false).catch((e: Error) => {
        FileLogger.getInstance().logCritical(TAG, `[handlePageComplete] setPlaying(false) failed: ${e.message}`);
      });
      return;
    }
    if (this.currentPage < this.totalPages - 1) {
      this.isListening = true;
      // 2026-11-02审计A4：顺序改为「先翻页 → 设新页高亮基准 → 再读」。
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
    FileLogger.getInstance().log(TAG, `[speakChapter] ch=${this.currentIdx} page=${this.currentPage}/${this.totalPages} paras=${this.pageContent?.length || 0}`); speakChapterPage(this.tts, this.controls, this.pageContent, this.currentPage, this.params.bookName, this.params.chapterList, this.currentIdx); }
  private preloadNextPageText(): void { preloadNextPageText(this.tts, this.pageContent, this.currentPage, this.totalPages, this.currentIdx); }
  /** 翻页朗读明路统一封装：先记朗读页全局起始段再 flipToPage（设计27：重排后高亮换算基准） */
  private flipTtsToPage(): void {
    this.ttsPageStartPara = this.pageState.pageParaStart[this.currentPage] || 0;
    this.tts.flipToPage(this.pageContent[this.currentPage] || '');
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
    // 2026-11-02 审计B8：分页变了但 TTS 的 chunks 还是旧版式的，页边界会错位（重复/漏段）。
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
  private preloadAdjacent(): void { preloadAdjacentFn(this.engine, this.params.sourceCode, this.params.chapterList, this.currentIdx, this.params.totalChapters, this.preloadForward); }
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
    }.width('100%').height('100%').backgroundColor($r('app.color.bg_main')).expandSafeArea()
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
            ForEach(this.currentPageParas, (item: PagePara) => {
              Text(item.text).fontSize(this.fontSize).lineHeight(lineHeightForFontSize(this.fontSize))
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
        isListening: this.isListening, isToggling: this.isToggling, speedLabel: `${SPEEDS[this.speedIdx]}x`,
        sleepMinutes: this.sleepMinutes, sleepRemaining: this.sleepRemaining,
        onCycleSpeed: () => { this.cycleSpeed(); },
        onTogglePlay: () => { this.togglePlay(); },
        onToggleSleepTimer: () => { this.toggleSleepTimer(); },
        fontSize: this.fontSize,
        onFontSizeChange: (v: number) => { this.handleFontSizeChange(v); }
      })
    }.width('100%').height('100%').expandSafeArea()
  }
  private openSwitchPanel(): void {
    FileLogger.getInstance().log(TAG, `[openSwitchPanel] bookKey=${this.params.bookKey} ch=${this.currentIdx}`);
    if (!this.params.bookKey) { return; }
    const bookKey = this.params.bookKey;
    const item = BookshelfManager.getInstance().getItem(bookKey);
    // 每次打开现构建（无缓存）：当前源+已关联源立即显示，其余源刷新完成（搜索命中+探测成功）后逐个出现
    this.sourceOptions = this.controls.buildOptions(bookKey);
    this.switchProbeDone = 0; this.switchProbeTotal = 0; // 进度行每次打开重置（完成即隐藏）
    if (!item) { return; }
    this.showSwitchPanel = true;
    // 首次/非首次分流（2026-11-08 用户拍板）：
    //   · 首次（无缓存）：后台全量刷新，**每 5s 批量刷新一次**面板
    //   · 非首次（有缓存）：先显示上期结果，不逐条刷新；新结果跑完整表替换
    const hasCache = this.controls.hasSwitchCache(bookKey);
    if (hasCache) {
      this.controls.replaySwitchCache(bookKey,
        (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string): void => {
          this.queueSwitchUpdate(url, status, isAssociated, chapterCount, lastChapter);
        },
        (url: string): void => { this.markSwitchMiss(url); });
      FileLogger.getInstance().log(TAG, `[openSwitchPanel] replay cache + silent bg refresh bookKey=${bookKey}`);
      // 2026-11-19 用户口径：有缓存时**前台只显示缓存、不逐条刷新**；
      // 后台仍然继续搜索（静默），结果写进任务缓存；只有用户点"缓存刷新"时，
      // 新结果才整表覆盖当前界面。
      this.controls.refreshAllSources(bookKey,
        (): void => { /* 静默：不更新前台 */ },
        (): void => { /* 静默：不更新前台 */ },
        null,
        0,
        null);
      return;
    }
    this.controls.refreshAllSources(bookKey,
      (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string): void => {
        this.queueSwitchUpdate(url, status, isAssociated, chapterCount, lastChapter);
      },
      (url: string): void => { this.markSwitchMiss(url); },
      (done: number, removed: number, total: number): void => {
        this.switchProbeDone = done; this.switchProbeTotal = total;
      },
      SWITCH_REFRESH_BATCH_MS,
      (): void => {
        // 后台任务跑完（例如面板打开时已有 attach 的任务）：整表重置 + 回放新结果
        this.sourceOptions = this.controls.buildOptions(bookKey);
        this.controls.replaySwitchCache(bookKey,
          (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string): void => {
            this.queueSwitchUpdate(url, status, isAssociated, chapterCount, lastChapter);
          },
          (url: string): void => { this.markSwitchMiss(url); });
      });
  }

  /** 面板"缓存刷新"：旧结果保持显示，新任务全部跑完才原子替换缓存文件，随后整表重置+逐源重铺 */
  private async refreshSwitchCache(): Promise<void> {
    const bookKey = this.params.bookKey;
    if (!bookKey || this.switchRefreshing) { return; } // 刷新中重复点击：忽略（同书单任务实例）
    FileLogger.getInstance().log(TAG, `[refreshSwitchCache] bookKey=${bookKey}`);
    this.switchRefreshing = true;
    try {
      const started = await this.controls.refreshTaskCache(bookKey,
        (): void => {
          // 缓存文件已原子替换：整表重置（当前源+已关联源+其余"刷新中"），随后 manager replay 逐源重铺
          this.switchRefreshing = false;
          this.sourceOptions = this.controls.buildOptions(bookKey);
        },
        (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string): void => {
          this.queueSwitchUpdate(url, status, isAssociated, chapterCount, lastChapter);
        },
        (url: string): void => { this.markSwitchMiss(url); },
        (done: number, removed: number, total: number): void => {
          this.switchProbeDone = done; this.switchProbeTotal = total;
        },
        // 命中即回写「源→书URL」：一本书的关联源随刷新自然恢复，不再只有手动切换过的那几个
        (url: string, bookUrl: string): void => {
          BookshelfManager.getInstance().associateSource(bookKey, url, bookUrl);
        });
      if (!started) { this.switchRefreshing = false; } // 有任务/刷新在跑被忽略
    } catch (e) {
      this.switchRefreshing = false;
      hilog.error(0x9901, TAG, 'refreshSwitchCache failed: %s', String(e));
    }
  }

  /** 攒批：把散落的逐条回调合并成每 120ms 一次整表重建（249 条回调 → 约 3 次重建） */
  private queueSwitchUpdate(url: string, status: string, isAssociated: boolean, chapterCount: number, lastChapter: string): void {
    this.pendingSwitch.set(url, [status, isAssociated ? '1' : '0', String(chapterCount), lastChapter]);
    if (!this.timers.has('switchFlush')) {
      this.timers.after('switchFlush', 120, (): void => { this.flushSwitchUpdates(); });
    }
  }

  private flushSwitchUpdates(): void {
    if (this.pendingSwitch.size === 0) { return; }
    const pending = this.pendingSwitch;
    this.pendingSwitch = new Map<string, string[]>();
    pending.forEach((v: string[], url: string): void => {
      this.applySwitchUpdate(url, v[0], v[1] === '1', parseInt(v[2], 10), v[3]);
    });
  }

  /** 换源面板源行更新（回调按 url 映射回当前数组下标，避免重排漂移；更新后重排序）——首开刷新/缓存重铺共用 */
  private applySwitchUpdate(url: string, status: string, isAssociated?: boolean, chapterCount?: number, lastChapter?: string): void {
    const curIdx = this.sourceOptions.findIndex((o: SourceOption) => o.url === url);
    if (curIdx < 0) { return; }
    let updated = SwitchSourceManager.updateSourceStatus(this.sourceOptions, curIdx, status, isAssociated, chapterCount, lastChapter);
    updated = sortSourceOptionsFlocked(updated);
    this.sourceOptions = updated;
  }

  /**
   * 刷新未命中的源：**保留在列表**、只把状态标成「本书未命中」（2026-11-07 用户反馈：
   * 原来直接删行，面板里几十个源瞬间消失，用户以为"书源丢了"）。纯函数返回新数组，必须重新赋值触发重渲染。
   */
  private markSwitchMiss(url: string): void {
    const idx = this.sourceOptions.findIndex((o: SourceOption) => o.url === url);
    if (idx < 0) { return; }
    let updated = SwitchSourceManager.updateSourceStatus(this.sourceOptions, idx, '本书未命中');
    updated = sortSourceOptionsFlocked(updated);
    this.sourceOptions = updated;
  }
  private async selectSource(opt: SourceOption): Promise<void> {
    await this.controls.selectSource(opt, this.params.bookKey, () => this.sourceOptions,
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
    this.timers.after('toggleReset', 100, (): void => { this.isToggling = false; });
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
