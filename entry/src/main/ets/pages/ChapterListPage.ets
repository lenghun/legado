import { router, window } from '@kit.ArkUI';
import { ChapterItem } from '@audiobook/source-core';
import { CacheService } from '../common/reader/CacheService';
import { BookshelfManager } from '../common/bookshelf/BookshelfManager';
import { LocalBookManager } from '../common/bookshelf/LocalBookManager';
import { ChapterListItems } from './components/ChapterListItems';
import { BACK_BUTTON_TEXT,
  BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS,
  SEARCH_UNIFORM_HEIGHT, SEARCH_UNIFORM_RADIUS,
  TOP_BAR_PADDING_H,
  PAGE_PADDING, BUTTON_FONT_SIZE } from '../common/ui/StyleSpec';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ThemeColors } from '@audiobook/shared-infra';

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
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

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
        const cached = CacheService.getChapterList(args.bookKey);
        if (cached) this.chapters = cached;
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
      // 顶部栏：返回+搜索框并排，圆角20高度48，和书架页搜索栏统一
      Row({ space: TOP_BAR_PADDING_H }) {
        Button(BACK_BUTTON_TEXT, { type: ButtonType.Normal })
          .width(BTN_UNIFORM_HEIGHT).height(BTN_UNIFORM_HEIGHT)
          .backgroundColor(this.themeColors.bgButton)
          .fontColor(this.themeColors.textPrimary)
          .borderRadius(BTN_UNIFORM_RADIUS)
          .onClick(() => { router.back(); })
        TextInput({ placeholder: '搜索章节...', text: this.searchText })
          .fontSize(BUTTON_FONT_SIZE).fontColor(this.themeColors.textPrimary).layoutWeight(1)
          .height(SEARCH_UNIFORM_HEIGHT)
          .backgroundColor(this.themeColors.bgButton).borderRadius(SEARCH_UNIFORM_RADIUS)
          .placeholderColor(this.themeColors.textHint)
          .onChange((v: string) => { this.searchText = v; })
        if (this.searchText.length > 0) {
          Button('✕').width(BTN_UNIFORM_HEIGHT).height(BTN_UNIFORM_HEIGHT).fontSize(BUTTON_FONT_SIZE)
            .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textSecondary).borderRadius(BTN_UNIFORM_RADIUS)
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
    .backgroundColor(this.themeColors.bgMain).expandSafeArea()
  }

    private openChapter(index: number): void {
    if (this.params.bookKey && index >= 0 && index < this.chapters.length) {
      BookshelfManager.getInstance().updatePositionAndPage(this.params.bookKey, index, this.chapters[index].name, 0, 0);
    }
    router.back();
  }
}
