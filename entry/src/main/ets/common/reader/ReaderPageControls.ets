import { router } from '@kit.ArkUI';
import { BookSourceEngine } from '../source/BookSourceEngine';
import { ChapterItem } from '@audiobook/source-core';
import { TTSManager } from '@audiobook/playback-adapter';
import { BookshelfManager } from '../bookshelf/BookshelfManager';
import { BookSourceManager } from '../source/BookSourceManager';
import { ContentCache } from './ContentCache';
import { AVSessionManager } from '@audiobook/playback-adapter';
import { SwitchSourceManager, SourceOption, pickSwitchChapterIndex } from '../source/SwitchSourceManager';
import { fetchChapterListForSource, ChapterListLoadResult, loadChapterListWithFallback,
  preloadAdjacentChapters } from './ChapterListLoader';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { getTogglePlayAction } from '@audiobook/playback-core';
import { FileLogger } from '@audiobook/shared-infra';

const TAG = 'ReaderPageControls';

export class ReaderPageControls {
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private tts: TTSManager;
  private switchSourceMgr: SwitchSourceManager = new SwitchSourceManager();

  constructor(tts: TTSManager) {
    this.tts = tts;
  }

  getSwitchSourceMgr(): SwitchSourceManager { return this.switchSourceMgr; }

  /** 目录加载（含自动换源兜底）。页面不持有引擎，只拿结果。 */
  loadChapterList(sourceCode: string, bookUrl: string, bookKey: string): Promise<ChapterListLoadResult> {
    return loadChapterListWithFallback(this.engine, sourceCode, bookUrl, bookKey);
  }

  /**
   * 正文读取：先读缓存，未命中再抓取并回写缓存。
   * 页面不再直接触碰 ContentCache（INV-01），缓存策略只在这里改。
   */
  async readChapterText(sourceCode: string, chapterUrl: string): Promise<string> {
    const cache: ContentCache = ContentCache.getInstance();
    const cached: string = cache.getChapterContent(chapterUrl) || '';
    if (cached) { return cached; }
    const fetched: string = await this.engine.chapterContent(sourceCode, chapterUrl) || '';
    if (fetched) { cache.putChapterContent(chapterUrl, fetched); }
    return fetched;
  }

  /** 相邻章预读（失败静默，页面不关心） */
  preloadAdjacent(sourceCode: string, chapterList: ChapterItem[], currentIdx: number,
    totalChapters: number, preloadForward: boolean): void {
    preloadAdjacentChapters(this.engine, sourceCode, chapterList, currentIdx, totalChapters, preloadForward);
  }

  buildOptions(bookKey: string): SourceOption[] {
    return this.switchSourceMgr.buildOptions(bookKey);
  }

  /** 后台全量刷新（全或无）：搜索命中+探测成功→onUpdate进面板，失败/超时/异常→onMiss移除（url寻址防漂移）；
   *  onProgress(done,removed,total) 每源判定完成回调（探测进度显示，null=不关心） */
  refreshAllSources(bookKey: string,
    onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void,
    onMiss: (url: string) => void,
    onProgress: ((done: number, removed: number, total: number) => void) | null,
    batchMs: number = 0,
    onRebuilt: (() => void) | null = null): void {
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (item) { this.switchSourceMgr.refreshAllSources(item, onUpdate, onMiss, onProgress, null, batchMs, onRebuilt); }
  }

  /** 是否已有可复用的换源缓存（首次/非首次分支依据） */
  hasSwitchCache(bookKey: string): boolean {
    return this.switchSourceMgr.hasTaskCache(bookKey);
  }

  /** 只回放已缓存结果（非首次打开：显示上期结果，不刷新） */
  replaySwitchCache(bookKey: string,
    onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void,
    onMiss: (url: string) => void): void {
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (item) { this.switchSourceMgr.replayCached(item, onUpdate, onMiss); }
  }

  /** 面板"缓存刷新"：手动重算换源缓存（旧文件跑完才一次落盘=原子替换，随后onRebuilt+逐源重铺）；true=已启动，false=有任务在跑被忽略 */
  async refreshTaskCache(bookKey: string, onRebuilt: () => void,
    onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void,
    onMiss: (url: string) => void,
    onProgress: ((done: number, removed: number, total: number) => void) | null,
    onHit: ((url: string, bookUrl: string) => void) | null = null): Promise<boolean> {
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (!item) { return false; }
    return this.switchSourceMgr.refreshTaskCache(item, onRebuilt, onUpdate, onMiss, onProgress, onHit);
  }

  async selectSource(opt: SourceOption, bookKey: string, getSourceOptions: () => SourceOption[],
    onUpdate: (opts: SourceOption[]) => void, onSwitch: (bookKey: string, url: string) => void, onClose: () => void): Promise<void> {
    await this.switchSourceMgr.selectSource(opt, bookKey,
      (url: string, status: string, isAssociated?: boolean) => {
        const current = getSourceOptions();
        const i = current.findIndex((o: SourceOption) => o.url === url);
        if (i < 0) { return; }
        onUpdate(SwitchSourceManager.updateSourceStatus(current, i, status, isAssociated));
      },
      onSwitch, onClose);
  }

  async switchSource(bookKey: string, newSourceUrl: string, sourceCode: string, bookUrl: string, currentIdx: number,
    chapterList: ChapterItem[], savedChapterName: string, isAlive: boolean,
    onUpdate: (sourceCode: string, bookUrl: string, chapters: ChapterItem[], total: number) => void,
    onSetChapter: (idx: number) => void, onLoadContent: () => void,
    onSetListLoading: (loading: boolean) => void, onSetError: (msg: string) => void, onSetStatus: (msg: string) => void): Promise<void> {
    onSetError('');
    onSetStatus('正在切换书源...');
    BookshelfManager.getInstance().switchSource(bookKey, newSourceUrl);
    ContentCache.getInstance().clearBook(bookKey); // 旧源目录作废，防止沿用错目录
    const newSourceCode = BookSourceManager.getInstance().getSourceCode(newSourceUrl);
    const newBookUrl = BookshelfManager.getInstance().getBookUrl(bookKey, newSourceUrl);
    onSetListLoading(true);
    // 2026-11-19：优先用"探测阶段已缓存"的目录（bookKey@sourceUrl）——
    // 换源不再重新拉一遍完整目录（真机实测：某些源目录是单页合并文本，重拉要 10~40s）
    let r: ChapterListLoadResult | null = null;
    const probedToc = ContentCache.getInstance().getChapterList(bookKey + '@' + newSourceUrl);
    if (probedToc) {
      try {
        const list = JSON.parse(probedToc) as ChapterItem[];
        if (list.length > 0) {
          r = { ok: true, chapters: list, sourceCode: newSourceCode, bookUrl: newBookUrl, error: '' };
          hilog.info(0x9901, TAG, 'switchSource: reuse probed TOC %d chapters', list.length);
        }
      } catch (e) {
        hilog.error(0x9901, TAG, 'probed TOC parse failed: %s', String(e));
      }
    }
    if (!r) { r = await fetchChapterListForSource(this.engine, newSourceCode, newBookUrl); }
    if (!isAlive) return;
    onSetListLoading(false);
    if (r.ok) {
      onUpdate(newSourceCode, newBookUrl, r.chapters, r.chapters.length);
      ContentCache.getInstance().putChapterList(bookKey, JSON.stringify(r.chapters));
      const targetIdx = pickSwitchChapterIndex(r.chapters, savedChapterName, currentIdx);
      onSetChapter(targetIdx);
      hilog.info(0x9901, TAG, 'switch chapter: target=%d saved=%s old=%d', targetIdx, savedChapterName, currentIdx);
      onSetStatus('');
      onLoadContent();
    } else {
      onSetError(r.error);
      onSetStatus('');
    }
  }

  togglePlay(currentPage: number, pageContent: string[], isListening: boolean,
    onSetListening: (listening: boolean) => void, onSpeakChapter: () => void): void {
    const action = getTogglePlayAction(isListening);
    // 事件溯源: 用户toggle是唯一用户播放/暂停入口（tts.pause()另有系统/播控调用方，不可在其内部归因USER）
    const evtCtx = `chunk=${this.tts.getCurrentChunk()}/${this.tts.getTotalChunks()} page=${currentPage}/${pageContent.length}`;
    if (action === 'pause') {
      FileLogger.getInstance().logEvent('ST', 'PLAYING', 'PAUSED_USER', 'USER', 'user_toggle', evtCtx);
      onSetListening(false);
      this.tts.pause();
      AVSessionManager.getInstance().setPlaying(false);
    } else {
      // 恢复时从当前页第一段重新读（speakChapter），不走 resume
      FileLogger.getInstance().logEvent('ST', 'PAUSED_USER', 'PLAYING', 'USER', 'user_toggle', evtCtx);
      onSetListening(true);
      onSpeakChapter();
    }
  }

  cycleSpeed(speeds: number[], speedIdx: number, onSetSpeedIdx: (idx: number) => void): void {
    const newIdx = (speedIdx + 1) % speeds.length;
    this.tts.setSpeed(speeds[newIdx]);
    onSetSpeedIdx(newIdx);
  }

  updateAVSession(bookName: string, chapterList: ChapterItem[], currentIdx: number, pageContent: string[]): void {
    const chapterName = chapterList?.[currentIdx]?.name || '';
    const totalChars = pageContent.join('').replace(/\s/g, '').length;
    AVSessionManager.getInstance().setMetadata(bookName || '听书', chapterName, totalChars);
  }

  openChapterList(bookUrl: string, bookName: string, bookKey: string, sourceCode: string,
    currentIdx: number, chapterList: ChapterItem[]): void {
    const chapterName = chapterList?.[currentIdx]?.name || '';
    const params: Record<string, Object> = {
      'bookUrl': bookUrl, 'bookName': bookName, 'author': '',
      'bookKey': bookKey, 'sourceCode': sourceCode,
      'lastChapterIndex': currentIdx, 'lastChapterName': chapterName,
      'lastChunkIndex': this.tts.getCurrentChunk(), 'chapterList': chapterList, 'autoOpenReader': false,
    };
    router.pushUrl({ url: 'pages/ChapterListPage', params: params });
  }
}
