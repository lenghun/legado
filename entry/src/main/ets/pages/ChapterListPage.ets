import { router, window } from '@kit.ArkUI';
import { ChapterItem } from '../common/BookSourceEngine';
import { ContentCache } from '../common/ContentCache';
import { BookshelfManager } from '../common/BookshelfManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { ChapterListItems } from './components/ChapterListItems';
import { BACK_BUTTON_TEXT, BACK_BUTTON_SIZE, BUTTON_RADIUS, TOP_BAR_PADDING_H,
  TITLE_FONT_SIZE, SUBTITLE_FONT_SIZE, STATUS_BAR_INSET_DEFAULT,
  CONTINUE_BUTTON_HEIGHT, CONTINUE_BUTTON_FONT_SIZE, TEXT_ON_BUTTON } from '../common/StyleSpec';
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
 * 风格与主界面统一：返回按钮(bg_button+白字+borderRadius8)、标题(16/Medium/text_primary)、
 * 副标题(12/text_secondary)、背景(bg_main)、状态栏适配(getWindowAvoidArea fallback 36)。
 */
@Entry
@Component
struct ChapterListPage {
  @State chapters: ChapterItem[] = [];
  @State statusBarInset: number = STATUS_BAR_INSET_DEFAULT;
  private params: BookParams = {
    bookUrl: '', bookName: '', author: '', bookKey: '', sourceCode: '',
    lastChapterIndex: 0, lastChapterName: '', lastChunkIndex: 0,
    autoOpenReader: false, startPage: 0, chapterList: []
  };

  async aboutToAppear(): Promise<void> {
    const args = router.getParams() as BookParams;
    if (args) {
      this.params = args;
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
      // Header — 与主界面统一：返回按钮(bg_button+白字+borderRadius8)
      Row({ space: TOP_BAR_PADDING_H }) {
        Button(BACK_BUTTON_TEXT, { type: ButtonType.Normal })
          .width(BACK_BUTTON_SIZE).height(BACK_BUTTON_SIZE)
          .backgroundColor($r('app.color.bg_button'))
          .fontColor($r('app.color.text_primary'))
          .borderRadius(BUTTON_RADIUS)
          .onClick(() => { router.back(); })
        Column() {
          Text(this.params.bookName || '未知')
            .fontSize(TITLE_FONT_SIZE).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).maxLines(1)
          Text(this.params.author || '')
            .fontSize(SUBTITLE_FONT_SIZE)
            .fontColor($r('app.color.text_secondary')).maxLines(1)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }
      .width('100%')
      .padding({ left: TOP_BAR_PADDING_H, right: TOP_BAR_PADDING_H,
        top: this.statusBarInset, bottom: 8 })

      // Continue reading button — 与主界面按钮风格统一(bg_button+白字+borderRadius8)
      if (this.params.lastChapterIndex > 0 && this.params.lastChapterIndex < this.chapters.length) {
        Button(`继续阅读: ${this.params.lastChapterName || '第' + (this.params.lastChapterIndex + 1) + '章'}`,
          { type: ButtonType.Normal })
          .width('90%').height(CONTINUE_BUTTON_HEIGHT)
          .fontSize(CONTINUE_BUTTON_FONT_SIZE)
          .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON)
          .borderRadius(BUTTON_RADIUS)
          .margin({ top: 4, bottom: 4 })
          .onClick(() => { this.openChapter(this.params.lastChapterIndex); })
      }

      ChapterListItems({
        chapters: this.chapters,
        currentChapterIndex: this.params.lastChapterIndex,
        onItemClick: (idx: number) => { this.openChapter(idx); }
      })
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg_main')).expandSafeArea()
  }

  /** UX: Update position + router.back() — ReaderPage.onPageShow detects the change and reloads */
  private openChapter(index: number): void {
    if (this.params.bookKey && index >= 0 && index < this.chapters.length) {
      BookshelfManager.getInstance().updatePositionAndPage(this.params.bookKey, index, this.chapters[index].name, 0, 0);
    }
    router.back();
  }
}
