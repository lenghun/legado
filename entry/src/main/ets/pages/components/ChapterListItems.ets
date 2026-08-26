import { ChapterItem } from '../../common/BookSourceEngine';
import { CARD_RADIUS_LARGE, GROUP_RADIUS, LIST_ITEM_PADDING, CHAPTER_ITEM_FONT_SIZE,
  CHAPTER_INDEX_FONT_SIZE, BUTTON_FONT_SIZE, CARD_PADDING_H,
  CARD_SPACING, PAGE_PADDING, TEXT_ON_BUTTON } from '../../common/StyleSpec';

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
      Row({ space: 12 }) {
        TextInput({ placeholder: '搜索章节...', text: this.searchText })
          .fontSize(BUTTON_FONT_SIZE).fontColor($r('app.color.text_primary')).layoutWeight(1)
          .backgroundColor($r('app.color.bg_button')).borderRadius(CARD_RADIUS_LARGE).height(44)
          .onChange((v: string) => { this.searchText = v; })
        if (this.searchText.length > 0) {
          Button('✕').width(44).height(44).fontSize(BUTTON_FONT_SIZE).backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_secondary')).borderRadius(CARD_RADIUS_LARGE)
            .onClick(() => { this.searchText = ''; })
        }
      }
      .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 8, bottom: 8 })
      Column() {
        List({ space: CARD_SPACING, scroller: this.scroller }) {
          ForEach(this.getFilteredChapters(), (item: ChapterItem, fIdx: number) => {
            ListItem() {
              Row() {
                Text(`${this.getOriginalIndex(fIdx) + 1}.`).fontSize(CHAPTER_INDEX_FONT_SIZE)
                  .fontColor(this.getOriginalIndex(fIdx) === this.currentChapterIndex ? TEXT_ON_BUTTON : $r('app.color.text_hint')).width(40)
                Text(item.name).fontSize(CHAPTER_ITEM_FONT_SIZE)
                  .fontColor(this.getOriginalIndex(fIdx) === this.currentChapterIndex ? TEXT_ON_BUTTON : $r('app.color.text_primary'))
                  .maxLines(1).layoutWeight(1)
              }
              .width('100%').height(48)
              .padding({ left: CARD_PADDING_H, right: CARD_PADDING_H })
              .backgroundColor(this.getOriginalIndex(fIdx) === this.currentChapterIndex ? $r('app.color.accent_blue') : $r('app.color.bg_card'))
              .onClick(() => { this.onItemClick(this.getOriginalIndex(fIdx)); })
            }
            }, (item: ChapterItem) => item.name)
        }
        .width('100%').layoutWeight(1)
      }
      .width('100%').layoutWeight(1)
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(GROUP_RADIUS)
      .clip(true)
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
