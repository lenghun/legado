import { window } from '@kit.ArkUI';
import { ContentCache } from '../common/ContentCache';
import { showAlert } from '../common/AlertDialogHelper';
import { common, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from '../common/FileLogger';
import { LogExporter } from '../common/LogExporter';
import { BUTTON_RADIUS, APP_VERSION } from '../common/StyleSpec';

const TAG = 'SettingsView';

@Component
export struct SettingsView {
  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @State cacheSize: number = 0;
  @State statusBarInset: number = 36;

  onRefresh(): void {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
  }

  async aboutToAppear() {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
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
      showAlert('问题反馈', '请在浏览器中访问：\natomgit.com/gcw_9HtxXGlJ/read-listen/issues/create', '知道了', () => {});
    }
  }

  private async exportLog(): Promise<void> {
    const ctx = getContext(this) as common.UIAbilityContext;
    const result = await LogExporter.exportLog(ctx);
    if (result.success) {
      showAlert('导出成功', result.message, '知道了', () => {});
    } else {
      showAlert('导出日志', result.message, '知道了', () => {});
    }
  }

  @Builder
  SectionHeader(title: string) {
    Text(title)
      .fontSize(13).fontColor($r('app.color.text_secondary'))
      .margin({ left: 20, bottom: 8, top: 24 })
  }

  @Builder
  SettingRow(title: string, subtitle: string, showArrow: boolean, action: () => void) {
    Row() {
      Column() {
        Text(title).fontSize(16).fontColor($r('app.color.text_primary'))
        if (subtitle.length > 0) {
          Text(subtitle).fontSize(12).fontColor($r('app.color.text_secondary')).margin({ top: 3 })
        }
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)

      if (showArrow) {
        Text('›')
          .fontSize(22).fontColor($r('app.color.text_hint')).width(24).textAlign(TextAlign.Center)
      }
    }
    .width('100%').height(56).padding({ left: 20, right: 20 })
    .onClick(() => action())
  }

  @Builder
  DividerLine() {
    Divider().color($r('app.color.divider')).margin({ left: 20 })
  }

  build() {
    Column() {
      // ===== 数据管理 =====
      this.SectionHeader('数据管理')
      Column() {
        this.SettingRow('章节缓存', `${this.cacheSize} 条已缓存`, true, () => {
          showAlert('章节缓存',
            '已阅读过的章节内容会自动缓存到本地。\n\n' +
            '• 离线时可阅读已缓存章节\n' +
            '• 最多缓存 10000 章\n' +
            '• 超限时自动淘汰最旧 50%\n' +
            '• 清除后需重新联网加载',
            '知道了', () => {});
        })
        this.DividerLine()
        Row() {
          Column() {
            Text('清除缓存').fontSize(16).fontColor($r('app.color.text_primary'))
            Text('删除所有已缓存的章节内容').fontSize(12).fontColor($r('app.color.text_secondary')).margin({ top: 3 })
          }
          .alignItems(HorizontalAlign.Start).layoutWeight(1)

          Button('清除')
            .height(36).fontSize(14)
            .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue'))
            .borderRadius(BUTTON_RADIUS).padding({ left: 20, right: 20 })
            .enabled(this.cacheSize > 0)
            .onClick(() => {
              showAlert('清除缓存', `确定清除 ${this.cacheSize} 条缓存？\n离线阅读将不可用。`, '清除', () => {
                ContentCache.getInstance().clearAll();
                this.cacheSize = 0;
              }, '取消', true);
            })
        }
        .width('100%').height(64).padding({ left: 20, right: 20 })
      }
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(12).margin({ left: 16, right: 16 })

      // ===== 关于 =====
      this.SectionHeader('关于')
      Column() {
        this.SettingRow('版本', APP_VERSION, false, () => {})
        this.DividerLine()
        this.SettingRow('Bundle ID', 'com.opensource.audiobook', false, () => {})
        this.DividerLine()
        this.SettingRow('应用日志', '查看最近的应用日志', true, () => {
          FileLogger.getInstance().flushNow();
          const log = FileLogger.getInstance().readLatestLog(500);
          showAlert('应用日志（最近500行）', log, '知道了', () => {});
        })
        this.DividerLine()
        Row() {
          Column() {
            Text('导出日志').fontSize(16).fontColor($r('app.color.text_primary'))
            Text('导出日志文件到下载目录').fontSize(12).fontColor($r('app.color.text_secondary')).margin({ top: 3 })
          }
          .alignItems(HorizontalAlign.Start).layoutWeight(1)

          Button('导出')
            .height(36).fontSize(14)
            .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.accent_blue'))
            .borderRadius(BUTTON_RADIUS).padding({ left: 20, right: 20 })
            .onClick(() => { this.exportLog(); })
        }
        .width('100%').height(64).padding({ left: 20, right: 20 })
        this.DividerLine()
        this.SettingRow('问题反馈', '提交 Bug 或功能建议', true, () => {
          showAlert('问题反馈',
            '点击「前往」将在浏览器中打开 Issues 页面，\n您可以在此提交 Bug 反馈或功能建议。',
            '前往', () => { this.openIssues(); }, '取消', true);
        })
        this.DividerLine()
        this.SettingRow('隐私政策', '查看完整隐私政策', true, () => {
          showAlert('开源听书 隐私政策',
            '本应用不收集、不上传、不共享任何用户个人数据。\n\n' +
            '• 阅读记录、书架数据、缓存内容均存储在设备本地\n' +
            '• 网络请求仅发送至您导入的第三方书源服务器\n' +
            '• TTS由系统引擎处理，不录制用户语音\n' +
            '• 书源脚本在WebView沙箱内执行\n\n' +
            '完整隐私政策请查看项目根目录 PRIVACY.md',
            '知道了', () => {});
        })
      }
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(12).margin({ left: 16, right: 16 })
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg_main'))
  }
}
