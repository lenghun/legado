/**
 * OnlineTtsSettingPage.ets — 在线语音设置（tts.example.com）
 *
 * 一段一次 `POST /v1/audio/speech`，服务端返回整段 mp3；段间衔接靠预取，
 * 所以这里的「预取段数」直接决定段间有没有静默间隔。
 */
import { router } from '@kit.ArkUI';
import { common, Want } from '@kit.AbilityKit';
import { TTSManager } from '@audiobook/playback-adapter';
import {
  OnlineTtsConfig, DEFAULT_ONLINE_TTS_CONFIG, ONLINE_VOICES, ONLINE_STYLES,
  normalizeOnlineConfig, validateOnlineConfig, voiceLabel, styleLabel,
  ENDPOINT_FAILOVER_THRESHOLD, onlineRequestTrace,
  ONLINE_TIMEOUT_MIN_SEC, ONLINE_TIMEOUT_MAX_SEC,
} from '@audiobook/playback-core';
import { showAlert } from '../common/ui/AlertDialogHelper';
import { SliderStepRow } from './components/SliderStepRow';
import { PAGE_PADDING, BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS, SETTING_SECTION_FONT_SIZE, SETTING_TITLE_FONT_SIZE, SETTING_SUBTITLE_FONT_SIZE, TITLE_LARGE } from '../common/ui/StyleSpec';
import { ThemeColors } from '@audiobook/shared-infra';

const FIELD_HEIGHT: number = 40;
const PREVIEW_TEXT: string = '这是在线语音的试听，语速、音调与音色已经按当前设置生效。';
const SERVICE_GUIDE_URL: string = 'https://github.com/wangwangit/tts';

@Entry
@Component
struct OnlineTtsSettingPage {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @State useOnline: boolean = false;
  @State baseUrl: string = '';
  @State backupUrl: string = '';
  /** 主地址密码：服务端设了 ACCESS_PASSWORD 才需要，空 = 不校验（旧部署行为不变） */
  @State password: string = '';
  /** 备用地址密码：主备可能各设各的；空 = 备用不校验 */
  @State backupPassword: string = '';
  @State voice: string = '';
  @State speed: number = 1.0;
  @State pitch: number = 0;
  @State style: string = 'general';
  @State volume: number = 0;
  @State prefetch: number = 2;
  @State timeoutSec: number = 10;
  @State statusBarInset: number = 36;
  @State saving: boolean = false;
  /** 接口请求记录（最近 N 次，最新在前，换行拼好一次渲染）+ 一句话成功率概览 */
  @State requestText: string = '';
  @State requestSummary: string = '还没有请求';

  private mgr: TTSManager = TTSManager.getInstance();

  aboutToAppear(): void {
    const c: OnlineTtsConfig = this.mgr.getOnlineConfig();
    this.useOnline = c.enabled;
    this.baseUrl = c.baseUrl;
    this.backupUrl = c.backupUrl;
    this.password = c.password;
    this.backupPassword = c.backupPassword;
    this.voice = c.voice;
    this.speed = c.speed;
    this.pitch = c.pitch;
    this.style = c.style;
    this.volume = c.volume;
    this.prefetch = c.prefetch;
    this.timeoutSec = c.timeoutSec;
    this.refreshTrace();
  }

  /** 请求记录是诊断数据：进页面/点刷新时取一次，不做定时轮询（省电也省重绘） */
  private refreshTrace(): void {
    // 一次拼成多行文本：最多 12 行，用 ForEach 反而要多维护一份数组状态
    this.requestText = onlineRequestTrace.lines(12).join('\n');
    this.requestSummary = onlineRequestTrace.summary();
  }

  private buildConfig(): OnlineTtsConfig {
    const raw: OnlineTtsConfig = {
      enabled: this.useOnline,
      baseUrl: this.baseUrl,
      backupUrl: this.backupUrl,
      password: this.password,
      backupPassword: this.backupPassword,
      voice: this.voice,
      speed: this.speed,
      pitch: this.pitch,
      style: this.style,
      volume: this.volume,
      prefetch: this.prefetch,
      timeoutSec: this.timeoutSec,
    };
    return normalizeOnlineConfig(raw);
  }

  private voiceOptions(): SelectOption[] {
    const out: SelectOption[] = [];
    for (const v of ONLINE_VOICES) {
      out.push({ value: v.label });
    }
    return out;
  }

  private styleOptions(): SelectOption[] {
    const out: SelectOption[] = [];
    for (const s of ONLINE_STYLES) {
      out.push({ value: s.label });
    }
    return out;
  }

  private voiceIndex(): number {
    for (let i = 0; i < ONLINE_VOICES.length; i++) {
      if (ONLINE_VOICES[i].id === this.voice) return i;
    }
    return 0;
  }

  private styleIndex(): number {
    for (let i = 0; i < ONLINE_STYLES.length; i++) {
      if (ONLINE_STYLES[i].id === this.style) return i;
    }
    return 0;
  }

  private openServiceGuide(): void {
    try {
      const want: Want = { action: 'ohos.want.action.viewData', uri: SERVICE_GUIDE_URL };
      const ctx = getContext(this) as common.UIAbilityContext;
      ctx.startAbility(want);
    } catch (e) {
      showAlert('获取服务地址', `无法打开浏览器，请手动访问：${SERVICE_GUIDE_URL}`, '知道了', () => {});
    }
  }

  private async save(preview: boolean): Promise<void> {
    if (this.saving) return;
    const cfg: OnlineTtsConfig = this.buildConfig();
    const check = validateOnlineConfig(cfg);
    if (cfg.enabled && !check.valid) {
      showAlert('配置不完整', check.reason, '知道了', () => {});
      return;
    }
    this.saving = true;
    try {
      await this.mgr.applyOnlineConfig(cfg);
    } catch (e) {
      this.saving = false;
      showAlert('应用失败', `切换引擎时出错：${String(e)}`, '知道了', () => {});
      return;
    }
    this.saving = false;
    this.baseUrl = cfg.baseUrl;
    this.backupUrl = cfg.backupUrl;
    this.password = cfg.password;
    this.backupPassword = cfg.backupPassword;
    this.timeoutSec = cfg.timeoutSec;
    if (cfg.enabled && preview) {
      this.mgr.speak(PREVIEW_TEXT, 0);
      return;
    }
    showAlert('已保存', cfg.enabled ? '在线语音已启用，回阅读页即可用。' : '已切回系统 TTS 引擎。', '知道了', () => {});
  }

  @Builder
  FieldLabel(text: string) {
    Text(text)
      .fontSize(SETTING_SECTION_FONT_SIZE).fontColor(this.themeColors.textSecondary)
      .margin({ bottom: 4 })
  }

  @Builder
  Hint(text: string) {
    Text(text)
      .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint)
      .width('100%').margin({ top: 4 })
  }

  @Builder
  SwitchRow() {
    Row() {
      Column() {
        Text($r('app.string.online_tts_switch_title')).fontSize(SETTING_TITLE_FONT_SIZE).fontColor(this.themeColors.textPrimary)
        Text(this.useOnline ? '在线 TTS（预取 + 整段 mp3，需填服务地址）' : '当前用系统 TTS 引擎')
          .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint).margin({ top: 3 })
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.useOnline })
        .selectedColor(this.themeColors.accent)
        .onChange((on: boolean) => { this.useOnline = on; })
    }
    .width('100%').height(BTN_UNIFORM_HEIGHT)
    .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
  }

  build() {
    Column() {
      Row() {
        Text($r('app.string.online_tts_page_title')).fontSize(TITLE_LARGE).fontColor(this.themeColors.textPrimary)
        Blank()
        Text($r('app.string.action_back')).fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.accent)
          .onClick(() => { router.back(); })
      }.width('100%').padding({ top: this.statusBarInset, left: PAGE_PADDING, right: PAGE_PADDING, bottom: 12 })

      Scroll() {
        Column() {
          this.SwitchRow()
          Divider().color(this.themeColors.divider).strokeWidth(1)

          Column() {
            Row() {
              Text($r('app.string.online_tts_voice')).fontSize(SETTING_SECTION_FONT_SIZE).fontColor(this.themeColors.textSecondary)
              Blank()
              Select(this.voiceOptions())
                .selected(this.voiceIndex())
                .value(voiceLabel(this.voice))
                .font({ size: SETTING_SUBTITLE_FONT_SIZE })
                .fontColor(this.themeColors.textPrimary)
                .backgroundColor(this.themeColors.bgButton)
                .onSelect((index: number) => { this.voice = ONLINE_VOICES[index].id; })
            }.width('100%').margin({ bottom: 12 })

            Row() {
              Text($r('app.string.online_tts_style')).fontSize(SETTING_SECTION_FONT_SIZE).fontColor(this.themeColors.textSecondary)
              Blank()
              Select(this.styleOptions())
                .selected(this.styleIndex())
                .value(styleLabel(this.style))
                .font({ size: SETTING_SUBTITLE_FONT_SIZE })
                .fontColor(this.themeColors.textPrimary)
                .backgroundColor(this.themeColors.bgButton)
                .onSelect((index: number) => { this.style = ONLINE_STYLES[index].id; })
            }.width('100%').margin({ bottom: 12 })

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
              onValueChange: (v: number): void => { this.prefetch = v === 1 ? 2 : v; },
            })
            this.Hint('预取 = 当前段还在播时，提前把后面几段请求下来（含下一页首段）；建议 3 段，1 段实测追不上合成耗时会自动按 2 段处理；0 = 关闭预取。')
            SliderStepRow({
              labelText: '请求超时', valueText: `${this.timeoutSec} 秒`,
              cur: this.timeoutSec, minValue: ONLINE_TIMEOUT_MIN_SEC, maxValue: ONLINE_TIMEOUT_MAX_SEC, stepValue: 1,
              onValueChange: (v: number): void => { this.timeoutSec = v; },
            })
            this.Hint('连接和读取共用：超过这个秒数就算本次请求超时，按网络问题等恢复并重发同一段，不会跳段。默认 10 秒，合成慢的服务可调大。')
          }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 12, bottom: 12 })

          Divider().color(this.themeColors.divider).strokeWidth(1)

          Column() {
            this.FieldLabel('服务地址')
            TextInput({ placeholder: 'https://tts.example.com', text: this.baseUrl })
              .height(FIELD_HEIGHT).fontSize(SETTING_TITLE_FONT_SIZE)
              .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textPrimary)
              .borderRadius(BTN_UNIFORM_RADIUS)
              .onChange((v: string) => { this.baseUrl = v; })
            this.Hint('只填域名即可，会自动补 https:// 与 /v1/audio/speech。公网地址必须用 https。')
            this.FieldLabel('备用地址（可选）')
            TextInput({ placeholder: 'https://tts2.example.com', text: this.backupUrl })
              .height(FIELD_HEIGHT).fontSize(SETTING_TITLE_FONT_SIZE)
              .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textPrimary)
              .borderRadius(BTN_UNIFORM_RADIUS)
              .onChange((v: string) => { this.backupUrl = v; })
            this.Hint(`主地址连续失败 ${ENDPOINT_FAILOVER_THRESHOLD} 次自动切到备用；备用也连续失败 ${ENDPOINT_FAILOVER_THRESHOLD} 次会回头再试主地址。留空则一直用主地址。`)
            this.FieldLabel('主地址访问密码（可选）')
            TextInput({ placeholder: '服务端没设密码就留空', text: this.password })
              .type(InputType.Password)
              .height(FIELD_HEIGHT).fontSize(SETTING_TITLE_FONT_SIZE)
              .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textPrimary)
              .borderRadius(BTN_UNIFORM_RADIUS)
              .onChange((v: string) => { this.password = v; })
            this.FieldLabel('备用地址访问密码（可选）')
            TextInput({ placeholder: '留空 = 备用服务不校验', text: this.backupPassword })
              .type(InputType.Password)
              .height(FIELD_HEIGHT).fontSize(SETTING_TITLE_FONT_SIZE)
              .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textPrimary)
              .borderRadius(BTN_UNIFORM_RADIUS)
              .onChange((v: string) => { this.backupPassword = v; })
            this.Hint('主备若由不同服务部署，密码各填各的。按 OpenAI 兼容方式放在请求头 Authorization: Bearer 里，不进地址也不进日志；密码只存在本机偏好，随备份一起导出。旧配置没填备用密码时会沿用主地址密码。')
            Row() {
              Text($r('app.string.online_service_guide'))
                .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.accent)
            }.width('100%').margin({ top: 10 })
            .onClick(() => { this.openServiceGuide(); })
            this.Hint('教程来自开源项目 wangwangit/tts，按说明自行部署后把地址填到上面。')
          }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 12, bottom: 12 })

          Divider().color(this.themeColors.divider).strokeWidth(1)

          Column() {
            Row() {
              Text($r('app.string.online_request_log_title')).fontSize(SETTING_SECTION_FONT_SIZE)
                .fontColor(this.themeColors.textSecondary)
              Blank()
              Text($r('app.string.online_request_log_refresh')).fontSize(SETTING_SUBTITLE_FONT_SIZE)
                .fontColor(this.themeColors.accent).padding({ left: 12, top: 4, bottom: 4 })
                .onClick(() => { this.refreshTrace(); })
            }.width('100%')
            Text(this.requestSummary).fontSize(SETTING_SUBTITLE_FONT_SIZE)
              .fontColor(this.themeColors.textSecondary).margin({ top: 6 })
            if (this.requestText.length === 0) {
              Text($r('app.string.online_request_log_empty'))
                .fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint).margin({ top: 6 })
            } else {
              Text(this.requestText).fontSize(SETTING_SUBTITLE_FONT_SIZE)
                .fontColor(this.themeColors.textPrimary).fontFamily('monospace')
                .width('100%').margin({ top: 6 })
            }
            this.Hint('主/备切换、超时、服务端回错都记在这里；同一份记录也写进日志（[req#N] start / done）。')
          }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 12, bottom: 12 })

          Column() {
            Button(this.saving ? '应用中…' : '保存并试听', { type: ButtonType.Normal })
              .width('100%').height(BTN_UNIFORM_HEIGHT)
              .fontSize(SETTING_TITLE_FONT_SIZE)
              .backgroundColor(this.themeColors.accent).fontColor(this.themeColors.onButton)
              .borderRadius(BTN_UNIFORM_RADIUS)
              .enabled(!this.saving)
              .onClick(() => { this.save(true); })

            Button('仅保存', { type: ButtonType.Normal })
              .width('100%').height(BTN_UNIFORM_HEIGHT).margin({ top: 8 })
              .fontSize(SETTING_TITLE_FONT_SIZE)
              .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textPrimary)
              .borderRadius(BTN_UNIFORM_RADIUS)
              .enabled(!this.saving)
              .onClick(() => { this.save(false); })
          }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 12, bottom: 40 })
        }
        .width('100%').alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1).width('100%')
      .scrollBar(BarState.Auto)
      .backgroundColor(this.themeColors.bgMain)
    }
    .width('100%').height('100%')
    .backgroundColor(this.themeColors.bgMain)
  }
}
