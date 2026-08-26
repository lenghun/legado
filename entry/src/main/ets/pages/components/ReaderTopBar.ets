import { BACK_BUTTON_TEXT, BACK_BUTTON_SIZE, BUTTON_RADIUS, TOP_BAR_PADDING_H,
  LOADING_HINT_FONT_SIZE, TEXT_ON_BUTTON, TITLE_FONT_SIZE, SUBTITLE_FONT_SIZE,
  CARD_RADIUS_LARGE, PAGE_PADDING, TITLE_LARGE, TITLE_MARGIN_BOTTOM } from '../../common/StyleSpec';
import { shouldShowReaderTopBar, shouldShowReaderActionButtons } from '../../common/UiVisibility';

@Component
export struct ReaderTopBar {
  @Prop showControls: boolean;
  @Prop listLoading: boolean;
  @Prop loading: boolean;
  @Prop errorMsg: string;
  @Prop statusBarInset: number;
  @Prop currentIdx: number;
  @Prop totalChapters: number;
  @Prop bookName: string;
  chapterName: string = '';
  onBack: () => void = () => {};
  onChapterList: () => void = () => {};
  onSwitchSource: () => void = () => {};

  build() {
    if (shouldShowReaderTopBar(this.showControls, this.listLoading, this.loading, this.errorMsg)) {
      Column() {
        Row() {
          Button(BACK_BUTTON_TEXT, { type: ButtonType.Normal }).width(BACK_BUTTON_SIZE).height(BACK_BUTTON_SIZE)
            .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_primary')).borderRadius(BUTTON_RADIUS)
            .onClick(() => { this.onBack(); })
          if (shouldShowReaderActionButtons(this.listLoading, this.loading, this.errorMsg)) {
            Button('目录', { type: ButtonType.Normal }).height(40).layoutWeight(1).margin({ left: TOP_BAR_PADDING_H, right: TOP_BAR_PADDING_H })
              .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(CARD_RADIUS_LARGE).onClick(() => { this.onChapterList(); })
            Button('换源', { type: ButtonType.Normal }).height(40)
              .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(CARD_RADIUS_LARGE).onClick(() => { this.onSwitchSource(); })
          }
        }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: this.statusBarInset, bottom: 8 })
        if (shouldShowReaderActionButtons(this.listLoading, this.loading, this.errorMsg)) {
          Row() {
            Column() {
              Text(this.chapterName).fontSize(TITLE_LARGE).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(1).margin({ bottom: 4 })
              Text(`${this.bookName} · ${this.currentIdx + 1}/${this.totalChapters}章`)
                .fontSize(SUBTITLE_FONT_SIZE).fontColor($r('app.color.text_hint')).maxLines(1)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 4, bottom: 12 })
        }
      }.width('100%').backgroundColor($r('app.color.bg_main'))
      .position({ x: 0, y: 0 })
    }
  }
}
