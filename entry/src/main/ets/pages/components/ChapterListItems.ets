import { ChapterItem } from '../../common/BookSourceEngine';

/**
 * ChapterListItems — sub-component rendering the chapter list.
 * Extracted from ChapterListPage to reduce page line count.
 * Pattern matches SearchResultsList.ets (extracted from BookshelfView).
 */
@Component
export struct ChapterListItems {
  @Prop chapters: ChapterItem[];
  onItemClick: (idx: number) => void = () => {};

  build() {
    List({ space: 1 }) {
      ForEach(this.chapters, (item: ChapterItem, idx: number) => {
        ListItem() {
          Row() {
            Text(`${idx + 1}.`).fontSize(12).fontColor('#666').width(40)
            Text(item.name).fontSize(14).fontColor('#e0e0e0').maxLines(1).layoutWeight(1)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .backgroundColor('#121212')
          .onClick(() => { this.onItemClick(idx); })
        }
      })
    }
    .width('100%')
    .layoutWeight(1)
    .divider({ strokeWidth: 0.5, color: '#1A1A1A', startMargin: 12, endMargin: 12 })
  }
}
