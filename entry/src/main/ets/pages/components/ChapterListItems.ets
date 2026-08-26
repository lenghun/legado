import { ChapterItem } from '../../common/BookSourceEngine';
import { CHAPTER_ITEM_FONT_SIZE,
  CHAPTER_INDEX_FONT_SIZE,
  PAGE_PADDING, DIVIDER_COLOR } from '../../common/StyleSpec';

@Component
export struct ChapterListItems {
  @Prop chapters: ChapterItem[];
  @Prop currentChapterIndex: number = -1;
  @Prop searchText: string = '';
  onItemClick: (idx: number) => void = () => {};
  private scroller: Scroller = new Scroller();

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

  build() {
    // 无色块，极淡分割线分隔，当前章节强调色高亮
    List({ scroller: this.scroller }) {
      ForEach(this.getFilteredChapters(), (item: ChapterItem, fIdx: number) => {
        ListItem() {
          Row() {
            Text(`${this.getOriginalIndex(fIdx) + 1}.`).fontSize(CHAPTER_INDEX_FONT_SIZE)
              .fontColor(this.getOriginalIndex(fIdx) === this.currentChapterIndex ? $r('app.color.accent_blue') : $r('app.color.text_hint')).width(40)
            Text(item.name).fontSize(CHAPTER_ITEM_FONT_SIZE)
              .fontColor(this.getOriginalIndex(fIdx) === this.currentChapterIndex ? $r('app.color.accent_blue') : $r('app.color.text_primary'))
              .fontWeight(this.getOriginalIndex(fIdx) === this.currentChapterIndex ? FontWeight.Bold : FontWeight.Regular)
              .maxLines(1).layoutWeight(1)
          }
          .width('100%').height(48)
          .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
          .onClick(() => { this.onItemClick(this.getOriginalIndex(fIdx)); })
        }
        
      }, (item: ChapterItem) => item.name)
    }
    .width('100%').layoutWeight(1)

  }

  aboutToAppear(): void {
    if (this.currentChapterIndex >= 0) {
      setTimeout(() => {
        const filtered = this.getFilteredChapters();
        const target = this.chapters[this.currentChapterIndex];
        const fIdx = filtered.indexOf(target);
        if (fIdx >= 0) {
          this.scroller.scrollToIndex(fIdx);
        }
      }, 200);
    }
  }
}
