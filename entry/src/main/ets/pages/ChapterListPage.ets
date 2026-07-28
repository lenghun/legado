import { router, window } from '@kit.ArkUI';
import { BookSourceEngine, ChapterItem, BookInfo } from '../common/BookSourceEngine';
import { ContentCache } from '../common/ContentCache';
import { BookshelfManager } from '../common/BookshelfManager';
import { LocalBookManager } from '../common/LocalBookManager';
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
      const bookKey = BookshelfManager.makeBookKey(this.params.bookName, this.params.author);

      // Local book — load from LocalBookManager
      if (this.params.sourceCode === 'local') {
        const localKey = this.params.bookUrl || this.params.bookKey;
        const list = LocalBookManager.getInstance().getChapterList(localKey);
        if (list.length === 0) {
          this.errorMsg = '本地书籍数据损坏，请重新导入';
          return;
        }
        this.chapters = list;
        if (this.params.autoOpenReader) {
          const idx = Math.min(this.params.lastChapterIndex, this.chapters.length - 1);
          this.openChapter(idx, this.params.lastChunkIndex);
        }
        return;
      }

      // Remote book — cache first, then fetch
      const cache = ContentCache.getInstance();
      const cached = cache.getChapterList(bookKey);
      if (cached) {
        const list = JSON.parse(cached) as ChapterItem[];
        if (list.length > 0) {
          this.chapters = list;
          if (this.params.autoOpenReader) {
            const idx = Math.min(this.params.lastChapterIndex, this.chapters.length - 1);
            this.openChapter(idx, this.params.lastChunkIndex);
          }
          return;
        }
      }
      const info: BookInfo = await this.engine.bookInfo(this.params.sourceCode, this.params.bookUrl);
      const tocUrl: string = (info && info.tocUrl) ? info.tocUrl : this.params.bookUrl;
      const list = await this.engine.chapterList(this.params.sourceCode, tocUrl);
      if (list.length === 0) {
        this.errorMsg = '未获取到章节，该书源可能不可用或网络异常';
        return;
      }
      this.chapters = list;
      cache.putChapterList(bookKey, JSON.stringify(list));
      if (this.params.autoOpenReader) {
        const idx = Math.min(this.params.lastChapterIndex, this.chapters.length - 1);
        this.openChapter(idx, this.params.lastChunkIndex);
      }
    } catch (e) {
      this.errorMsg = '加载目录失败: ' + (e as Error).message;
      hilog.error(0x9901, TAG, 'Load chapters failed: %s', (e as Error).message);
    } finally {
      this.loading = false;
    }
  }

  build() {
    Column() {
      // Header
      Row({ space: 8 }) {
        Button('←')
          .width(36).height(36)
          .onClick(() => { router.back(); })

        Column() {
          Text(this.params.bookName || '未知')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor('#e0e0e0')
            .maxLines(1)
          Text(this.params.author || '')
            .fontSize(12)
            .fontColor('#888')
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: this.statusBarInset })

      // Continue reading button (only when NOT auto-opening — manual browse mode)
      if (!this.loading && !this.errorMsg && !this.params.autoOpenReader && this.params.lastChapterIndex > 0 && this.params.lastChapterIndex < this.chapters.length) {
        Button(`继续阅读: ${this.params.lastChapterName || '第' + (this.params.lastChapterIndex + 1) + '章'}`)
          .width('90%')
          .height(44)
          .fontSize(14)
          .backgroundColor('#0D2840')
          .fontColor('#64b5f6')
          .margin({ top: 4, bottom: 4 })
          .onClick(() => { this.openChapter(this.params.lastChapterIndex, this.params.lastChunkIndex); })
      }

      if (this.loading) {
        Column({ space: 8 }) {
          LoadingProgress().width(40).height(40)
          Text(this.params.autoOpenReader ? '正在打开...' : '正在加载目录...')
            .fontSize(14).fontColor('#888')
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else if (this.errorMsg) {
        Column({ space: 8 }) {
          Text(this.errorMsg).fontSize(14).fontColor('#ef5350')
          Button('重试').onClick(() => { this.loadChapters(); })
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        List({ space: 1 }) {
          ForEach(this.chapters, (item: ChapterItem, idx: number) => {
            ListItem() {
              Row() {
                Text(`${idx + 1}.`)
                  .fontSize(12).fontColor('#666').width(40)
                Text(item.name)
                  .fontSize(14).fontColor('#e0e0e0').maxLines(1).layoutWeight(1)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .backgroundColor('#121212')
              .onClick(() => { this.openChapter(idx); })
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
        .divider({ strokeWidth: 0.5, color: '#1A1A1A', startMargin: 12, endMargin: 12 })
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
