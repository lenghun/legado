import { BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS, EMPTY_STATE_FONT_SIZE, EMPTY_STATE_SUB_FONT_SIZE, BUTTON_FONT_SIZE, TOP_BAR_PADDING_H } from '../../common/ui/StyleSpec';
import { ThemeColors } from '@audiobook/shared-infra';

@Component
export struct ReaderStateView {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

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
      // 居中紧凑，不撑满
      Column({ space: 16 }) {
        LoadingProgress().width(48).height(48)
        Text($r('app.string.reader_loading_toc')).fontSize(EMPTY_STATE_FONT_SIZE).fontColor(this.themeColors.textSecondary)
      }.justifyContent(FlexAlign.Center)
    } else if (this.loading && !this.content) {
      Column({ space: 16 }) {
        LoadingProgress().width(48).height(48)
        Text($r('app.string.reader_loading')).fontSize(EMPTY_STATE_FONT_SIZE).fontColor(this.themeColors.textSecondary)
      }.justifyContent(FlexAlign.Center)
    } else if (this.totalChapters === 0 && !this.content) {
      // 图标+提示+按钮，居中紧凑
      Column({ space: 16 }) {
        Text('📖').fontSize(56)
        Text($r('app.string.reader_no_toc')).fontSize(EMPTY_STATE_FONT_SIZE).fontColor(this.themeColors.textSecondary)
        Text($r('app.string.reader_no_toc_hint')).fontSize(EMPTY_STATE_SUB_FONT_SIZE).fontColor(this.themeColors.textHint)
        Button('显示控制栏', { type: ButtonType.Normal }).height(BTN_UNIFORM_HEIGHT)
          .backgroundColor(this.themeColors.accent).fontColor(this.themeColors.onButton)
          .borderRadius(BTN_UNIFORM_RADIUS).fontSize(BUTTON_FONT_SIZE).padding({ left: 32, right: 32 }).margin({ top: 8 })
          .onClick(() => { this.onToggleControls(); })
      }.justifyContent(FlexAlign.Center)
    } else if (this.totalChapters > 0 && !this.content && !this.loading) {
      Column({ space: 16 }) {
        Text('📄').fontSize(56)
        Text($r('app.string.reader_no_content')).fontSize(EMPTY_STATE_FONT_SIZE).fontColor(this.themeColors.textSecondary)
        Text($r('app.string.reader_no_content_hint')).fontSize(EMPTY_STATE_SUB_FONT_SIZE).fontColor(this.themeColors.textHint)
        Button('显示控制栏', { type: ButtonType.Normal }).height(BTN_UNIFORM_HEIGHT)
          .backgroundColor(this.themeColors.accent).fontColor(this.themeColors.onButton)
          .borderRadius(BTN_UNIFORM_RADIUS).fontSize(BUTTON_FONT_SIZE).padding({ left: 32, right: 32 }).margin({ top: 8 })
          .onClick(() => { this.onToggleControls(); })
      }.justifyContent(FlexAlign.Center)
    } else if (this.errorMsg) {
      Column({ space: 16 }) {
        Text('⚠️').fontSize(56)
        Text(this.errorMsg).fontSize(EMPTY_STATE_FONT_SIZE).fontColor(this.themeColors.danger).textAlign(TextAlign.Center)
        Row({ space: TOP_BAR_PADDING_H }) {
          Button('重试', { type: ButtonType.Normal }).height(BTN_UNIFORM_HEIGHT)
            .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS).fontSize(BUTTON_FONT_SIZE).padding({ left: 24, right: 24 })
            .onClick(() => { this.onRetry(); })
          Button('换源', { type: ButtonType.Normal }).height(BTN_UNIFORM_HEIGHT)
            .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.accent).borderRadius(BTN_UNIFORM_RADIUS).fontSize(BUTTON_FONT_SIZE).padding({ left: 24, right: 24 })
            .onClick(() => { this.onSwitchSource(); })
        }.margin({ top: 8 })
      }.justifyContent(FlexAlign.Center)
    }
  }
}
