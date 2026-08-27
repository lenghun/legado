import { window } from '@kit.ArkUI';
import { ContentCache } from '../common/ContentCache';
import { showAlert } from '../common/AlertDialogHelper';
import { common, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { LogExporter } from '../common/LogExporter';
import { APP_VERSION, SETTING_SECTION_FONT_SIZE, SETTING_TITLE_FONT_SIZE,
  SETTING_SUBTITLE_FONT_SIZE, SETTING_ARROW_FONT_SIZE, BUTTON_FONT_SIZE,
  BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS,
  SETTING_SCROLL_BOTTOM,
  SETTING_RADIO_SIZE, SETTING_RADIO_INNER,
  PAGE_PADDING, DIVIDER_COLOR } from '../common/StyleSpec';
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
    // 只保存状态+更新UI，不recreate，切换很顺畅
    this.ttsEngineType = type;
    Storage.getInstance().putTtsEngine(type);
    TTSManager.getInstance().setEngineType(type);
    TTSManager.getInstance().resetMultiTtsFailures();
  }

  @Builder
  SectionHeader(title: string) {
    Text(title)
      .fontSize(SETTING_SECTION_FONT_SIZE).fontColor($r('app.color.text_secondary'))
      .margin({ left: PAGE_PADDING, bottom: 4, top: 16 })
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
    .width('100%').height(BTN_UNIFORM_HEIGHT)
    .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
    .onClick(() => action())
  }

  @Builder
  EngineRadioRow(title: string, subtitle: string, selected: boolean, action: () => void) {
    Button({ type: ButtonType.Normal }) {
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
      .width('100%').height(BTN_UNIFORM_HEIGHT)
      .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
    }
    .width('100%').height(BTN_UNIFORM_HEIGHT)
    .backgroundColor(Color.Transparent)
    .borderRadius(0)
    .onClick(() => action())
  }

  build() {
    Scroll() {
      Column() {
        // 分组标题小字灰色
        this.SectionHeader('朗读设置')
        // 无色块容器，每行直接在背景上，极淡分割线分隔
        Column() {
          // 系统TTS
          Button({ type: ButtonType.Normal }) {
            Row() {
              Column() {
                Text('系统TTS').fontSize(SETTING_TITLE_FONT_SIZE).fontColor($r('app.color.text_primary'))
                Text('默认，离线可用，无需安装额外应用').fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor($r('app.color.text_hint')).margin({ top: 3 })
              }
              .alignItems(HorizontalAlign.Start).layoutWeight(1)

              Stack() {
                Circle({ width: SETTING_RADIO_SIZE, height: SETTING_RADIO_SIZE })
                  .fill(this.ttsEngineType === TtsEngineType.SYSTEM ? $r('app.color.accent_blue') : $r('app.color.bg_button'))
                  .stroke(this.ttsEngineType === TtsEngineType.SYSTEM ? $r('app.color.accent_blue') : $r('app.color.text_hint'))
                  .strokeWidth(2)
                if (this.ttsEngineType === TtsEngineType.SYSTEM) {
                  Circle({ width: SETTING_RADIO_INNER, height: SETTING_RADIO_INNER })
                    .fill($r('app.color.text_primary'))
                }
              }
              .width(SETTING_RADIO_SIZE).height(SETTING_RADIO_SIZE)
              .margin({ left: 8 })
            }
            .width('100%').height(BTN_UNIFORM_HEIGHT)
            .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
          }
          .width('100%').height(BTN_UNIFORM_HEIGHT)
          .backgroundColor(Color.Transparent)
          .borderRadius(0)
          .onClick(() => { this.selectTtsEngine(TtsEngineType.SYSTEM); })

          Divider().color(DIVIDER_COLOR).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })

          // MultiTTS转发器
          Button({ type: ButtonType.Normal }) {
            Row() {
              Column() {
                Text('MultiTTS转发器').fontSize(SETTING_TITLE_FONT_SIZE).fontColor($r('app.color.text_primary'))
                Text('需安装MultiTTS应用，音质更好').fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor($r('app.color.text_hint')).margin({ top: 3 })
              }
              .alignItems(HorizontalAlign.Start).layoutWeight(1)

              Stack() {
                Circle({ width: SETTING_RADIO_SIZE, height: SETTING_RADIO_SIZE })
                  .fill(this.ttsEngineType === TtsEngineType.MULTITTS ? $r('app.color.accent_blue') : $r('app.color.bg_button'))
                  .stroke(this.ttsEngineType === TtsEngineType.MULTITTS ? $r('app.color.accent_blue') : $r('app.color.text_hint'))
                  .strokeWidth(2)
                if (this.ttsEngineType === TtsEngineType.MULTITTS) {
                  Circle({ width: SETTING_RADIO_INNER, height: SETTING_RADIO_INNER })
                    .fill($r('app.color.text_primary'))
                }
              }
              .width(SETTING_RADIO_SIZE).height(SETTING_RADIO_SIZE)
              .margin({ left: 8 })
            }
            .width('100%').height(BTN_UNIFORM_HEIGHT)
            .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
          }
          .width('100%').height(BTN_UNIFORM_HEIGHT)
          .backgroundColor(Color.Transparent)
          .borderRadius(0)
          .onClick(() => { this.selectTtsEngine(TtsEngineType.MULTITTS); })
        }

        this.SectionHeader('数据管理')
        Column() {
          this.SettingRow('章节缓存', `${this.cacheSize} 条已缓存`, true, () => {
            showAlert('章节缓存',
              '• 离线时可阅读已缓存章节\n• 最多缓存 10000 章\n• 超限时自动淘汰最旧 50%\n• 清除后需重新联网加载',
              '知道了', () => {});
          })
          Divider().color(DIVIDER_COLOR).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
          Row() {
            Column() {
              Text('清除缓存').fontSize(SETTING_TITLE_FONT_SIZE).fontColor($r('app.color.text_primary'))
              Text('删除所有已缓存的章节内容').fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor($r('app.color.text_hint')).margin({ top: 3 })
            }
            .alignItems(HorizontalAlign.Start).layoutWeight(1)

            Button('清除')
              .height(BTN_UNIFORM_HEIGHT).fontSize(BUTTON_FONT_SIZE)
              .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue'))
              .borderRadius(BTN_UNIFORM_RADIUS).padding({ left: 16, right: 16 })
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
          .width('100%').height(BTN_UNIFORM_HEIGHT)
          .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
        }

        this.SectionHeader('关于')
        Column() {
          this.SettingRow('版本', APP_VERSION, false, () => {})
          Divider().color(DIVIDER_COLOR).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
          this.SettingRow('Bundle ID', 'com.opensource.audiobook', false, () => {})
          Divider().color(DIVIDER_COLOR).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
          Row() {
            Column() {
              Text('导出日志').fontSize(SETTING_TITLE_FONT_SIZE).fontColor($r('app.color.text_primary'))
              Text('导出日志文件到下载目录').fontSize(SETTING_SUBTITLE_FONT_SIZE).fontColor($r('app.color.text_hint')).margin({ top: 3 })
            }
            .alignItems(HorizontalAlign.Start).layoutWeight(1)

            Button('导出')
              .height(BTN_UNIFORM_HEIGHT).fontSize(BUTTON_FONT_SIZE)
              .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue'))
              .borderRadius(BTN_UNIFORM_RADIUS).padding({ left: 16, right: 16 })
              .onClick(() => { this.exportLog(); })
          }
          .width('100%').height(BTN_UNIFORM_HEIGHT)
          .padding({ left: PAGE_PADDING, right: PAGE_PADDING })
          Divider().color(DIVIDER_COLOR).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
          this.SettingRow('问题反馈', '提交 Bug 或功能建议', true, () => {
            showAlert('问题反馈',
              '• 浏览器打开 Issues 页面\n• 可提交 Bug 或功能建议\n• 如无法跳转请手动访问',
              '前往', () => { this.openIssues(); }, '取消', true);
          })
          Divider().color(DIVIDER_COLOR).strokeWidth(1).margin({ left: PAGE_PADDING, right: PAGE_PADDING })
          this.SettingRow('隐私政策', '查看完整隐私政策', true, () => {
            showAlert('隐私政策',
              '• 不收集任何用户个人数据\n• 所有数据存储在设备本地\n• 网络请求仅发往书源服务器\n• TTS 由系统引擎处理\n• 书源脚本在 WebView 沙箱执行',
              '知道了', () => {});
          })
        }
      }
      .width('100%').padding({ bottom: SETTING_SCROLL_BOTTOM })
    }
    .width('100%').height('100%')
    .scrollBar(BarState.Auto)
    .backgroundColor($r('app.color.bg_main'))
  }
}
