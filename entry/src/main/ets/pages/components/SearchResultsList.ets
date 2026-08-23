import { SearchResult, makeSearchKey } from '../../common/SearchSort';
import { BookshelfManager } from '../../common/BookshelfManager';
import { SEARCH_RESULT_TITLE_FONT_SIZE, EMPTY_STATE_FONT_SIZE, STATUS_LINE_FONT_SIZE,
  TAG_FONT_SIZE, META_FONT_SIZE, AUTHOR_FONT_SIZE, HINT_SMALL_FONT_SIZE } from '../../common/StyleSpec';

@Component
export struct SearchResultsList {
  @Prop @Watch('onResultsChange') results: SearchResult[];
  @Prop progress: string;
  @Prop searching: boolean;
  @State localResults: SearchResult[] = [];
  @State remoteResults: SearchResult[] = [];
  onSelect: (item: SearchResult) => void = () => {};

  aboutToAppear(): void { this.splitResults(); }
  private onResultsChange(): void { this.splitResults(); }

  /** 单次遍历缓存 local+remote，避免 2×some+2×filter 共 4 次遍历 */
  private splitResults(): void {
    const local: SearchResult[] = [];
    const remote: SearchResult[] = [];
    for (let i = 0; i < this.results.length; i++) {
      const item = this.results[i];
      if (item.isLocal) { local.push(item); } else { remote.push(item); }
    }
    this.localResults = local;
    this.remoteResults = remote;
  }

  private isInShelf(item: SearchResult): boolean {
    const key = makeSearchKey(item.name, item.author);
    return BookshelfManager.getInstance().getBookshelf().some((b) =>
      makeSearchKey(b.bookName, b.author) === key
    );
  }

  @Builder SearchResultRow(item: SearchResult) {
    Row({ space: 12 }) {
      Column() {
        Row({ space: 6 }) {
          Text(item.name).fontSize(SEARCH_RESULT_TITLE_FONT_SIZE).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(1).layoutWeight(1)
          if (this.isInShelf(item)) {
            Text('已在书架').fontSize(TAG_FONT_SIZE).fontColor($r('app.color.accent_blue'))
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor($r('app.color.accent_blue_bg')).borderRadius(4)
          }
          if (item.sourceCount > 1) {
            Text(`${item.sourceCount}源`).fontSize(META_FONT_SIZE).fontColor($r('app.color.text_secondary'))
          }
        }
        Row({ space: 6 }) {
          Text(item.author).fontSize(AUTHOR_FONT_SIZE).fontColor($r('app.color.text_secondary')).maxLines(1).layoutWeight(1)
        }
        if (item.lastChapter) {
          Text(item.lastChapter).fontSize(HINT_SMALL_FONT_SIZE).fontColor($r('app.color.text_hint')).maxLines(1)
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
    }
    .width('100%').padding(14).backgroundColor($r('app.color.bg_card'))
    .onClick(() => { this.onSelect(item); })
  }

  build() {
    Column() {
      if (this.progress) {
        Text(this.progress)
          .fontSize(STATUS_LINE_FONT_SIZE).fontColor(this.searching ? $r('app.color.accent_blue') : $r('app.color.text_secondary'))
          .width('100%').padding({ left: 12, top: 4, bottom: 4 })
      }
      List({ space: 1 }) {
        if (this.results.length === 0 && !this.searching) {
          ListItem() {
            Text('暂无搜索结果').fontSize(EMPTY_STATE_FONT_SIZE).fontColor($r('app.color.text_hint'))
              .width('100%').textAlign(TextAlign.Center).padding({ top: 40 })
          }
        }
        if (this.localResults.length > 0) {
          ListItem() {
            Text('本地书籍').fontSize(HINT_SMALL_FONT_SIZE).fontColor($r('app.color.text_hint'))
              .width('100%').padding({ left: 12, top: 8, bottom: 4 })
          }
        }
        ForEach(this.localResults, (item: SearchResult) => {
          ListItem() { this.SearchResultRow(item) }
        }, (item: SearchResult) => `${item.name}_${item.author}`)
        if (this.remoteResults.length > 0) {
          ListItem() {
            Text('书源搜索结果').fontSize(HINT_SMALL_FONT_SIZE).fontColor($r('app.color.text_hint'))
              .width('100%').padding({ left: 12, top: 8, bottom: 4 })
          }
        }
        ForEach(this.remoteResults, (item: SearchResult) => {
          ListItem() { this.SearchResultRow(item) }
        }, (item: SearchResult) => `${item.name}_${item.author}`)
      }
      .width('100%').layoutWeight(1)
      .divider({ strokeWidth: 0.5, color: $r('app.color.divider'), startMargin: 12, endMargin: 12 })
    }.width('100%').layoutWeight(1)
  }
}
