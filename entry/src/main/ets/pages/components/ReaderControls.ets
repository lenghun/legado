import { BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS,
  TEXT_ON_BUTTON,
  SPEED_LABEL_FONT_SIZE, PLAY_BUTTON_FONT_SIZE, TIMER_FONT_SIZE,
  PAGE_PADDING, FLOAT_MENU_BG_ALPHA } from '../../common/StyleSpec';

const BTN_GAP: number = 8; // 按钮间距，紧凑不超出

@Component
export struct ReaderControls {
  @Prop showControls: boolean;
  @Prop content: string;
  @Prop loading: boolean;
  @Prop isListening: boolean;
  @Prop isToggling: boolean;
  @Prop speedLabel: string;
  @Prop sleepMinutes: number;
  @Prop sleepRemaining: number;
  onCycleSpeed: () => void = () => {};
  onTogglePlay: () => void = () => {};
  onToggleSleepTimer: () => void = () => {};

  build() {
    if (this.showControls && this.content && !this.loading) {
      // 半透明悬浮胶囊：和顶部栏风格完全一致
      Row() {
        if (this.isListening) {
          // 语速按钮 — layoutWeight等分，间距8
          Button(this.speedLabel, { type: ButtonType.Normal })
            .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
            .backgroundColor(Color.Transparent).fontColor(TEXT_ON_BUTTON)
            .borderRadius(BTN_UNIFORM_RADIUS).fontSize(SPEED_LABEL_FONT_SIZE)
            .onClick(() => { this.onCycleSpeed(); })
          // 暂停按钮 — layoutWeight撑开
          Button('暂停', { type: ButtonType.Normal })
            .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
            .margin({ left: BTN_GAP, right: BTN_GAP })
            .backgroundColor(Color.Transparent).fontColor(TEXT_ON_BUTTON)
            .borderRadius(BTN_UNIFORM_RADIUS).fontSize(PLAY_BUTTON_FONT_SIZE)
            .enabled(!this.isToggling).onClick(() => { this.onTogglePlay(); })
          // 定时按钮 — layoutWeight等分
          if (this.sleepMinutes > 0) {
            Button(`${this.sleepRemaining}min`, { type: ButtonType.Normal })
              .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
              .backgroundColor(Color.Transparent).fontColor($r('app.color.accent_blue'))
              .borderRadius(BTN_UNIFORM_RADIUS).fontSize(TIMER_FONT_SIZE)
              .onClick(() => { this.onToggleSleepTimer(); })
          } else if (this.sleepMinutes === -1) {
            Button('本节后', { type: ButtonType.Normal })
              .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
              .backgroundColor(Color.Transparent).fontColor($r('app.color.accent_blue'))
              .borderRadius(BTN_UNIFORM_RADIUS).fontSize(TIMER_FONT_SIZE)
              .onClick(() => { this.onToggleSleepTimer(); })
          } else {
            Button('定时', { type: ButtonType.Normal })
              .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
              .backgroundColor(Color.Transparent).fontColor(TEXT_ON_BUTTON)
              .borderRadius(BTN_UNIFORM_RADIUS)
              .onClick(() => { this.onToggleSleepTimer(); })
          }
        } else {
          Button('听书', { type: ButtonType.Normal })
            .width('100%').height(BTN_UNIFORM_HEIGHT)
            .backgroundColor($r('app.color.accent_blue')).fontColor(TEXT_ON_BUTTON)
            .borderRadius(BTN_UNIFORM_RADIUS).fontSize(PLAY_BUTTON_FONT_SIZE)
            .enabled(!this.isToggling).onClick(() => { this.onTogglePlay(); })
        }
      }.width('100%')
      .padding({ top: 12, bottom: 36, left: PAGE_PADDING, right: PAGE_PADDING })
      .backgroundColor($r('app.color.bg_button')).opacity(FLOAT_MENU_BG_ALPHA)
      .borderRadius({ bottomLeft: BTN_UNIFORM_RADIUS, bottomRight: BTN_UNIFORM_RADIUS })
      .position({ x: 0, y: '100%' }).markAnchor({ x: 0, y: '100%' })
    }
  }
}
