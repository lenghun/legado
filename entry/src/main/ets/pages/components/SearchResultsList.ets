import { SearchResult, makeSearchKey } from '@audiobook/source-core';
import { LazyArray } from '../../common/ui/LazyArray';
import { BookshelfManager } from '../../common/bookshelf/BookshelfManager';
import { SEARCH_RESULT_TITLE_FONT_SIZE, EMPTY_STATE_FONT_SIZE, STATUS_LINE_FONT_SIZE,
  TAG_FONT_SIZE, META_FONT_SIZE, AUTHOR_FONT_SIZE,
  BTN_UNIFORM_RADIUS, CARD_PADDING_H, PAGE_PADDING } from '../../common/ui/StyleSpec';
import { ThemeColors } from '@audiobook/shared-infra';

@Component
export struct SearchResultsList {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @Prop progress: string;
  @Prop searching: boolean;
  onSelect: (item: SearchResult) => void = () => {};
  /** 结果上限 100 条：按 ArkTS 规则用 LazyForEach */
  private ds: LazyArray<SearchResult> = new LazyArray<SearchResult>();
  @Watch('syncResults') @Prop results: SearchResult[];

  private syncResults(): void {
    this.ds.reset(this.results);
  }

  aboutToAppear(): void {
    this.syncResults(); // 首帧：@Prop 初值不会触发 @Watch
  }

  private isInShelf(item: SearchResult): boolean {
    const key = makeSearchKey(item.name, item.author);
    return BookshelfManager.getInstance().getBookshelf().some((b) =>
      makeSearchKey(b.bookName, b.author) === key
    );
  }

  @Builder SearchResultRow(item: SearchResult) {
    Row({ space: 12 }) {
      // 左列：书名行（书名+已在书架）+作者行
      Column({ space: 4 }) {
        Row({ space: 8 }) {
          Text(item.name).fontSize(SEARCH_RESULT_TITLE_FONT_SIZE).fontWeight(FontWeight.Medium).fontColor(this.themeColors.textPrimary).maxLines(1).layoutWeight(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.isInShelf(item)) {
            Text($r('app.string.search_in_shelf')).fontSize(TAG_FONT_SIZE).fontColor(this.themeColors.accent)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(this.themeColors.accentBg).borderRadius(BTN_UNIFORM_RADIUS)
          }
        }
                    Text(item.author.length > 0 ? item.author : '未知作者').fontSize(AUTHOR_FONT_SIZE).fontColor(this.themeColors.textSecondary).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        // 2026-11-19：搜索结果补「最新章节」——用户反馈只看书名+作者+源数，无法判断这本书更没更新
        if (item.lastChapter && item.lastChapter.trim().length > 0) {
          Text(item.lastChapter).fontSize(TAG_FONT_SIZE).fontColor(this.themeColors.textHint).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)

      // 右列：源数（搜书只要书名+作者+源数）
      Column() {
        Text(`${item.sourceCount}源`).fontSize(META_FONT_SIZE).fontColor(this.themeColors.textHint)
      }
      .constraintSize({ maxWidth: '40%' })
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
          .fontSize(STATUS_LINE_FONT_SIZE).fontColor(this.searching ? this.themeColors.accent : this.themeColors.textSecondary)
          .width('100%').padding({ left: PAGE_PADDING, top: 4, bottom: 4 })
      }
      if (this.results.length === 0 && !this.searching) {
        Text($r('app.string.search_empty')).fontSize(EMPTY_STATE_FONT_SIZE).fontColor(this.themeColors.textHint)
          .width('100%').textAlign(TextAlign.Center).padding({ top: 60 })
      } else {
        // 无色块，极淡分割线分隔
        List() {
          LazyForEach(this.ds, (item: SearchResult) => {
            ListItem() { this.SearchResultRow(item) }
          }, (item: SearchResult) => `${item.name}_${item.author}`)
        }
        .width('100%').layoutWeight(1)
        .cachedCount(8)
      }
    }.width('100%').layoutWeight(1)
  }
}
