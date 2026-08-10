import { ContentCache } from '../common/ContentCache';
import { showAlert } from '../common/AlertDialogHelper';
import { common, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'SettingsView';

@Component
export struct SettingsView {
  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @State cacheSize: number = 0;

  onRefresh(): void {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
  }

  aboutToAppear() {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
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

  build() {
    Column() {
      // Cache row
      Row() {
        Column() {
          Text('章节缓存').fontSize(15).fontColor($r('app.color.text_primary'))
          Text(`${this.cacheSize} 条已缓存`).fontSize(12).fontColor($r('app.color.text_secondary')).margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)

        Text('ⓘ')
          .fontSize(16).fontColor($r('app.color.text_hint')).width(28).textAlign(TextAlign.Center)
          .onClick(() => {
            showAlert('章节缓存', '已阅读过的章节内容会自动缓存到本地。\n\n• 离线时可阅读已缓存章节\n• 最多缓存 100 章\n• 清除后需重新联网加载', '知道了', () => {});
          })

        Button('清除', { type: ButtonType.Normal })
          .height(32).fontSize(13)
          .backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
          .margin({ left: 8 })
          .enabled(this.cacheSize > 0)
          .onClick(() => {
            showAlert('清除缓存', `确定清除 ${this.cacheSize} 条缓存？\n离线阅读将不可用。`, '清除', () => {
              ContentCache.getInstance().clearAll();
              this.cacheSize = 0;
            }, '取消', true);
          })
      }
      .width('100%').padding(16)
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(8).margin({ left: 12, right: 12, top: 16 })

      // About
      Column() {
        Row() {
          Text('版本').fontSize(14).fontColor($r('app.color.text_primary')).layoutWeight(1)
          Text('1.0.1').fontSize(14).fontColor($r('app.color.text_secondary'))
        }
        .width('100%').padding({ top: 14, bottom: 10 })

        Row() {
          Text('Bundle').fontSize(14).fontColor($r('app.color.text_primary')).layoutWeight(1)
          Text('com.legadoTeam.app').fontSize(12).fontColor($r('app.color.text_secondary'))
        }
        .width('100%').padding({ bottom: 10 })

        // 问题反馈入口
        Row() {
          Text('问题反馈').fontSize(14).fontColor($r('app.color.text_primary')).layoutWeight(1)
          Text('前往').fontSize(14).fontColor($r('app.color.accent_blue'))
        }
        .width('100%').padding({ bottom: 10 })
        .onClick(() => {
          showAlert('问题反馈', '点击「前往」将在浏览器中打开 Issues 页面，\n您可以在此提交 Bug 反馈或功能建议。', '前往', () => { this.openIssues(); }, '取消', true);
        })

        // 隐私政策入口
        Row() {
          Text('隐私政策').fontSize(14).fontColor($r('app.color.text_primary')).layoutWeight(1)
          Text('查看').fontSize(14).fontColor($r('app.color.accent_blue'))
        }
        .width('100%').padding({ bottom: 14 })
        .onClick(() => {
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
      .width('100%').padding({ left: 16, right: 16 })
      .backgroundColor($r('app.color.bg_card'))
      .borderRadius(8).margin({ left: 12, right: 12, top: 8 })
    }
    .width('100%').height('100%')
  }
}
