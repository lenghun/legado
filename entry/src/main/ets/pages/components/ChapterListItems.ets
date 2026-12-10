import { ChapterItem } from '@audiobook/source-core';
import { TimerRegistry, ThemeColors } from '@audiobook/shared-infra';
import { LazyArray } from '../../common/ui/LazyArray';
import { chapterKey } from '@audiobook/source-core';
import { CHAPTER_ITEM_FONT_SIZE, CHAPTER_INDEX_FONT_SIZE, PAGE_PADDING } from '../../common/ui/StyleSpec';

@Component
export struct ChapterListItems {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @Prop @Watch('syncData') chapters: ChapterItem[];
  @Prop currentChapterIndex: number = -1;
  @Prop @Watch('syncData') searchText: string = '';
  onItemClick: (idx: number) => void = () => {};
  private scroller: Scroller = new Scroller();
  /** 滚动定位定时器（aboutToDisappear 必须清理，ArkTS 规则 A1） */
  private timers: TimerRegistry = new TimerRegistry();
  /** 章节目录可能上千条：必须 LazyForEach（OCR ArkTS 规则） */
  private ds: LazyArray<ChapterItem> = new LazyArray<ChapterItem>();

  private getFilteredChapters(): ChapterItem[] {
    if (!this.searchText || this.searchText.trim().length === 0) return this.chapters;
    const kw = this.searchText.trim().toLowerCase();
    return this.chapters.filter((c: ChapterItem): boolean => c.name.toLowerCase().includes(kw));
  }

  private getOriginalIndex(filteredIdx: number): number {
    if (!this.searchText || this.searchText.trim().length === 0) return filteredIdx;
    const filtered = this.getFilteredChapters();
    const target = filtered[filteredIdx];
    return this.chapters.indexOf(target);
  }

  aboutToDisappear(): void {
    this.timers.cancelAll();
  }

  private syncData(): void {
    this.ds.reset(this.getFilteredChapters());
  }

  build() {
    // 无色块，极淡分割线分隔，当前章节强调色高亮
    List({ scroller: this.scroller }) {
      LazyForEach(this.ds, (item: ChapterItem, fIdx: number) => {
        ListItem() {
          Row() {
            Text(`${this.getOriginalIndex(fIdx) + 1}.`).fontSize(CHAPTER_INDEX_FONT_SIZE)
              .fontColor(this.getOriginalIndex(fIdx) === this.currentChapterIndex ? this.themeColors.accent : this.themeColors.textHint).width(40)
            Text(item.name).fontSize(CHAPTER_ITEM_FONT_SIZE)
              .fontColor(this.getOriginalIndex(fIdx) === this.currentChapterIndex ? this.themeColors.accent : this.themeColors.textPrimary)
              .fontWeight(this.getOriginalIndex(fIdx) === this.currentChapterIndex ? FontWeight.Bold : FontWeight.Regular)
              .maxLines(1).layoutWeight(1)
          }
          .width('100%').height(48)
          .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
          .onClick(() => { this.onItemClick(this.getOriginalIndex(fIdx)); })
        }
        
      }, (item: ChapterItem) => chapterKey(item))
    }
    .width('100%').layoutWeight(1)
    .cachedCount(12)

  }

  aboutToAppear(): void {
    this.ds.reset(this.getFilteredChapters());
    if (this.currentChapterIndex >= 0) {
      this.timers.after('scroll', 200, (): void => {
        const filtered = this.getFilteredChapters();
        const target = this.chapters[this.currentChapterIndex];
        const fIdx = filtered.indexOf(target);
        if (fIdx >= 0) {
          this.scroller.scrollToIndex(fIdx);
        }
      });
    }
  }
}
