import { router, window } from '@kit.ArkUI';
import { BookSourceEngine, ChapterItem } from '../common/BookSourceEngine';
import { ContentCache } from '../common/ContentCache';
import { BookshelfManager } from '../common/BookshelfManager';
import { BookSourceManager } from '../common/BookSourceManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { verifyAndLoadChapters } from '../common/ChapterLoader';
import { ChapterListItems } from './components/ChapterListItems';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ChapterListPage';

interface BookParams {
  bookUrl: string;
  bookName: string;
  author: string;
  bookKey: string;
  sourceCode: string;
  lastChapterIndex: number;
  lastChapterName: string;
  lastChunkIndex: number;
  autoOpenReader: boolean;
  startPage: number;
}

@Entry
@Component
struct ChapterListPage {
  @State chapters: ChapterItem[] = [];
  @State loading: boolean = true;
  @State errorMsg: string = '';
  @State statusBarInset: number = 36;
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private params: BookParams = { bookUrl: '', bookName: '', author: '', bookKey: '', sourceCode: '', lastChapterIndex: 0, lastChapterName: '', lastChunkIndex: 0, autoOpenReader: false, startPage: 0 };

  async aboutToAppear(): Promise<void> {
    const args = router.getParams() as BookParams;
    if (args) {
      this.params = args;
      this.loadChapters();
    } else {
      this.loading = false;
      this.errorMsg = '参数错误：无法加载章节';
    }
    try {
      const win = await window.getLastWindow(getContext(this));
      const area = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.statusBarInset = px2vp(area.topRect.height);
    } catch (e) {
      hilog.error(0x9901, TAG, 'getWindowAvoidArea failed: %s', (e as Error).message);
    }
  }

  async loadChapters(): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    try {
      const bookKey = this.params.bookKey || BookshelfManager.makeBookKey(this.params.bookName, this.params.author);

      // Local book — load from LocalBookManager
      if (this.params.sourceCode === 'local') {
        const localKey = this.params.bookUrl || this.params.bookKey;
        const list = LocalBookManager.getInstance().getChapterList(localKey);
        if (list.length === 0) { this.errorMsg = '本地书籍数据损坏，请重新导入'; return; }
        this.chapters = list;
        if (this.params.autoOpenReader) { this.openChapter(Math.min(this.params.lastChapterIndex, this.chapters.length - 1), this.params.lastChunkIndex); }
        return;
      }

      // Remote book — cache first, then fetch
      const cached = ContentCache.getInstance().getChapterList(bookKey);
      if (cached) {
        const list = JSON.parse(cached) as ChapterItem[];
        if (list.length > 0) {
          this.chapters = list;
          if (this.params.autoOpenReader) { this.openChapter(Math.min(this.params.lastChapterIndex, this.chapters.length - 1), this.params.lastChunkIndex); }
          return;
        }
      }

      // Try current source first
      let loadSuccess = await this.tryLoadFromSource(this.params.sourceCode, this.params.bookUrl, bookKey);
      if (loadSuccess) return;

      // Current source failed — auto-try other associated sources
      hilog.warn(0x9901, TAG, 'Primary source failed, trying alternatives');
      const item = BookshelfManager.getInstance().getItem(bookKey);
      if (item && item.sourceUrls.length > 1) {
        for (const altUrl of item.sourceUrls) {
          if (altUrl === item.activeSourceUrl) continue;
          const src = BookSourceManager.getInstance().getSource(altUrl);
          if (!src || !src.enabled) continue;
          const altBookUrl = BookshelfManager.getInstance().getBookUrl(bookKey, altUrl);
          const altCode = BookSourceManager.getInstance().getSourceCode(altUrl);
          if (!altCode || !altBookUrl) continue;
          if (await this.tryLoadFromSource(altCode, altBookUrl, bookKey)) {
            BookshelfManager.getInstance().switchSource(bookKey, altUrl);
            this.params.sourceCode = altCode; this.params.bookUrl = altBookUrl;
            hilog.info(0x9901, TAG, 'Auto-switched to: %s', src.name);
            return;
          }
        }
      }

      this.errorMsg = '所有书源均无法加载章节，请稍后重试或手动换源';
      hilog.error(0x9901, TAG, 'All sources failed for book: %s', bookKey);
    } catch (e) {
      this.errorMsg = '加载目录失败: ' + (e as Error).message;
      hilog.error(0x9901, TAG, 'Load chapters failed: %s', (e as Error).message);
    } finally {
      this.loading = false;
    }
  }

  private async tryLoadFromSource(sourceCode: string, bookUrl: string, bookKey: string): Promise<boolean> {
    const r = await verifyAndLoadChapters(this.engine, sourceCode, bookUrl);
    if (!r.ok) return false;
    this.chapters = r.chapters;
    ContentCache.getInstance().putChapterList(bookKey, JSON.stringify(r.chapters));
    ContentCache.getInstance().putChapterContent(r.chapters[0].url, r.firstContent);
    if (this.params.autoOpenReader) {
      this.openChapter(Math.min(this.params.lastChapterIndex, this.chapters.length - 1), this.params.lastChunkIndex);
    }
    return true;
  }

  build() {
    Column() {
      // Header
      Row({ space: 8 }) {
        Button('←').width(36).height(36).onClick(() => { router.back(); })
        Column() {
          Text(this.params.bookName || '未知').fontSize(16).fontWeight(FontWeight.Medium).fontColor('#e0e0e0').maxLines(1)
          Text(this.params.author || '').fontSize(12).fontColor('#888').maxLines(1)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }
      .width('100%').padding({ left: 8, right: 8, top: this.statusBarInset })

      if (!this.loading && !this.errorMsg && !this.params.autoOpenReader && this.params.lastChapterIndex > 0 && this.params.lastChapterIndex < this.chapters.length) {
        Button(`继续阅读: ${this.params.lastChapterName || '第' + (this.params.lastChapterIndex + 1) + '章'}`)
          .width('90%').height(44).fontSize(14).backgroundColor('#0D2840').fontColor('#64b5f6')
          .margin({ top: 4, bottom: 4 })
          .onClick(() => { this.openChapter(this.params.lastChapterIndex, this.params.lastChunkIndex); })
      }

      if (this.loading) {
        Column({ space: 8 }) {
          LoadingProgress().width(40).height(40)
          Text(this.params.autoOpenReader ? '正在打开...' : '正在加载目录...').fontSize(14).fontColor('#888')
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else if (this.errorMsg) {
        Column({ space: 8 }) {
          Text(this.errorMsg).fontSize(14).fontColor('#ef5350')
          Button('重试').onClick(() => { this.loadChapters(); })
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        ChapterListItems({ chapters: this.chapters, onItemClick: (idx: number) => { this.openChapter(idx); } })
      }
    }
    .width('100%').height('100%').backgroundColor('#000000')
  }

  private openChapter(index: number, startChunk: number = 0): void {
    const params: Record<string, Object> = {
      'chapterIndex': index,
      'chapterName': this.chapters[index].name,
      'chapterUrl': this.chapters[index].url,
      'bookUrl': this.params.bookUrl,
      'bookName': this.params.bookName,
      'bookKey': this.params.bookKey,
      'sourceCode': this.params.sourceCode,
      'totalChapters': this.chapters.length,
      'chapterList': this.chapters,
      'startChunk': startChunk,
      'startPage': this.params.startPage,
    };
    router.replaceUrl({ url: 'pages/ReaderPage', params: params });
  }
}
