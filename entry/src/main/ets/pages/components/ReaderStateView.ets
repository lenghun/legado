import { BACK_BUTTON_SIZE, BUTTON_RADIUS, TOP_BAR_PADDING_H,
  LOADING_HINT_FONT_SIZE, TEXT_ON_BUTTON,
  CARD_RADIUS_LARGE, EMPTY_STATE_FONT_SIZE, EMPTY_STATE_SUB_FONT_SIZE, BUTTON_FONT_SIZE } from '../../common/StyleSpec';

@Component
export struct ReaderStateView {
  @Prop listLoading: boolean;
  @Prop loading: boolean;
  @Prop content: string;
  @Prop errorMsg: string;
  @Prop totalChapters: number;
  onRetry: () => void = () => {};
  onSwitchSource: () => void = () => {};
  onToggleControls: () => void = () => {};

  build() {
    if (this.listLoading) {
      Column({ space: 16 }) {
        LoadingProgress().width(48).height(48)
        Text('正在加载目录...').fontSize(EMPTY_STATE_FONT_SIZE).fontColor($r('app.color.text_secondary'))
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    } else if (this.loading && !this.content) {
      Column({ space: 16 }) {
        LoadingProgress().width(48).height(48)
        Text('正在加载...').fontSize(EMPTY_STATE_FONT_SIZE).fontColor($r('app.color.text_secondary'))
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    } else if (this.totalChapters === 0 && !this.content) {
      Column({ space: 16 }) {
        Text('📖').fontSize(56)
        Text('无目录').fontSize(EMPTY_STATE_FONT_SIZE).fontColor($r('app.color.text_secondary'))
        Text('该书暂无章节目录').fontSize(EMPTY_STATE_SUB_FONT_SIZE).fontColor($r('app.color.text_hint'))
        Button('显示控制栏', { type: ButtonType.Normal }).height(44)
          .backgroundColor($r('app.color.accent_blue')).fontColor(TEXT_ON_BUTTON)
          .borderRadius(CARD_RADIUS_LARGE).fontSize(BUTTON_FONT_SIZE).padding({ left: 32, right: 32 }).margin({ top: 8 })
          .onClick(() => { this.onToggleControls(); })
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    } else if (this.totalChapters > 0 && !this.content && !this.loading) {
      Column({ space: 16 }) {
        Text('📄').fontSize(56)
        Text('无章节内容').fontSize(EMPTY_STATE_FONT_SIZE).fontColor($r('app.color.text_secondary'))
        Text('该章节暂无内容，可尝试换源').fontSize(EMPTY_STATE_SUB_FONT_SIZE).fontColor($r('app.color.text_hint'))
        Button('显示控制栏', { type: ButtonType.Normal }).height(44)
          .backgroundColor($r('app.color.accent_blue')).fontColor(TEXT_ON_BUTTON)
          .borderRadius(CARD_RADIUS_LARGE).fontSize(BUTTON_FONT_SIZE).padding({ left: 32, right: 32 }).margin({ top: 8 })
          .onClick(() => { this.onToggleControls(); })
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    } else if (this.errorMsg) {
      Column({ space: 16 }) {
        Text('⚠️').fontSize(56)
        Text(this.errorMsg).fontSize(EMPTY_STATE_FONT_SIZE).fontColor($r('app.color.danger_red')).textAlign(TextAlign.Center)
        Row({ space: TOP_BAR_PADDING_H }) {
          Button('重试', { type: ButtonType.Normal }).height(44)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(CARD_RADIUS_LARGE).fontSize(BUTTON_FONT_SIZE).padding({ left: 24, right: 24 })
            .onClick(() => { this.onRetry(); })
          Button('换源', { type: ButtonType.Normal }).height(44)
            .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue')).borderRadius(CARD_RADIUS_LARGE).fontSize(BUTTON_FONT_SIZE).padding({ left: 24, right: 24 })
            .onClick(() => { this.onSwitchSource(); })
        }.margin({ top: 8 })
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    }
  }
}
