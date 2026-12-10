import { BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS, SPEED_LABEL_FONT_SIZE, PLAY_BUTTON_FONT_SIZE, TIMER_FONT_SIZE, PAGE_PADDING, FLOAT_MENU_BG_ALPHA, BUTTON_DISABLED_OPACITY, READER_FONT_MIN, READER_FONT_MAX, READER_FONT_STEP } from '../../common/ui/StyleSpec';
import { stepFontSize } from '@audiobook/reader-core';
import { SPEED_MIN, SPEED_MAX, SPEED_STEP, SLEEP_AFTER_SECTION, SLEEP_MAX_MINUTES, SLEEP_STEP_MINUTES,
  speedText, stepSpeed, stepSleepMinutes } from '@audiobook/playback-core';
import { ThemeColors } from '@audiobook/shared-infra';

const BTN_GAP: number = 8; // 按钮间距，紧凑不超出
const FONT_BTN_WIDTH: number = 56; // A−/A+ 步进按钮宽（简报19 A.4）
const STEP_BTN_WIDTH: number = 44; // 语速/定时行 −/+ 宽（比字号行窄，给滑杆和数值让位）
const ROW_LABEL_WIDTH: number = 26; // 「语速」「定时」行首小标题宽
const ROW_VALUE_WIDTH: number = 52; // 行尾数值宽（容纳 1.0x / 120min / 本节后）

@Component
export struct ReaderControls {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @Prop showControls: boolean;
  @Prop content: string;
  @Prop loading: boolean;
  @Prop isListening: boolean;
  @Prop isToggling: boolean;
  @Prop speed: number;
  @Prop sleepMinutes: number;
  @Prop sleepRemaining: number;
  @Prop fontSize: number;
  /** 在线语音是否在用：是则显示「在线语音」摘要行（参数面板入口），系统引擎则显示语速行 */
  @Prop onlineActive: boolean;
  @Prop onlineSummary: string;
  // commit=false 是拖动中的轻量预览，true 才是松手/点击后的落值（与字号行同一套提交门）
  onSpeedChange: (v: number, commit: boolean) => void = () => {};
  onSleepChange: (v: number, commit: boolean) => void = () => {};
  onTogglePlay: () => void = () => {};
  onFontSizeChange: (v: number) => void = () => {};
  onOpenOnline: () => void = () => {};

  /** 行首小标题（资源化，arkui-audit A5 不许中文直写） */
  @Builder RowLabel(text: ResourceStr) {
    Text(text).width(ROW_LABEL_WIDTH).maxLines(1)
      .fontSize(TIMER_FONT_SIZE).fontColor(this.themeColors.textHint)
  }

  /** 加减按钮：语速/定时共用，到达两端时置灰（同 A−/A+ 的禁用口径） */
  @Builder StepButton(label: string, enabled: boolean, onTap: () => void) {
    Button(label, { type: ButtonType.Normal })
      .width(STEP_BTN_WIDTH).height(BTN_UNIFORM_HEIGHT)
      .backgroundColor(Color.Transparent).fontColor(this.themeColors.onButton)
      .border({ width: 1, color: this.themeColors.borderSoft })
      .borderRadius(BTN_UNIFORM_RADIUS).fontSize(PLAY_BUTTON_FONT_SIZE)
      .enabled(enabled).opacity(enabled ? 1 : BUTTON_DISABLED_OPACITY)
      .onClick(onTap)
  }

  /** 定时行尾显示：本节后 / 关 / 剩余分钟（倒计时走动时只变这里，滑杆停在设定值） */
  private timerText(): ResourceStr {
    if (this.sleepMinutes === SLEEP_AFTER_SECTION) { return $r('app.string.reader_timer_after_section'); }
    if (this.sleepMinutes <= 0) { return $r('app.string.reader_timer_off'); }
    return `${this.sleepRemaining}min`;
  }

  build() {
    if (this.showControls && this.content && !this.loading) {
      // 半透明悬浮胶囊：和顶部栏风格完全一致
      Column({ space: 8 }) {
        // 第一行：字号行（常驻，两状态一致）— A− | 滑杆 | A+（简报19：无弹窗两段式）
        Row() {
          Button('A−', { type: ButtonType.Normal })
            .width(FONT_BTN_WIDTH).height(BTN_UNIFORM_HEIGHT)
            .backgroundColor(Color.Transparent).fontColor(this.themeColors.onButton)
            .border({ width: 1, color: this.themeColors.borderSoft })
            .borderRadius(BTN_UNIFORM_RADIUS).fontSize(PLAY_BUTTON_FONT_SIZE)
            .enabled(this.fontSize > READER_FONT_MIN)
            .opacity(this.fontSize > READER_FONT_MIN ? 1 : BUTTON_DISABLED_OPACITY)
            .onClick(() => { this.onFontSizeChange(stepFontSize(this.fontSize, -READER_FONT_STEP)); })
          // 拖动条：Moving 实时预览，松手由页面防抖落盘（简报19 B4）
          Slider({ value: this.fontSize, min: READER_FONT_MIN, max: READER_FONT_MAX, step: READER_FONT_STEP })
            .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
            .margin({ left: BTN_GAP, right: BTN_GAP })
            .trackColor(this.themeColors.borderSoft).selectedColor(this.themeColors.accent)
            .blockColor(this.themeColors.onButton)
            .onChange((value: number) => { this.onFontSizeChange(value); })
          Button('A+', { type: ButtonType.Normal })
            .width(FONT_BTN_WIDTH).height(BTN_UNIFORM_HEIGHT)
            .backgroundColor(Color.Transparent).fontColor(this.themeColors.onButton)
            .border({ width: 1, color: this.themeColors.borderSoft })
            .borderRadius(BTN_UNIFORM_RADIUS).fontSize(PLAY_BUTTON_FONT_SIZE)
            .enabled(this.fontSize < READER_FONT_MAX)
            .opacity(this.fontSize < READER_FONT_MAX ? 1 : BUTTON_DISABLED_OPACITY)
            .onClick(() => { this.onFontSizeChange(stepFontSize(this.fontSize, READER_FONT_STEP)); })
        }.width('100%')
        // 中排：在线语音 / 语速 / 定时（仅听书中显示，未听书这几行不渲染）
        if (this.isListening) {
          if (this.onlineActive) {
            // 在线语音行：一行摘要，点开面板改音色/风格/语速/音调/音量/预取。
            // 面板保存后当前段不打断，紧跟其后的几段用新参数重新预取（下一段起生效）。
            Row() {
              Text($r('app.string.online_tts_page_title')).maxLines(1)
                .fontSize(TIMER_FONT_SIZE).fontColor(this.themeColors.textHint)
              Text(this.onlineSummary).layoutWeight(1).maxLines(1).textAlign(TextAlign.End)
                .margin({ left: BTN_GAP, right: BTN_GAP })
                .fontSize(SPEED_LABEL_FONT_SIZE).fontColor(this.themeColors.accent)
              Text($r('app.string.online_tts_tune')).maxLines(1)
                .fontSize(TIMER_FONT_SIZE).fontColor(this.themeColors.onButton)
            }
            .width('100%').height(BTN_UNIFORM_HEIGHT)
            .padding({ left: 12, right: 12 })
            .border({ width: 1, color: this.themeColors.borderSoft }).borderRadius(BTN_UNIFORM_RADIUS)
            .onClick(() => { this.onOpenOnline(); })
          } else {
            // 语速行：− | 滑杆 | + | 1.0x —— 拖动只预览标签，松手才真正改速（改速会重读当前段）。
            // 在线模式下没有这一行：语速在「在线语音」面板里，保存后连同音色一起生效。
            Row() {
              this.RowLabel($r('app.string.reader_speed_label'))
              this.StepButton('−', this.speed > SPEED_MIN, () => {
                this.onSpeedChange(stepSpeed(this.speed, -1), true);
              })
              Slider({ value: this.speed, min: SPEED_MIN, max: SPEED_MAX, step: SPEED_STEP })
                .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
                .margin({ left: BTN_GAP, right: BTN_GAP })
                .trackColor(this.themeColors.borderSoft).selectedColor(this.themeColors.accent)
                .blockColor(this.themeColors.onButton)
                .onChange((value: number, mode: SliderChangeMode) => {
                  const commit: boolean = mode === SliderChangeMode.End || mode === SliderChangeMode.Click;
                  this.onSpeedChange(value, commit);
                })
              this.StepButton('+', this.speed < SPEED_MAX, () => {
                this.onSpeedChange(stepSpeed(this.speed, 1), true);
              })
              Text(speedText(this.speed)).width(ROW_VALUE_WIDTH).textAlign(TextAlign.Center).maxLines(1)
                .fontSize(SPEED_LABEL_FONT_SIZE).fontColor(this.themeColors.accent)
            }.width('100%')
          }
          // 定时行：− | 滑杆 | + | 剩余 —— 最左是「本节后」，往右 1~120 分钟，0 为关闭
          Row() {
            this.RowLabel($r('app.string.reader_timer_label'))
            this.StepButton('−', this.sleepMinutes > SLEEP_AFTER_SECTION, () => {
              this.onSleepChange(stepSleepMinutes(this.sleepMinutes, -1), true);
            })
            Slider({ value: this.sleepMinutes, min: SLEEP_AFTER_SECTION, max: SLEEP_MAX_MINUTES, step: SLEEP_STEP_MINUTES })
              .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
              .margin({ left: BTN_GAP, right: BTN_GAP })
              .trackColor(this.themeColors.borderSoft).selectedColor(this.themeColors.accent)
              .blockColor(this.themeColors.onButton)
              .onChange((value: number, mode: SliderChangeMode) => {
                const commit: boolean = mode === SliderChangeMode.End || mode === SliderChangeMode.Click;
                this.onSleepChange(value, commit);
              })
            this.StepButton('+', this.sleepMinutes < SLEEP_MAX_MINUTES, () => {
              this.onSleepChange(stepSleepMinutes(this.sleepMinutes, 1), true);
            })
            Text(this.timerText()).width(ROW_VALUE_WIDTH).textAlign(TextAlign.Center).maxLines(1)
              .fontSize(TIMER_FONT_SIZE)
              .fontColor(this.sleepMinutes === 0 ? this.themeColors.onButton : this.themeColors.accent)
          }.width('100%')
        }
        // 底行：主操作（听书/暂停）— 沉底整行，accent 蓝
        Button(this.isListening ? '暂停' : '听书', { type: ButtonType.Normal })
          .width('100%').height(BTN_UNIFORM_HEIGHT)
          .backgroundColor(this.themeColors.accent).fontColor(this.themeColors.onButton)
          .borderRadius(BTN_UNIFORM_RADIUS).fontSize(PLAY_BUTTON_FONT_SIZE)
          .enabled(!this.isToggling).onClick(() => { this.onTogglePlay(); })
      }.width('100%')
      .padding({ top: 12, bottom: 36, left: PAGE_PADDING, right: PAGE_PADDING })
      .backgroundColor(this.themeColors.bgButton).opacity(FLOAT_MENU_BG_ALPHA)
      .borderRadius({ bottomLeft: BTN_UNIFORM_RADIUS, bottomRight: BTN_UNIFORM_RADIUS })
      .position({ x: 0, y: '100%' }).markAnchor({ x: 0, y: '100%' })
    }
  }
}
