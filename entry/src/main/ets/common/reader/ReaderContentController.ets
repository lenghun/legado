import { ChapterItem } from '@audiobook/source-core';
import { SourceOption } from '../source/SwitchSourceManager';
import { BookshelfManager } from '../bookshelf/BookshelfManager';
import { LocalBookManager } from '../bookshelf/LocalBookManager';
import { ReaderPageControls } from './ReaderPageControls';
import { buildChapterParagraphs } from './ReaderPageHelper';
import { sanitizeChapterHtml, isExternalLinkOnly, validateChapterText,
  validateLocalChapterText, emptyContentHint } from '@audiobook/source-core';
import { purifyIfEnabled } from './TextPurifySetting';
import { decideEmptyChapterAction, MAX_EMPTY_SKIP } from '@audiobook/reader-core';
import { SwitchUpdate, SwitchUpdateBuffer, applySwitchRow } from '@audiobook/source-core';
import { STATUS_MISS } from '@audiobook/source-core';
import { TimerRegistry } from '@audiobook/shared-infra';
import { FileLogger } from '@audiobook/shared-infra';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ReaderPage';
const SWITCH_REFRESH_BATCH_MS = 5000;

export interface ReaderParams {
  chapterIndex: number; chapterName: string; chapterUrl: string;
  bookUrl: string; bookName: string; bookKey: string; sourceCode: string;
  totalChapters: number; chapterList: ChapterItem[]; startChunk: number; startPage: number;
}

/** ReaderPage 的 @State 视图模型；Controller 只改这些可观察字段，不碰 UI 组件树。 */
export interface ReaderContentUi {
  content: string;
  paragraphs: string[];
  loading: boolean;
  errorMsg: string;
  statusMsg: string;
  isListening: boolean;
  isAutoSkipping: boolean;
  currentIdx: number;
  currentPage: number;
  savedPage: number;
  listLoading: boolean;
  showSwitchPanel: boolean;
  sourceOptions: SourceOption[];
  switchRefreshing: boolean;
  switchProbeDone: number;
  switchProbeTotal: number;
}

/** ReaderPage 提供给内容编排的宿主能力；保留 UI/手势/分页/TTS 动作在页面。 */
export interface ReaderContentHost {
  ui(): ReaderContentUi;
  readerParams(): ReaderParams;
  readerControls(): ReaderPageControls;
  isPageAlive(): boolean;
  getAutoContinue(): boolean;
  setAutoContinue(v: boolean): void;
  getEmptySkipCount(): number;
  setEmptySkipCount(v: number): void;
  setChapter(idx: number): void;
  completePageNow(): void;
  buildPagesAndSetPage(savedPage: number): void;
  preloadAdjacentNow(): void;
  updateAVSessionNow(): void;
  speakChapterNow(): void;
  stopPlaybackBeforeLoad(): void;
  getSwitchBatch(): SwitchUpdateBuffer;
  getTimers(): TimerRegistry;
}

/** 章节加载与换源编排；ReaderPage 只做渲染、手势和组件装配。 */
export class ReaderContentController {
  private host: ReaderContentHost;

  constructor(host: ReaderContentHost) { this.host = host; }

  async loadChapterList(): Promise<void> {
    const ui = this.host.ui();
    const params = this.host.readerParams();
    ui.listLoading = true; ui.errorMsg = '';
    try {
      const r = await this.host.readerControls().loadChapterList(params.sourceCode, params.bookUrl, params.bookKey);
      if (!this.host.isPageAlive()) return;
      if (r.ok) {
        params.chapterList = r.chapters; params.totalChapters = r.chapters.length;
        params.sourceCode = r.sourceCode; params.bookUrl = r.bookUrl;
        if (r.chapters.length === 0) { ui.loading = false; ui.content = ''; ui.paragraphs = []; }
        else { ui.currentIdx = Math.min(ui.currentIdx, r.chapters.length - 1); this.loadContent(); }
      } else { ui.errorMsg = ''; }
    } catch (e) {
      if (!this.host.isPageAlive()) return;
      ui.errorMsg = ''; ui.loading = false; ui.content = ''; ui.paragraphs = [];
      hilog.error(0x9901, TAG, 'loadChapterList failed: %s', (e as Error).message);
    } finally { if (this.host.isPageAlive()) ui.listLoading = false; }
  }

  nextChapter(): void {
    const ui = this.host.ui();
    this.host.setEmptySkipCount(0); ui.isAutoSkipping = false;
    if (ui.currentIdx >= this.host.readerParams().totalChapters - 1) { return; }
    this.host.setAutoContinue(ui.isListening);
    this.host.setChapter(ui.currentIdx + 1); this.loadContent();
  }

  prevChapter(): void {
    const ui = this.host.ui();
    this.host.setEmptySkipCount(0); ui.isAutoSkipping = false;
    if (ui.currentIdx <= 0) { return; }
    this.host.setAutoContinue(ui.isListening);
    this.host.setChapter(ui.currentIdx - 1); this.loadContent();
  }

  async loadContent(): Promise<void> {
    const ui = this.host.ui();
    const params = this.host.readerParams();
    ui.loading = true; ui.errorMsg = ''; this.host.stopPlaybackBeforeLoad();
    try {
      const url = params.chapterList[ui.currentIdx].url;
      let text: string = '';
      if (params.sourceCode === 'local') {
        const chName = params.chapterList[ui.currentIdx].name;
        ui.statusMsg = `正在加载：${chName}`;
        text = await LocalBookManager.getInstance().getChapterContentAsync(params.bookUrl || params.bookKey, ui.currentIdx);
      } else {
        text = await this.host.readerControls().readChapterText(params.sourceCode, url);
      }
      if (!this.host.isPageAlive()) { FileLogger.getInstance().log(TAG, `[loadContent] abort ch=${ui.currentIdx}`); return; }
      FileLogger.getInstance().log(TAG, `[loadContent] ok ch=${ui.currentIdx} len=${text.length} src=${params.sourceCode}`);
      text = sanitizeChapterHtml(text);
      const chName = params.chapterList[ui.currentIdx].name;
      if (isExternalLinkOnly(text)) {
        ui.errorMsg = `本章是外部链接（音视频/下载），当前版本不朗读链接章节：\n${text.trim()}`;
        FileLogger.getInstance().logCritical(TAG, `[loadContent] LINK_ONLY ch=${ui.currentIdx} url=${text.trim()}`);
        text = '';
      } else {
        // 正文净化：站点推广行 / 行内网址 / 采集重复段。必须在判空与分页之前做，
        // 否则广告会跟着分页进排版、被 TTS 念出来（开关默认开，见 TextPurifySetting）。
        const beforePurify: number = text.length;
        text = purifyIfEnabled(text, chName);
        if (text.length !== beforePurify) {
          FileLogger.getInstance().log(TAG,
            `[purify] ch=${ui.currentIdx} ${beforePurify}→${text.length} 字（-${beforePurify - text.length}）`);
        }
      }
      if (!text.trim()) {
        this.host.setEmptySkipCount(this.host.getEmptySkipCount() + 1);
        const skipAction = decideEmptyChapterAction(false, this.host.getAutoContinue(), this.host.getEmptySkipCount());
        if (skipAction === 'skip') {
          ui.isAutoSkipping = true; ui.loading = false;
          FileLogger.getInstance().logCritical(TAG,
            `[skipEmpty] #${this.host.getEmptySkipCount()} ch=${ui.currentIdx + 1} 空正文 → 静默跳下一章`);
          this.host.getTimers().after('pageComplete', 0, (): void => { this.host.completePageNow(); });
          return;
        }
        if (skipAction === 'stop') {
          ui.isAutoSkipping = false;
          if (this.host.getEmptySkipCount() > MAX_EMPTY_SKIP) {
            ui.isListening = false; this.host.setAutoContinue(false);
            FileLogger.getInstance().logCritical(TAG,
              `[skipEmpty] STOP 连续 ${MAX_EMPTY_SKIP} 章无正文，停在 ch=${ui.currentIdx + 1}`);
          }
        }
      }
      if (text.trim()) { this.host.setEmptySkipCount(0); ui.isAutoSkipping = false; }
      // 本地 TXT 不走反爬/错误页黑名单：盗版 TXT 里本来就有「正在手打」这类水印行，
      // 按网络响应那套判，命中即整章挡死，重试也没用（2026-12-11 真机）。
      const isLocal: boolean = params.sourceCode === 'local';
      const verdictNow = isLocal ? validateLocalChapterText(text) : validateChapterText(text);
      if (ui.errorMsg) {
        // 链接型提示优先，不被「空正文」覆盖
      } else if (!text.trim()) {
        if (this.host.getEmptySkipCount() > MAX_EMPTY_SKIP) {
          ui.errorMsg = `连续 ${MAX_EMPTY_SKIP} 章都没取到正文（源站可能失效或改版），请换源或重试`;
        } else {
          ui.errorMsg = params.sourceCode === 'local' ? '本地文件该章为空' : emptyContentHint(params.sourceCode);
        }
        FileLogger.getInstance().logCritical(TAG, `[loadContent] EMPTY ch=${ui.currentIdx} → ${ui.errorMsg}`);
      } else if (!verdictNow.ok) {
        ui.errorMsg = isLocal
          ? `本地文件该章内容异常（${verdictNow.reason}），可重试或重新导入`
          : `正文疑似反爬/错误页（${verdictNow.reason}），可重试或换源`;
        FileLogger.getInstance().logCritical(TAG, `[loadContent] SUSPECT ch=${ui.currentIdx} src=${params.sourceCode} reason=${verdictNow.reason}`);
      }
      ui.content = text;
      // 段落构造与「下一章首页预热」共用一份规则（ReaderPageHelper.buildChapterParagraphs）：
      // 两边文本差一个字，预热出来的音频就命中不了缓存。
      ui.paragraphs = buildChapterParagraphs(text, chName, params.sourceCode, ui.currentIdx);
      this.host.buildPagesAndSetPage(ui.savedPage); ui.savedPage = 0;
      this.host.preloadAdjacentNow();
      if (params.bookKey) {
        BookshelfManager.getInstance().updatePositionAndPage(params.bookKey, ui.currentIdx, params.chapterList[ui.currentIdx].name, 0, ui.currentPage);
      }
      this.host.updateAVSessionNow();
      if (this.host.getAutoContinue() && ui.content) { this.host.speakChapterNow(); ui.isListening = true; }
    } catch (e) {
      FileLogger.getInstance().logCritical(TAG, `[loadContent] CATCH ch=${ui.currentIdx} err=${(e as Error).message}`);
      ui.errorMsg = `第${ui.currentIdx + 1}章加载失败，请重试或换源`;
      ui.statusMsg = '';
      ui.content = ''; ui.paragraphs = []; this.host.setAutoContinue(false);
    } finally {
      // statusMsg 统一在这里收：早退（页面已销毁）与异常都不该把「正在加载：xxx」留在顶栏
      ui.statusMsg = ''; ui.loading = false;
    }
  }

  openSwitchPanel(): void {
    const ui = this.host.ui();
    const params = this.host.readerParams();
    FileLogger.getInstance().log(TAG, `[openSwitchPanel] bookKey=${params.bookKey} ch=${ui.currentIdx}`);
    if (!params.bookKey) { return; }
    const bookKey = params.bookKey;
    const item = BookshelfManager.getInstance().getItem(bookKey);
    ui.sourceOptions = this.host.readerControls().buildOptions(bookKey);
    ui.switchProbeDone = 0; ui.switchProbeTotal = 0;
    if (!item) { return; }
    ui.showSwitchPanel = true;
    const hasCache = this.host.readerControls().hasSwitchCache(bookKey);
    if (hasCache) {
      this.replaySwitchUpdates(bookKey);
      this.host.readerControls().refreshAllSources(bookKey,
        (): void => {}, (): void => {}, null, 0, null);
      return;
    }
    this.host.readerControls().refreshAllSources(bookKey,
      (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string): void => {
        this.queueSwitchUpdate(url, status, isAssociated, chapterCount, lastChapter);
      },
      (url: string): void => { this.markSwitchMiss(url); },
      (done: number, removed: number, total: number): void => {
        ui.switchProbeDone = done; ui.switchProbeTotal = total;
      },
      SWITCH_REFRESH_BATCH_MS,
      (): void => {
        ui.sourceOptions = this.host.readerControls().buildOptions(bookKey);
        this.replaySwitchUpdates(bookKey);
      });
  }

  async refreshSwitchCache(): Promise<void> {
    const ui = this.host.ui();
    const bookKey = this.host.readerParams().bookKey;
    if (!bookKey || ui.switchRefreshing) { return; }
    FileLogger.getInstance().log(TAG, `[refreshSwitchCache] bookKey=${bookKey}`);
    ui.switchRefreshing = true;
    try {
      const started = await this.host.readerControls().refreshTaskCache(bookKey,
        (): void => {
          ui.switchRefreshing = false;
          ui.sourceOptions = this.host.readerControls().buildOptions(bookKey);
        },
        (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string): void => {
          this.queueSwitchUpdate(url, status, isAssociated, chapterCount, lastChapter);
        },
        (url: string): void => { this.markSwitchMiss(url); },
        (done: number, removed: number, total: number): void => {
          ui.switchProbeDone = done; ui.switchProbeTotal = total;
        },
        (url: string, bookUrl: string): void => {
          BookshelfManager.getInstance().associateSource(bookKey, url, bookUrl);
        });
      if (!started) { ui.switchRefreshing = false; }
    } catch (e) {
      ui.switchRefreshing = false;
      hilog.error(0x9901, TAG, 'refreshSwitchCache failed: %s', String(e));
    }
  }

  queueSwitchUpdate(url: string, status: string, isAssociated: boolean, chapterCount: number, lastChapter: string): void {
    const u: SwitchUpdate = { url: url, status: status, isAssociated: isAssociated,
      chapterCount: chapterCount, lastChapter: lastChapter };
    this.host.getSwitchBatch().enqueue(u);
    if (!this.host.getTimers().has('switchFlush')) {
      this.host.getTimers().after('switchFlush', 120, (): void => { this.flushSwitchUpdates(); });
    }
  }

  flushSwitchUpdates(): void {
    for (const u of this.host.getSwitchBatch().drain()) { this.applySwitchUpdate(u); }
  }

  replaySwitchUpdates(bookKey: string): void {
    this.host.readerControls().replaySwitchCache(bookKey,
      (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string): void => {
        this.queueSwitchUpdate(url, status, isAssociated, chapterCount, lastChapter);
      },
      (url: string): void => { this.markSwitchMiss(url); });
  }

  applySwitchUpdate(u: SwitchUpdate): void {
    const ui = this.host.ui();
    const next = applySwitchRow(ui.sourceOptions, u.url, u.status, u.isAssociated, u.chapterCount, u.lastChapter);
    if (next !== ui.sourceOptions) { ui.sourceOptions = next; }
  }

  markSwitchMiss(url: string): void {
    const ui = this.host.ui();
    const next = applySwitchRow(ui.sourceOptions, url, STATUS_MISS);
    if (next !== ui.sourceOptions) { ui.sourceOptions = next; }
  }

  async selectSource(opt: SourceOption): Promise<void> {
    const ui = this.host.ui();
    await this.host.readerControls().selectSource(opt, this.host.readerParams().bookKey, () => ui.sourceOptions,
      (opts: SourceOption[]) => { ui.sourceOptions = opts; },
      (bookKey: string, url: string) => { this.switchSource(bookKey, url); },
      () => { ui.showSwitchPanel = false; });
  }

  async switchSource(bookKey: string, newSourceUrl: string): Promise<void> {
    const ui = this.host.ui();
    const params = this.host.readerParams();
    const savedChapterName = params.chapterList?.[ui.currentIdx]?.name || '';
    await this.host.readerControls().switchSource(bookKey, newSourceUrl, params.sourceCode, params.bookUrl,
      ui.currentIdx, params.chapterList, savedChapterName, this.host.isPageAlive(),
      (sourceCode: string, bookUrl: string, chapters: ChapterItem[], total: number) => {
        params.sourceCode = sourceCode; params.bookUrl = bookUrl;
        params.chapterList = chapters; params.totalChapters = total;
      },
      (idx: number) => { this.host.setChapter(idx); }, () => { this.loadContent(); },
      (loading: boolean) => { ui.listLoading = loading; },
      (msg: string) => { ui.errorMsg = msg; }, (msg: string) => { ui.statusMsg = msg; });
  }
}
