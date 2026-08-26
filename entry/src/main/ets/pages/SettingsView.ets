import { window } from '@kit.ArkUI';
import { ContentCache } from '../common/ContentCache';
import { showAlert } from '../common/AlertDialogHelper';
import { common, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { LogExporter } from '../common/LogExporter';
import { BUTTON_RADIUS, APP_VERSION, SETTING_SECTION_FONT_SIZE, SETTING_TITLE_FONT_SIZE,
  SETTING_SUBTITLE_FONT_SIZE, SETTING_ARROW_FONT_SIZE, BUTTON_FONT_SIZE,
  CARD_RADIUS_LARGE, CARD_MARGIN_H,
  SECTION_MARGIN_TOP, SECTION_MARGIN_BOTTOM,
  SETTING_ROW_HEIGHT, SETTING_CARD_PAD_H, SETTING_CARD_PAD_V, SETTING_CARD_SPACING,
  SETTING_SCROLL_BOTTOM, SETTING_RADIO_SIZE, SETTING_RADIO_INNER,
  SETTING_BTN_HEIGHT, SETTING_BTN_PAD_H } from '../common/StyleSpec';
import { Storage } from '../common/Storage';
import { TtsEngineType } from '../common/TtsEngineType';
import { TTSManager } from '../common/TTSManager';

const TAG = 'SettingsView';

@Component
export struct SettingsView {
  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @State cacheSize: number = 0;
  @State statusBarInset: number = 36;
  @State ttsEngineType: TtsEngineType = TtsEngineType.SYSTEM;

  onRefresh(): void {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
    this.ttsEngineType = Storage.getInstance().getTtsEngine();
  }

  async aboutToAppear() {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
    this.ttsEngineType = Storage.getInstance().getTtsEngine();
    try {
      const mainWin = await window.getLastWindow(getContext(this));
      const area = mainWin.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.statusBarInset = px2vp(area.topRect.height);
    } catch (e) {
      this.statusBarInset = 36;
    }
  }

  private openIssues(): void {
    try {
      const want: Want = { action: 'ohos.want.action.viewData', uri: 'https://atomgit.com/gcw_9HtxXGlJ/read-listen/issues/create' };
      const ctx = getContext(this) as common.UIAbilityContext;
      ctx.startAbility(want);
    } catch (e) {
      hilog.error(0x9901, TAG, 'openIssues failed: %s', String(e));
      showAlert('问题反馈',
        '• 浏览器打开 Issues 页面\n• 可提交 Bug 或功能建议\n• 如无法跳转请手动访问 atomgit.com',
        '知道了', () => {});
    }
  }

  private async exportLog(): Promise<void> {
    const ctx = getContext(this) as common.UIAbilityContext;
    const result = await LogExporter.exportLog(ctx);
    if (result.success) {
      showAlert('导出成功', result.message, '知道了', () => {});
    } else {
      showAlert('导出失败', result.message, '知道了', () => {});
    }
  }

  private selectTtsEngine(type: TtsEngineType): void {
    if (this.ttsEngineType === type) { return; }
    this.ttsEngineType = type;
    Storage.getInstance().putTtsEngine(type);
    TTSManager.getInstance().setEngineType(type);
    TTSManager.getInstance().recreateEngine();
  }

  @Builder
  SectionHeader(title: string) {
    Text(title)
      .fontSize(SETTING_SECTION_FONT_SIZE).fontColor($r('app.color.text_secondary'))
      .margin({ left: CARD_MARGIN_H + 4, bottom: SECTION_MARGIN_BOTTOM, top: SECTION_MARGIN_TOP })
  }

  @Builder
  SettingRow(title: string, subtitle: string, showArrow: boolean, action: () => void) {
    Row() {
      Column() {
        Text(title).fontSize(SETTING_TITLE_FONT_SIZE).fontColor($r('app.color.text_primary'))
        if (subtitle.length > 0) {
          Text(subtitle).fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor($r('app.color.text_hint')).margin({ top: 3 })
        }
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)

      if (showArrow) {
        Text('›')
          .fontSize(SETTING_ARROW_FONT_SIZE).fontColor($r('app.color.text_hint')).width(20).textAlign(TextAlign.Center)
          .margin({ left: 8 })
      }
    }
    .width('100%').height(SETTING_ROW_HEIGHT)
    .padding({ left: SETTING_CARD_PAD_H, right: SETTING_CARD_PAD_H, top: SETTING_CARD_PAD_V, bottom: SETTING_CARD_PAD_V })
    .onClick(() => action())
  }

  @Builder
  EngineRadioRow(title: string, subtitle: string, selected: boolean, action: () => void) {
    Row() {
      Column() {
        Text(title).fontSize(SETTING_TITLE_FONT_SIZE).fontColor($r('app.color.text_primary'))
        if (subtitle.length > 0) {
          Text(subtitle).fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor($r('app.color.text_hint')).margin({ top: 3 })
        }
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)

      Stack() {
        Circle({ width: SETTING_RADIO_SIZE, height: SETTING_RADIO_SIZE })
          .fill(selected ? $r('app.color.accent_blue') : $r('app.color.bg_button'))
          .stroke(selected ? $r('app.color.accent_blue') : $r('app.color.text_hint'))
          .strokeWidth(2)
        if (selected) {
          Circle({ width: SETTING_RADIO_INNER, height: SETTING_RADIO_INNER })
            .fill($r('app.color.text_primary'))
        }
      }
      .width(SETTING_RADIO_SIZE).height(SETTING_RADIO_SIZE)
      .margin({ left: 8 })
    }
    .width('100%').height(SETTING_ROW_HEIGHT)
    .padding({ left: SETTING_CARD_PAD_H, right: SETTING_CARD_PAD_H, top: SETTING_CARD_PAD_V, bottom: SETTING_CARD_PAD_V })
    .onClick(() => action())
  }

  build() {
    Scroll() {
      Column() {
        this.SectionHeader('朗读设置')
        Column({ space: 2 }) {
          this.EngineRadioRow(
            '系统TTS',
            '默认，离线可用，无需安装额外应用',
            this.ttsEngineType === TtsEngineType.SYSTEM,
            () => { this.selectTtsEngine(TtsEngineType.SYSTEM); },
          )
          this.EngineRadioRow(
            'MultiTTS转发器',
            '需安装MultiTTS应用，音质更好',
            this.ttsEngineType === TtsEngineType.MULTITTS,
            () => { this.selectTtsEngine(TtsEngineType.MULTITTS); },
          )
        }
        .backgroundColor($r('app.color.bg_card'))
        .borderRadius(CARD_RADIUS_LARGE).margin({ left: CARD_MARGIN_H, right: CARD_MARGIN_H })

        this.SectionHeader('数据管理')
        Column({ space: 2 }) {
          this.SettingRow('章节缓存', `${this.cacheSize} 条已缓存`, true, () => {
            showAlert('章节缓存',
              '• 离线时可阅读已缓存章节\n• 最多缓存 10000 章\n• 超限时自动淘汰最旧 50%\n• 清除后需重新联网加载',
              '知道了', () => {});
          })
          Row() {
            Column() {
              Text('清除缓存').fontSize(SETTING_TITLE_FONT_SIZE).fontColor($r('app.color.text_primary'))
              Text('删除所有已缓存的章节内容').fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor($r('app.color.text_hint')).margin({ top: 3 })
            }
            .alignItems(HorizontalAlign.Start).layoutWeight(1)

            Button('清除')
              .height(SETTING_BTN_HEIGHT).fontSize(BUTTON_FONT_SIZE)
              .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue'))
              .borderRadius(BUTTON_RADIUS).padding({ left: SETTING_BTN_PAD_H, right: SETTING_BTN_PAD_H })
              .enabled(this.cacheSize > 0)
              .onClick(() => {
                showAlert('清除缓存',
                  `• 将清除 ${this.cacheSize} 条缓存\n• 离线阅读将不可用\n• 需重新联网加载`,
                  '清除', () => {
                    ContentCache.getInstance().clearAll();
                    this.cacheSize = 0;
                  }, '取消', true);
              })
          }
          .width('100%').height(SETTING_ROW_HEIGHT)
          .padding({ left: SETTING_CARD_PAD_H, right: SETTING_CARD_PAD_H, top: SETTING_CARD_PAD_V, bottom: SETTING_CARD_PAD_V })
        }
        .backgroundColor($r('app.color.bg_card'))
        .borderRadius(CARD_RADIUS_LARGE).margin({ left: CARD_MARGIN_H, right: CARD_MARGIN_H, bottom: SETTING_CARD_SPACING })

        this.SectionHeader('关于')
        Column({ space: 2 }) {
          this.SettingRow('版本', APP_VERSION, false, () => {})
          this.SettingRow('Bundle ID', 'com.opensource.audiobook', false, () => {})
          Row() {
            Column() {
              Text('导出日志').fontSize(SETTING_TITLE_FONT_SIZE).fontColor($r('app.color.text_primary'))
              Text('导出日志文件到下载目录').fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor($r('app.color.text_hint')).margin({ top: 3 })
            }
            .alignItems(HorizontalAlign.Start).layoutWeight(1)

            Button('导出')
              .height(SETTING_BTN_HEIGHT).fontSize(BUTTON_FONT_SIZE)
              .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue'))
              .borderRadius(BUTTON_RADIUS).padding({ left: SETTING_BTN_PAD_H, right: SETTING_BTN_PAD_H })
              .onClick(() => { this.exportLog(); })
          }
          .width('100%').height(SETTING_ROW_HEIGHT)
          .padding({ left: SETTING_CARD_PAD_H, right: SETTING_CARD_PAD_H, top: SETTING_CARD_PAD_V, bottom: SETTING_CARD_PAD_V })
          this.SettingRow('问题反馈', '提交 Bug 或功能建议', true, () => {
            showAlert('问题反馈',
              '• 浏览器打开 Issues 页面\n• 可提交 Bug 或功能建议\n• 如无法跳转请手动访问',
              '前往', () => { this.openIssues(); }, '取消', true);
          })
          this.SettingRow('隐私政策', '查看完整隐私政策', true, () => {
            showAlert('隐私政策',
              '• 不收集任何用户个人数据\n• 所有数据存储在设备本地\n• 网络请求仅发往书源服务器\n• TTS 由系统引擎处理\n• 书源脚本在 WebView 沙箱执行',
              '知道了', () => {});
          })
        }
        .backgroundColor($r('app.color.bg_card'))
        .borderRadius(CARD_RADIUS_LARGE).margin({ left: CARD_MARGIN_H, right: CARD_MARGIN_H })
      }
      .width('100%').padding({ bottom: SETTING_SCROLL_BOTTOM })
    }
    .width('100%').height('100%')
    .scrollBar(BarState.Auto)
    .backgroundColor($r('app.color.bg_main'))
  }
}
