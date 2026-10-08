import { SearchResult, makeSearchKey } from '../../common/SearchSort';
import { isNoticeChapter } from '../../common/SwitchSourceManager';
import { BookshelfManager } from '../../common/BookshelfManager';
import { SEARCH_RESULT_TITLE_FONT_SIZE, EMPTY_STATE_FONT_SIZE, STATUS_LINE_FONT_SIZE,
  TAG_FONT_SIZE, META_FONT_SIZE, AUTHOR_FONT_SIZE, HINT_SMALL_FONT_SIZE,
  BTN_UNIFORM_RADIUS, CARD_PADDING_H, PAGE_PADDING, DIVIDER_COLOR } from '../../common/StyleSpec';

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
      // 左列：书名行（书名+已在书架+N源）+作者行
      Column({ space: 4 }) {
        Row({ space: 8 }) {
          Text(item.name).fontSize(SEARCH_RESULT_TITLE_FONT_SIZE).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(1).layoutWeight(1)
          if (this.isInShelf(item)) {
            Text('已在书架').fontSize(TAG_FONT_SIZE).fontColor($r('app.color.accent_blue'))
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor($r('app.color.accent_blue_bg')).borderRadius(BTN_UNIFORM_RADIUS)
          }
          if (item.sourceCount > 1) {
            Text(`${item.sourceCount}源`).fontSize(META_FONT_SIZE).fontColor($r('app.color.text_secondary'))
          }
        }
        Text(item.author).fontSize(AUTHOR_FONT_SIZE).fontColor($r('app.color.text_secondary')).maxLines(1)
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)

      // 右列：章节数（-1时显示探测失败状态）+最新章名，右对齐
      Column({ space: 4 }) {
        if (item.chapterCount >= 0) {
          Row({ space: 4 }) {
            Text(`${item.chapterCount}章`).fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint'))
            Text(`${item.sourceCount}源`).fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint'))
          }
        } else if (item.probeStatus) {
          Text(item.probeStatus).fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint'))
        }
        if (item.lastChapter && !isNoticeChapter(item.lastChapter)) {
          Text(item.lastChapter).fontSize(HINT_SMALL_FONT_SIZE).fontColor($r('app.color.text_hint')).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.End).justifyContent(FlexAlign.Center)
    }
    .width('100%').padding({ left: CARD_PADDING_H, right: CARD_PADDING_H, top: 12, bottom: 12 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => { this.onSelect(item); })
  }

  build() {
    Column() {
      if (this.progress) {
        Text(this.progress)
          .fontSize(STATUS_LINE_FONT_SIZE).fontColor(this.searching ? $r('app.color.accent_blue') : $r('app.color.text_secondary'))
          .width('100%').padding({ left: PAGE_PADDING, top: 4, bottom: 4 })
      }
      if (this.results.length === 0 && !this.searching) {
        Text('暂无搜索结果').fontSize(EMPTY_STATE_FONT_SIZE).fontColor($r('app.color.text_hint'))
          .width('100%').textAlign(TextAlign.Center).padding({ top: 60 })
      } else {
        // 无色块，极淡分割线分隔
        List() {
          if (this.localResults.length > 0) {
            ListItem() {
              Text('本地书籍').fontSize(HINT_SMALL_FONT_SIZE).fontColor($r('app.color.text_hint'))
                .width('100%').padding({ left: CARD_PADDING_H, top: 8, bottom: 4 })
            }
          }
          ForEach(this.localResults, (item: SearchResult) => {
            ListItem() { this.SearchResultRow(item) }
            
          }, (item: SearchResult) => `${item.name}_${item.author}`)
          if (this.remoteResults.length > 0) {
            ListItem() {
              Text('书源搜索结果').fontSize(HINT_SMALL_FONT_SIZE).fontColor($r('app.color.text_hint'))
                .width('100%').padding({ left: CARD_PADDING_H, top: 8, bottom: 4 })
            }
          }
          ForEach(this.remoteResults, (item: SearchResult) => {
            ListItem() { this.SearchResultRow(item) }
            
          }, (item: SearchResult) => `${item.name}_${item.author}`)
        }
        .width('100%').layoutWeight(1)
      }
    }.width('100%').layoutWeight(1)
  }
}
