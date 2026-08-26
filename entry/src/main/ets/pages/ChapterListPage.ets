import { router, window } from '@kit.ArkUI';
import { ChapterItem } from '../common/BookSourceEngine';
import { ContentCache } from '../common/ContentCache';
import { BookshelfManager } from '../common/BookshelfManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { ChapterListItems } from './components/ChapterListItems';
import { BACK_BUTTON_TEXT, BACK_BUTTON_SIZE, BUTTON_RADIUS, TOP_BAR_PADDING_H,
  CARD_RADIUS_LARGE, PAGE_PADDING, BUTTON_FONT_SIZE } from '../common/StyleSpec';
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

@Entry
@Component
struct ChapterListPage {
  @State chapters: ChapterItem[] = [];
  @State statusBarInset: number = 36;
  @State searchText: string = '';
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
      // 返回 + 搜索并排，删掉书名作者
      Row({ space: TOP_BAR_PADDING_H }) {
        Button(BACK_BUTTON_TEXT, { type: ButtonType.Normal })
          .width(BACK_BUTTON_SIZE).height(BACK_BUTTON_SIZE)
          .backgroundColor($r('app.color.bg_button'))
          .fontColor($r('app.color.text_primary'))
          .borderRadius(BUTTON_RADIUS)
          .onClick(() => { router.back(); })
        TextInput({ placeholder: '搜索章节...', text: this.searchText })
          .fontSize(BUTTON_FONT_SIZE).fontColor($r('app.color.text_primary')).layoutWeight(1)
          .backgroundColor($r('app.color.bg_button')).borderRadius(CARD_RADIUS_LARGE).height(44)
          .placeholderColor($r('app.color.text_hint'))
          .onChange((v: string) => { this.searchText = v; })
        if (this.searchText.length > 0) {
          Button('✕').width(44).height(44).fontSize(BUTTON_FONT_SIZE)
            .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_secondary')).borderRadius(CARD_RADIUS_LARGE)
            .onClick(() => { this.searchText = ''; })
        }
      }
      .width('100%')
      .padding({ left: PAGE_PADDING, right: PAGE_PADDING,
        top: this.statusBarInset, bottom: 8 })

      ChapterListItems({
        chapters: this.chapters,
        currentChapterIndex: this.params.lastChapterIndex,
        searchText: this.searchText,
        onItemClick: (idx: number) => { this.openChapter(idx); }
      })
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg_main')).expandSafeArea()
  }

    private openChapter(index: number): void {
    if (this.params.bookKey && index >= 0 && index < this.chapters.length) {
      BookshelfManager.getInstance().updatePositionAndPage(this.params.bookKey, index, this.chapters[index].name, 0, 0);
    }
    router.back();
  }
}
