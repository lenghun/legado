/**
 * OnlineVoicePanel.ets — 阅读页的在线语音参数面板（底部弹层）
 *
 * 只改「听感」相关的参数（音色/风格/语速/音调/音量/预取），开关与服务地址仍在设置页。
 * 面板内是**草稿**：不点保存怎么拖都不影响正在播的音频；保存后由页面调
 * `TTSManager.applyOnlineConfigLive` —— 当前段不打断，紧跟其后的几段立刻用新参数重新预取，
 * 于是下一段起就是新声音。
 *
 * 为什么参数要用 @Prop + @State 两套：@Prop 是父给的一次性快照（引擎当前配置），
 * @State 才是本面板可编辑的草稿。直接在 @Prop 上改动是单向数据流的反模式（arkui-audit A6）。
 */
import {
  OnlineTtsConfig, DEFAULT_ONLINE_TTS_CONFIG, ONLINE_VOICES, ONLINE_STYLES,
  voiceLabel, styleLabel, normalizeOnlineConfig,
} from '@audiobook/playback-core';
import { SliderStepRow } from './SliderStepRow';
import { PAGE_PADDING, BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS, SETTING_SECTION_FONT_SIZE, SETTING_TITLE_FONT_SIZE, SETTING_SUBTITLE_FONT_SIZE, TITLE_LARGE } from '../../common/ui/StyleSpec';
import { ThemeColors } from '@audiobook/shared-infra';

const SHEET_HEIGHT: string = '72%';
const SHEET_RADIUS: number = 20;
const ROW_MARGIN_BOTTOM: number = 12;

@Component
export struct OnlineVoicePanel {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  /** 打开面板那一瞬的引擎配置：只当草稿起点（父之后再变也不覆盖正在编辑的值） */
  @Prop cfg: OnlineTtsConfig = DEFAULT_ONLINE_TTS_CONFIG;
  onClose: () => void = () => {};
  onSave: (cfg: OnlineTtsConfig) => void = () => {};

  @State voice: string = DEFAULT_ONLINE_TTS_CONFIG.voice;
  @State style: string = DEFAULT_ONLINE_TTS_CONFIG.style;
  @State speed: number = DEFAULT_ONLINE_TTS_CONFIG.speed;
  @State pitch: number = 0;
  @State volume: number = 0;
  @State prefetch: number = 2;

  aboutToAppear(): void {
    this.voice = this.cfg.voice;
    this.style = this.cfg.style;
    this.speed = this.cfg.speed;
    this.pitch = this.cfg.pitch;
    this.volume = this.cfg.volume;
    this.prefetch = this.cfg.prefetch;
  }

  private voiceOptions(): SelectOption[] {
    const out: SelectOption[] = [];
    for (const v of ONLINE_VOICES) { out.push({ value: v.label }); }
    return out;
  }

  private styleOptions(): SelectOption[] {
    const out: SelectOption[] = [];
    for (const s of ONLINE_STYLES) { out.push({ value: s.label }); }
    return out;
  }

  private voiceIndex(): number {
    for (let i = 0; i < ONLINE_VOICES.length; i++) {
      if (ONLINE_VOICES[i].id === this.voice) { return i; }
    }
    return 0;
  }

  private styleIndex(): number {
    for (let i = 0; i < ONLINE_STYLES.length; i++) {
      if (ONLINE_STYLES[i].id === this.style) { return i; }
    }
    return 0;
  }

  /** 只交参数：enabled / baseUrl 原样带回，面板不负责切模式与换地址 */
  private submit(): void {
    this.onSave(normalizeOnlineConfig({
      enabled: this.cfg.enabled, baseUrl: this.cfg.baseUrl, backupUrl: this.cfg.backupUrl,
      password: this.cfg.password, backupPassword: this.cfg.backupPassword,
      voice: this.voice,
      speed: this.speed, pitch: this.pitch, style: this.style, volume: this.volume,
      prefetch: this.prefetch,
      timeoutSec: this.cfg.timeoutSec,
    }));
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 遮罩：点空白处关闭（不落值，草稿丢弃）
      Column().width('100%').height('100%').backgroundColor(this.themeColors.scrim)
        .onClick(() => { this.onClose(); })

      Column() {
        Row() {
          Text($r('app.string.online_tts_page_title')).fontSize(TITLE_LARGE).fontColor(this.themeColors.textPrimary)
          Blank()
          Text($r('app.string.online_tts_cancel')).fontSize(SETTING_TITLE_FONT_SIZE)
            .fontColor(this.themeColors.textSecondary).padding({ left: 12, right: 4 })
            .onClick(() => { this.onClose(); })
        }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 16, bottom: 12 })

        Scroll() {
          Column() {
            // 两个 Select 直接内联：@Builder 的值参数不跟状态刷新，选中项会停在首帧
            Row() {
              Text($r('app.string.online_tts_voice')).fontSize(SETTING_SECTION_FONT_SIZE)
                .fontColor(this.themeColors.textSecondary)
              Blank()
              Select(this.voiceOptions())
                .selected(this.voiceIndex())
                .value(voiceLabel(this.voice))
                .font({ size: SETTING_SUBTITLE_FONT_SIZE })
                .fontColor(this.themeColors.textPrimary)
                .backgroundColor(this.themeColors.bgButton)
                .onSelect((index: number) => { this.voice = ONLINE_VOICES[index].id; })
            }.width('100%').margin({ bottom: ROW_MARGIN_BOTTOM })

            Row() {
              Text($r('app.string.online_tts_style')).fontSize(SETTING_SECTION_FONT_SIZE)
                .fontColor(this.themeColors.textSecondary)
              Blank()
              Select(this.styleOptions())
                .selected(this.styleIndex())
                .value(styleLabel(this.style))
                .font({ size: SETTING_SUBTITLE_FONT_SIZE })
                .fontColor(this.themeColors.textPrimary)
                .backgroundColor(this.themeColors.bgButton)
                .onSelect((index: number) => { this.style = ONLINE_STYLES[index].id; })
            }.width('100%').margin({ bottom: ROW_MARGIN_BOTTOM })

            SliderStepRow({
              labelText: '语速', valueText: `${this.speed.toFixed(2)}x`,
              cur: this.speed, minValue: 0.5, maxValue: 2.0, stepValue: 0.05,
              onValueChange: (v: number): void => { this.speed = v; },
            })
            SliderStepRow({
              labelText: '音调', valueText: `${Math.round(this.pitch)} Hz`,
              cur: this.pitch, minValue: -50, maxValue: 50, stepValue: 1,
              onValueChange: (v: number): void => { this.pitch = v; },
            })
            SliderStepRow({
              labelText: '音量', valueText: `${Math.round(this.volume * 100)}%`,
              cur: this.volume, minValue: -1, maxValue: 1, stepValue: 0.1,
              onValueChange: (v: number): void => { this.volume = v; },
            })
            SliderStepRow({
              labelText: '预取段数', valueText: `${this.prefetch} 段`,
              cur: this.prefetch, minValue: 0, maxValue: 3, stepValue: 1,
              onValueChange: (v: number): void => { this.prefetch = v; },
            })
            Text($r('app.string.online_tts_live_hint'))
              .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint)
              .width('100%').margin({ bottom: 8 })
          }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING })
        }
        .layoutWeight(1).width('100%').scrollBar(BarState.Auto)

        Button($r('app.string.online_tts_save'), { type: ButtonType.Normal })
          .width('100%').height(BTN_UNIFORM_HEIGHT)
          .fontSize(SETTING_TITLE_FONT_SIZE)
          .backgroundColor(this.themeColors.accent).fontColor(this.themeColors.onButton)
          .borderRadius(BTN_UNIFORM_RADIUS)
          .margin({ left: PAGE_PADDING, right: PAGE_PADDING, top: 8, bottom: 30 })
          .onClick(() => { this.submit(); })
      }
      .width('100%').height(SHEET_HEIGHT)
      .backgroundColor(this.themeColors.bgMain)
      .borderRadius({ topLeft: SHEET_RADIUS, topRight: SHEET_RADIUS })
    }
    .width('100%').height('100%')
  }
}
