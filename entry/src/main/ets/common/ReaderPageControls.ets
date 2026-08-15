/**
 * ReaderPageControls — extracted from ReaderPage for file size compliance.
 * Handles: switch source, play/speed controls, AVSession, chapter list navigation.
 */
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

  autoSearchUnassociated(bookKey: string, opts: SourceOption[], onUpdate: (idx: number, status: string, isAssociated?: boolean) => void): void {
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (item) { this.switchSourceMgr.autoSearchUnassociated(item, opts, onUpdate); }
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

  togglePlay(currentPage: number, pageContent: string[], isPlaying: boolean,
    onSetPlaying: (playing: boolean) => void, onSpeakChapter: () => void): void {
    if (isPlaying) {
      onSetPlaying(false);
      this.tts.pause();
      AVSessionManager.getInstance().setPlaying(false);
    } else {
      onSetPlaying(true);
      if (this.tts.isEngineReady() && this.tts.hasContent()) {
        this.tts.resume();
        let rc = 0;
        for (let i = 0; i < currentPage; i++) rc += (pageContent[i] || '').replace(/\s/g, '').length;
        AVSessionManager.getInstance().setPlaying(true, rc);
      } else {
        onSpeakChapter();
      }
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
