import { BUTTON_RADIUS, TOP_BAR_PADDING_H, TEXT_ON_BUTTON } from '../../common/StyleSpec';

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
          Button(this.speedLabel, { type: ButtonType.Normal }).width(72).height(44)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS).fontSize(15)
            .onClick(() => { this.onCycleSpeed(); })
          Button('暂停', { type: ButtonType.Normal }).layoutWeight(1).height(44).margin({ left: TOP_BAR_PADDING_H, right: TOP_BAR_PADDING_H })
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS).fontSize(18)
            .enabled(!this.isToggling).onClick(() => { this.onTogglePlay(); })
          if (this.sleepMinutes > 0) {
            Button(`${this.sleepRemaining}min`, { type: ButtonType.Normal }).width(72).height(44)
              .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue')).borderRadius(BUTTON_RADIUS).fontSize(13)
              .onClick(() => { this.onToggleSleepTimer(); })
          } else if (this.sleepMinutes === -1) {
            Button('本节后', { type: ButtonType.Normal }).width(72).height(44)
              .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue')).borderRadius(BUTTON_RADIUS).fontSize(13)
              .onClick(() => { this.onToggleSleepTimer(); })
          } else {
            Button('定时', { type: ButtonType.Normal }).width(72).height(44)
              .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
              .onClick(() => { this.onToggleSleepTimer(); })
          }
        } else {
          Button('听书', { type: ButtonType.Normal }).width('100%').height(44)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS).fontSize(18)
            .enabled(!this.isToggling).onClick(() => { this.onTogglePlay(); })
        }
      }.width('100%').justifyContent(FlexAlign.SpaceEvenly).padding({ top: 8, bottom: 32, left: 16, right: 16 })
      .backgroundColor($r('app.color.bg_card')).border({ width: { top: 0.5 }, color: $r('app.color.divider') })
      .position({ x: 0, y: '100%' }).markAnchor({ x: 0, y: '100%' })
    }
  }
}
