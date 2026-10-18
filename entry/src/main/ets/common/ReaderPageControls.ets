import { router } from '@kit.ArkUI';
import { BookSourceEngine, ChapterItem } from './BookSourceEngine';
import { TTSManager } from './TTSManager';
import { BookshelfManager } from './BookshelfManager';
import { BookSourceManager } from './BookSourceManager';
import { ContentCache } from './ContentCache';
import { AVSessionManager } from './AVSessionManager';
import { SwitchSourceManager, SourceOption } from './SwitchSourceManager';
import { findChapterByName } from './ChapterMatch';
import { fetchChapterListForSource } from './ChapterListLoader';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { getTogglePlayAction } from './FlipTtsAction';
import { FileLogger } from './FileLogger';

const TAG = 'ReaderPageControls';

export class ReaderPageControls {
  private engine: BookSourceEngine;
  private tts: TTSManager;
  private switchSourceMgr: SwitchSourceManager = new SwitchSourceManager();

  constructor(engine: BookSourceEngine, tts: TTSManager) {
    this.engine = engine;
    this.tts = tts;
  }

  getSwitchSourceMgr(): SwitchSourceManager { return this.switchSourceMgr; }

  buildOptions(bookKey: string): SourceOption[] {
    return this.switchSourceMgr.buildOptions(bookKey);
  }

  /** 缓存秒开：读上次面板快照 */
  loadCachedOptions(bookKey: string): SourceOption[] {
    return this.switchSourceMgr.loadCachedOptions(bookKey);
  }

  /** 写缓存：持久化面板快照 */
  saveCachedOptions(bookKey: string, opts: SourceOption[]): void {
    this.switchSourceMgr.saveCachedOptions(bookKey, opts);
  }

  /** 后台全量刷新：全部源重搜+严格匹配+探测，随到随刷（url寻址防漂移）；超时/异常走onTimeout */
  refreshAllSources(bookKey: string,
    onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void,
    onMiss: (url: string) => void,
    onTimeout: (url: string) => void): void {
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (item) { this.switchSourceMgr.refreshAllSources(item, onUpdate, onMiss, onTimeout); }
  }

  async selectSource(opt: SourceOption, idx: number, bookKey: string, sourceOptions: SourceOption[],
    onUpdate: (opts: SourceOption[]) => void, onSwitch: (bookKey: string, url: string) => void, onClose: () => void): Promise<void> {
    await this.switchSourceMgr.selectSource(opt, idx, bookKey,
      (i: number, status: string, isAssociated?: boolean) => {
        onUpdate(SwitchSourceManager.updateSourceStatus(sourceOptions, i, status, isAssociated));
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
    const newSourceCode = BookSourceManager.getInstance().getSourceCode(newSourceUrl);
    const newBookUrl = BookshelfManager.getInstance().getBookUrl(bookKey, newSourceUrl);
    onSetListLoading(true);
    const r = await fetchChapterListForSource(this.engine, newSourceCode, newBookUrl);
    if (!isAlive) return;
    onSetListLoading(false);
    if (r.ok) {
      onUpdate(newSourceCode, newBookUrl, r.chapters, r.chapters.length);
      ContentCache.getInstance().putChapterList(bookKey, JSON.stringify(r.chapters));
      const matchedIdx = findChapterByName(r.chapters, savedChapterName);
      onSetChapter(matchedIdx >= 0 ? matchedIdx : 0);
      hilog.info(0x9901, TAG, 'findChapterByName: matched at %d for %s', matchedIdx, savedChapterName);
      BookshelfManager.getInstance().updatePosition(bookKey, currentIdx, r.chapters[currentIdx].name, 0);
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
