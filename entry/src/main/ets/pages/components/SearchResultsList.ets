/**
 * SearchResultsList — 搜索结果列表子组件。
 * 从 BookshelfView 提取（P0 拆分），含进度行 + 本地/书源分区 + 单项行。
 * 行为不变，仅 UI 拆分以控制 BookshelfView 行数。
 */
import { SearchResult } from '../../common/SearchSort';

@Component
export struct SearchResultsList {
  @Prop results: SearchResult[];
  @Prop progress: string;
  @Prop searching: boolean;
  onSelect: (item: SearchResult) => void = () => {};

  @Builder SearchResultRow(item: SearchResult) {
    Row({ space: 12 }) {
      Column() {
        Text(item.name).fontSize(17).fontWeight(FontWeight.Medium).fontColor('#e0e0e0').maxLines(1)
        Row({ space: 6 }) {
          Text(item.author).fontSize(13).fontColor('#888').maxLines(1).layoutWeight(1)
          if (item.sourceCount > 1) {
            Text(`${item.sourceCount}源`).fontSize(11).fontColor('#64b5f6')
          }
        }
        if (item.lastChapter) {
          Text(item.lastChapter).fontSize(12).fontColor('#666').maxLines(1)
        }
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)
    }
    .width('100%').padding(14)
    .backgroundColor('#121212')
    .onClick(() => { this.onSelect(item); })
  }

  build() {
    Column() {
      if (this.progress) {
        Text(this.progress)
          .fontSize(12).fontColor(this.searching ? '#64b5f6' : '#888')
          .width('100%').padding({ left: 12, top: 4, bottom: 4 })
      }

      List({ space: 1 }) {
        if (this.results.some((r: SearchResult) => r.isLocal)) {
          ListItem() {
            Text('本地书籍')
              .fontSize(12).fontColor('#666')
              .width('100%').padding({ left: 12, top: 8, bottom: 4 })
          }
        }
        ForEach(this.results.filter((r: SearchResult) => r.isLocal), (item: SearchResult) => {
          ListItem() {
            this.SearchResultRow(item)
          }
        })

        if (this.results.some((r: SearchResult) => !r.isLocal)) {
          ListItem() {
            Text('书源搜索结果')
              .fontSize(12).fontColor('#666')
              .width('100%').padding({ left: 12, top: 8, bottom: 4 })
          }
        }
        ForEach(this.results.filter((r: SearchResult) => !r.isLocal), (item: SearchResult) => {
          ListItem() {
            this.SearchResultRow(item)
          }
        })
      }
      .width('100%').layoutWeight(1)
      .divider({ strokeWidth: 0.5, color: '#1A1A1A', startMargin: 12, endMargin: 12 })
    }
    .width('100%').layoutWeight(1)
  }
}
