/**
 * SliderStepRow.ets — 设置页的「标题 | − | 滑杆 | + | 数值」调节行
 *
 * 和阅读页控制栏的语速/定时行同一套交互：滑杆可拖，两端按钮按 step 加减，行尾实时显示当前值。
 *
 * 为什么是 @Component 而不是页面里的 @Builder：@Builder 的参数是值传递，
 * 参数里的状态变量变化不会刷新 Builder 内部的 UI —— 表现为「拖动滑杆时行尾数值不动，
 * 保存重新进页面才看到新值」。改成子组件 + @Prop 才有单向下行的响应式更新。
 */
import { BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS, BUTTON_DISABLED_OPACITY, SETTING_SECTION_FONT_SIZE, SETTING_TITLE_FONT_SIZE } from '../../common/ui/StyleSpec';
import { stepNumber } from '@audiobook/playback-core';
import { ThemeColors } from '@audiobook/shared-infra';

const STEP_BTN_WIDTH: number = 36; // −/+ 按钮宽，给滑杆留足行程
const LABEL_WIDTH: number = 68; // 行首标题宽（容纳「预取段数」四个字）
const VALUE_WIDTH: number = 66; // 行尾数值宽（容纳 1.05x / −50 Hz / 100% / 3 段）
const ROW_GAP: number = 8;

@Component
export struct SliderStepRow {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @Prop labelText: string = '';
  @Prop valueText: string = '';
  @Prop cur: number = 0;
  @Prop minValue: number = 0;
  @Prop maxValue: number = 1;
  @Prop stepValue: number = 0.1;
  // 拖动中与松手/点击都会回调；本页只在保存时落盘，所以不区分 commit
  onValueChange: (v: number) => void = () => {};

  @Builder
  StepButton(label: string, enabled: boolean, onTap: () => void) {
    Button(label, { type: ButtonType.Normal })
      .width(STEP_BTN_WIDTH).height(BTN_UNIFORM_HEIGHT)
      .backgroundColor(Color.Transparent).fontColor(this.themeColors.onButton)
      .border({ width: 1, color: this.themeColors.borderSoft })
      .borderRadius(BTN_UNIFORM_RADIUS).fontSize(SETTING_TITLE_FONT_SIZE)
      .enabled(enabled).opacity(enabled ? 1 : BUTTON_DISABLED_OPACITY)
      .onClick(onTap)
  }

  build() {
    Row() {
      Text(this.labelText).width(LABEL_WIDTH).maxLines(1)
        .fontSize(SETTING_SECTION_FONT_SIZE).fontColor(this.themeColors.textSecondary)

      this.StepButton('−', this.cur > this.minValue, () => {
        this.onValueChange(stepNumber(this.cur, -1, this.stepValue, this.minValue, this.maxValue));
      })

      Slider({ value: this.cur, min: this.minValue, max: this.maxValue, step: this.stepValue })
        .layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
        .margin({ left: ROW_GAP, right: ROW_GAP })
        .trackColor(this.themeColors.borderSoft).selectedColor(this.themeColors.accent)
        .blockColor(this.themeColors.onButton)
        .onChange((value: number) => {
          // delta=0：只把滑杆给的浮点值归到 step 格点并夹取，不改值
          this.onValueChange(stepNumber(value, 0, this.stepValue, this.minValue, this.maxValue));
        })

      this.StepButton('+', this.cur < this.maxValue, () => {
        this.onValueChange(stepNumber(this.cur, 1, this.stepValue, this.minValue, this.maxValue));
      })

      Text(this.valueText).width(VALUE_WIDTH).textAlign(TextAlign.Center).maxLines(1)
        .fontSize(SETTING_SECTION_FONT_SIZE).fontColor(this.themeColors.accent)
    }.width('100%').margin({ bottom: 12 })
  }
}
