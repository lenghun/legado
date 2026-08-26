import { BUTTON_RADIUS, TOP_BAR_PADDING_H, TEXT_ON_BUTTON,
  SPEED_LABEL_FONT_SIZE, PLAY_BUTTON_FONT_SIZE, TIMER_FONT_SIZE,
  CARD_RADIUS_LARGE, PAGE_PADDING, CARD_SPACING } from '../../common/StyleSpec';

@Component
export struct ReaderControls {
  @Prop showControls: boolean;
  @Prop content: string;
  @Prop loading: boolean;
  @Prop isPlaying: boolean;
  @Prop isToggling: boolean;
  @Prop speedLabel: string;
  @Prop sleepMinutes: number;
  @Prop sleepRemaining: number;
  onCycleSpeed: () => void = () => {};
  onTogglePlay: () => void = () => {};
  onToggleSleepTimer: () => void = () => {};

  build() {
    if (this.showControls && this.content && !this.loading) {
      Row() {
        if (this.isPlaying) {
          Button(this.speedLabel, { type: ButtonType.Normal }).width(72).height(48)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(CARD_RADIUS_LARGE).fontSize(SPEED_LABEL_FONT_SIZE)
            .onClick(() => { this.onCycleSpeed(); })
          Button('暂停', { type: ButtonType.Normal }).layoutWeight(1).height(48).margin({ left: CARD_SPACING, right: CARD_SPACING })
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(CARD_RADIUS_LARGE).fontSize(PLAY_BUTTON_FONT_SIZE)
            .enabled(!this.isToggling).onClick(() => { this.onTogglePlay(); })
          if (this.sleepMinutes > 0) {
            Button(`${this.sleepRemaining}min`, { type: ButtonType.Normal }).width(72).height(48)
              .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue')).borderRadius(CARD_RADIUS_LARGE).fontSize(TIMER_FONT_SIZE)
              .onClick(() => { this.onToggleSleepTimer(); })
          } else if (this.sleepMinutes === -1) {
            Button('本节后', { type: ButtonType.Normal }).width(72).height(48)
              .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue')).borderRadius(CARD_RADIUS_LARGE).fontSize(TIMER_FONT_SIZE)
              .onClick(() => { this.onToggleSleepTimer(); })
          } else {
            Button('定时', { type: ButtonType.Normal }).width(72).height(48)
              .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(CARD_RADIUS_LARGE)
              .onClick(() => { this.onToggleSleepTimer(); })
          }
        } else {
          Button('听书', { type: ButtonType.Normal }).width('100%').height(48)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(CARD_RADIUS_LARGE).fontSize(PLAY_BUTTON_FONT_SIZE)
            .enabled(!this.isToggling).onClick(() => { this.onTogglePlay(); })
        }
      }.width('100%').justifyContent(FlexAlign.SpaceEvenly).padding({ top: 12, bottom: 36, left: PAGE_PADDING, right: PAGE_PADDING })
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(CARD_RADIUS_LARGE)
      .margin({ left: PAGE_PADDING, right: PAGE_PADDING })
      .position({ x: 0, y: '100%' }).markAnchor({ x: 0, y: '100%' })
    }
  }
}
