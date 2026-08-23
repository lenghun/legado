import { BACK_BUTTON_TEXT, BACK_BUTTON_SIZE, BUTTON_RADIUS, TOP_BAR_PADDING_H,
  LOADING_HINT_FONT_SIZE, TEXT_ON_BUTTON, TITLE_FONT_SIZE, SUBTITLE_FONT_SIZE } from '../../common/StyleSpec';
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
              .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS).onClick(() => { this.onChapterList(); })
            Button('换源', { type: ButtonType.Normal }).height(40)
              .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS).onClick(() => { this.onSwitchSource(); })
          }
        }.width('100%').padding({ left: TOP_BAR_PADDING_H, right: TOP_BAR_PADDING_H, top: this.statusBarInset })
        if (shouldShowReaderActionButtons(this.listLoading, this.loading, this.errorMsg)) {
          Row() {
            Column() {
              Text(this.chapterName).fontSize(TITLE_FONT_SIZE).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(1)
              Text(`${this.bookName} · ${this.currentIdx + 1}/${this.totalChapters}章`)
                .fontSize(SUBTITLE_FONT_SIZE).fontColor($r('app.color.text_hint')).maxLines(1)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          }.width('100%').padding({ left: 16, right: 16, top: 4, bottom: 8 })
        }
      }.width('100%').backgroundColor($r('app.color.bg_main'))
      .border({ width: { bottom: 0.5 }, color: $r('app.color.divider') }).position({ x: 0, y: 0 })
    }
  }
}
