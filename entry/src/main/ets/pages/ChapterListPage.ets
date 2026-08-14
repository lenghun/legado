import { router, window } from '@kit.ArkUI';
import { ChapterItem } from '../common/BookSourceEngine';
import { ContentCache } from '../common/ContentCache';
import { BookshelfManager } from '../common/BookshelfManager';
import { LocalBookManager } from '../common/LocalBookManager';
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
  chapterList: ChapterItem[];
}

/**
 * ChapterListPage — 章节目录查看页（薄组件）。
 * UX 重构后不再做加载，直接显示 ReaderPage 传入的 chapterList（或缓存回退）。
 * 选章后 router.back() 返回 ReaderPage，ReaderPage.onPageShow 检测章节变化并加载。
 */
@Entry
@Component
struct ChapterListPage {
  @State chapters: ChapterItem[] = [];
  @State statusBarInset: number = 36;
  private params: BookParams = {
    bookUrl: '', bookName: '', author: '', bookKey: '', sourceCode: '',
    lastChapterIndex: 0, lastChapterName: '', lastChunkIndex: 0,
    autoOpenReader: false, startPage: 0, chapterList: []
  };

  async aboutToAppear(): Promise<void> {
    const args = router.getParams() as BookParams;
    if (args) {
      this.params = args;
      // Chapters from ReaderPage (passed directly) or fallback to cache
      if (args.chapterList && args.chapterList.length > 0) {
        this.chapters = args.chapterList;
      } else if (args.sourceCode === 'local') {
        this.chapters = LocalBookManager.getInstance().getChapterList(args.bookUrl || args.bookKey);
      } else {
        const cached = ContentCache.getInstance().getChapterList(args.bookKey);
        if (cached) this.chapters = JSON.parse(cached) as ChapterItem[];
      }
    }
    try {
      const win = await window.getLastWindow(getContext(this));
      const area = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.statusBarInset = px2vp(area.topRect.height);
    } catch (e) {
      hilog.error(0x9901, TAG, 'getWindowAvoidArea failed: %s', (e as Error).message);
    }
  }

  build() {
    Column() {
      // Header
      Row({ space: 8 }) {
        Button('←').width(36).height(36).onClick(() => { router.back(); })
        Column() {
          Text(this.params.bookName || '未知').fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(1)
          Text(this.params.author || '').fontSize(12).fontColor($r('app.color.text_secondary')).maxLines(1)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }
      .width('100%').padding({ left: 8, right: 8, top: this.statusBarInset })

      // Continue reading button
      if (this.params.lastChapterIndex > 0 && this.params.lastChapterIndex < this.chapters.length) {
        Button(`继续阅读: ${this.params.lastChapterName || '第' + (this.params.lastChapterIndex + 1) + '章'}`)
          .width('90%').height(44).fontSize(14).backgroundColor($r('app.color.accent_blue_bg')).fontColor($r('app.color.accent_blue'))
          .margin({ top: 4, bottom: 4 })
          .onClick(() => { this.openChapter(this.params.lastChapterIndex); })
      }

      ChapterListItems({ chapters: this.chapters, currentChapterIndex: this.params.lastChapterIndex, onItemClick: (idx: number) => { this.openChapter(idx); } })
    }
    .width('100%').height('100%').backgroundColor($r('app.color.bg_main')).expandSafeArea()
  }

  /** UX: Update position + router.back() — ReaderPage.onPageShow detects the change and reloads */
  private openChapter(index: number): void {
    if (this.params.bookKey) {
      BookshelfManager.getInstance().updatePosition(this.params.bookKey, index, this.chapters[index].name, 0);
      BookshelfManager.getInstance().updatePage(this.params.bookKey, 0);
    }
    router.back();
  }
}
