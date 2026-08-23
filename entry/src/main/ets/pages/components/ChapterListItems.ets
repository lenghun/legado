import { ChapterItem } from '../../common/BookSourceEngine';
import { BUTTON_RADIUS, LIST_ITEM_PADDING, CHAPTER_ITEM_FONT_SIZE,
  CHAPTER_INDEX_FONT_SIZE, BUTTON_FONT_SIZE } from '../../common/StyleSpec';

@Component
export struct ChapterListItems {
  @Prop chapters: ChapterItem[];
  @Prop currentChapterIndex: number = -1;
  onItemClick: (idx: number) => void = () => {};
  @State searchText: string = '';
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
    Column() {
      Row({ space: 8 }) {
        TextInput({ placeholder: '搜索章节...', text: this.searchText })
          .fontSize(BUTTON_FONT_SIZE).fontColor($r('app.color.text_primary')).layoutWeight(1)
          .backgroundColor($r('app.color.bg_button')).borderRadius(8).height(36)
          .onChange((v: string) => { this.searchText = v; })
        if (this.searchText.length > 0) {
          Button('✕').width(36).height(36).fontSize(BUTTON_FONT_SIZE).backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_secondary')).borderRadius(BUTTON_RADIUS)
            .onClick(() => { this.searchText = ''; })
        }
      }
      .width('100%').padding({ left: 12, right: 12, top: 4, bottom: 4 })
      List({ space: 1, scroller: this.scroller }) {
        ForEach(this.getFilteredChapters(), (item: ChapterItem, fIdx: number) => {
          ListItem() {
            Row() {
              Text(`${this.getOriginalIndex(fIdx) + 1}.`).fontSize(CHAPTER_INDEX_FONT_SIZE).fontColor($r('app.color.text_hint')).width(40)
              Text(item.name).fontSize(CHAPTER_ITEM_FONT_SIZE)
                .fontColor(this.getOriginalIndex(fIdx) === this.currentChapterIndex ? $r('app.color.accent_blue') : $r('app.color.text_primary'))
                .maxLines(1).layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: LIST_ITEM_PADDING, bottom: LIST_ITEM_PADDING })
            .backgroundColor(this.getOriginalIndex(fIdx) === this.currentChapterIndex ? $r('app.color.accent_blue_bg') : $r('app.color.bg_card'))
            .onClick(() => { this.onItemClick(this.getOriginalIndex(fIdx)); })
          }
          }, (item: ChapterItem) => item.name)
      }
      .width('100%')
      .layoutWeight(1)
      .divider({ strokeWidth: 0.5, color: $r('app.color.divider'), startMargin: 12, endMargin: 12 })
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
