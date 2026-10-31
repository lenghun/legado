import { BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS,
  TEXT_ON_BUTTON,
  SPEED_LABEL_FONT_SIZE, PLAY_BUTTON_FONT_SIZE, TIMER_FONT_SIZE,
  PAGE_PADDING, FLOAT_MENU_BG_ALPHA,
  BUTTON_DISABLED_OPACITY, READER_FONT_MIN, READER_FONT_MAX, READER_FONT_STEP } from '../../common/StyleSpec';
import { stepFontSize } from '../../common/ReaderPageHelper';

const BTN_GAP: number = 8; // 按钮间距，紧凑不超出
const AA_BORDER_COLOR: string = '#66ffffff'; // TEXT_ON_BUTTON 40% 透明（次级入口描边/滑杆底色）
const FONT_BTN_WIDTH: number = 56; // A−/A+ 步进按钮宽（简报19 A.4）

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
  @Prop fontSize: number;
  onCycleSpeed: () => void = () => {};
  onTogglePlay: () => void = () => {};
  onToggleSleepTimer: () => void = () => {};
  onFontSizeChange: (v: number) => void = () => {};

  build() {
    if (this.showControls && this.content && !this.loading) {
      // 半透明悬浮胶囊：和顶部栏风格完全一致
      Column({ space: 8 }) {
        // 第一行：字号行（常驻，两状态一致）— A− | 滑杆 | A+（简报19：无弹窗两段式）
        Row() {
          Button('A−', { type: ButtonType.Normal })
            .width(FONT_BTN_WIDTH).height(BTN_UNIFORM_HEIGHT)
            .backgroundColor(Color.Transparent).fontColor(TEXT_ON_BUTTON)
            .border({ width: 1, color: AA_BORDER_COLOR })
            .borderRadius(BTN_UNIFORM_RADIUS).fontSize(PLAY_BUTTON_FONT_SIZE)
            .enabled(this.fontSize > READER_FONT_MIN)
            .opacity(this.fontSize > READER_FONT_MIN ? 1 : BUTTON_DISABLED_OPACITY)
            .onClick(() => { this.onFontSizeChange(stepFontSize(this.fontSize, -READER_FONT_STEP)); })
          // 拖动条：Moving 实时预览，松手由页面防抖落盘（简报19 B4）
          Slider({ value: this.fontSize, min: READER_FONT_MIN, max: READER_FONT_MAX, step: READER_FONT_STEP })
            .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
            .margin({ left: BTN_GAP, right: BTN_GAP })
            .trackColor(AA_BORDER_COLOR).selectedColor($r('app.color.accent_blue'))
            .blockColor(TEXT_ON_BUTTON)
            .onChange((value: number) => { this.onFontSizeChange(value); })
          Button('A+', { type: ButtonType.Normal })
            .width(FONT_BTN_WIDTH).height(BTN_UNIFORM_HEIGHT)
            .backgroundColor(Color.Transparent).fontColor(TEXT_ON_BUTTON)
            .border({ width: 1, color: AA_BORDER_COLOR })
            .borderRadius(BTN_UNIFORM_RADIUS).fontSize(PLAY_BUTTON_FONT_SIZE)
            .enabled(this.fontSize < READER_FONT_MAX)
            .opacity(this.fontSize < READER_FONT_MAX ? 1 : BUTTON_DISABLED_OPACITY)
            .onClick(() => { this.onFontSizeChange(stepFontSize(this.fontSize, READER_FONT_STEP)); })
        }.width('100%')
        // 中排：语速 | 定时（仅听书中显示，未听书此行不渲染）
        if (this.isListening) {
          Row() {
            // 语速按钮 — layoutWeight等分
            Button(this.speedLabel, { type: ButtonType.Normal })
              .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
              .backgroundColor(Color.Transparent).fontColor(TEXT_ON_BUTTON)
              .borderRadius(BTN_UNIFORM_RADIUS).fontSize(SPEED_LABEL_FONT_SIZE)
              .onClick(() => { this.onCycleSpeed(); })
            // 定时按钮 — layoutWeight等分
            if (this.sleepMinutes > 0) {
              Button(`${this.sleepRemaining}min`, { type: ButtonType.Normal })
                .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
                .margin({ left: BTN_GAP })
                .backgroundColor(Color.Transparent).fontColor($r('app.color.accent_blue'))
                .borderRadius(BTN_UNIFORM_RADIUS).fontSize(TIMER_FONT_SIZE)
                .onClick(() => { this.onToggleSleepTimer(); })
            } else if (this.sleepMinutes === -1) {
              Button('本节后', { type: ButtonType.Normal })
                .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
                .margin({ left: BTN_GAP })
                .backgroundColor(Color.Transparent).fontColor($r('app.color.accent_blue'))
                .borderRadius(BTN_UNIFORM_RADIUS).fontSize(TIMER_FONT_SIZE)
                .onClick(() => { this.onToggleSleepTimer(); })
            } else {
              Button('定时', { type: ButtonType.Normal })
                .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
                .margin({ left: BTN_GAP })
                .backgroundColor(Color.Transparent).fontColor(TEXT_ON_BUTTON)
                .borderRadius(BTN_UNIFORM_RADIUS)
                .onClick(() => { this.onToggleSleepTimer(); })
            }
          }.width('100%')
        }
        // 底行：主操作（听书/暂停）— 沉底整行，accent 蓝
        Button(this.isListening ? '暂停' : '听书', { type: ButtonType.Normal })
          .width('100%').height(BTN_UNIFORM_HEIGHT)
          .backgroundColor($r('app.color.accent_blue')).fontColor(TEXT_ON_BUTTON)
          .borderRadius(BTN_UNIFORM_RADIUS).fontSize(PLAY_BUTTON_FONT_SIZE)
          .enabled(!this.isToggling).onClick(() => { this.onTogglePlay(); })
      }.width('100%')
      .padding({ top: 12, bottom: 36, left: PAGE_PADDING, right: PAGE_PADDING })
      .backgroundColor($r('app.color.bg_button')).opacity(FLOAT_MENU_BG_ALPHA)
      .borderRadius({ bottomLeft: BTN_UNIFORM_RADIUS, bottomRight: BTN_UNIFORM_RADIUS })
      .position({ x: 0, y: '100%' }).markAnchor({ x: 0, y: '100%' })
    }
  }
}
