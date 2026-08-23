import { BACK_BUTTON_SIZE, BUTTON_RADIUS, TOP_BAR_PADDING_H,
  LOADING_HINT_FONT_SIZE, TEXT_ON_BUTTON } from '../../common/StyleSpec';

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
      Column() { Text('正在加载目录...').fontSize(LOADING_HINT_FONT_SIZE).fontColor($r('app.color.text_secondary')) }
        .width('100%').height('100%').justifyContent(FlexAlign.Center)
    } else if (this.loading && !this.content) {
      Column() { Text('正在加载...').fontSize(LOADING_HINT_FONT_SIZE).fontColor($r('app.color.text_secondary')) }
        .width('100%').height('100%').justifyContent(FlexAlign.Center)
    } else if (this.totalChapters === 0 && !this.content) {
      Column() { Text('无目录').fontSize(LOADING_HINT_FONT_SIZE).fontColor($r('app.color.text_hint')) }
        .width('100%').height('100%').justifyContent(FlexAlign.Center).onClick(() => { this.onToggleControls(); })
    } else if (this.totalChapters > 0 && !this.content && !this.loading) {
      Column() { Text('无章节').fontSize(LOADING_HINT_FONT_SIZE).fontColor($r('app.color.text_hint')) }
        .width('100%').height('100%').justifyContent(FlexAlign.Center).onClick(() => { this.onToggleControls(); })
    } else if (this.errorMsg) {
      Column({ space: 12 }) {
        Text(this.errorMsg).fontSize(LOADING_HINT_FONT_SIZE).fontColor($r('app.color.danger_red')).textAlign(TextAlign.Center)
        Row({ space: TOP_BAR_PADDING_H }) {
          Button('重试', { type: ButtonType.Normal }).height(36)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
            .onClick(() => { this.onRetry(); })
          Button('换源', { type: ButtonType.Normal }).height(36)
            .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue')).borderRadius(BUTTON_RADIUS)
            .onClick(() => { this.onSwitchSource(); })
        }
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    }
  }
}
