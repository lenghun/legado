import { ContentCache } from '../common/ContentCache';
import { SelfTest } from '../common/SelfTest';

@Component
export struct SettingsView {
  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @State cacheSize: number = 0;
  @State testStatus: string = '';
  @State testing: boolean = false;

  onRefresh(): void {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
  }

  aboutToAppear() {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
  }

  build() {
    Column() {
      // Cache row — no sub-title, inline with help
      Row() {
        Column() {
          Text('章节缓存').fontSize(15).fontColor('#e0e0e0')
          Text(`${this.cacheSize} 条已缓存`).fontSize(12).fontColor('#888').margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)

        Text('ⓘ')
          .fontSize(16).fontColor('#666').width(28).textAlign(TextAlign.Center)
          .onClick(() => {
            AlertDialog.show({
              title: '章节缓存',
              message: '已阅读过的章节内容会自动缓存到本地。\n\n• 离线时可阅读已缓存章节\n• 最多缓存 100 章\n• 清除后需重新联网加载',
              primaryButton: { value: '知道了', action: () => {} },
              secondaryButton: { value: '', action: () => {} }
            });
          })

        Button('清除', { type: ButtonType.Normal })
          .height(32).fontSize(13)
          .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
          .margin({ left: 8 })
          .enabled(this.cacheSize > 0)
          .onClick(() => {
            AlertDialog.show({
              title: '清除缓存',
              message: `确定清除 ${this.cacheSize} 条缓存？\n离线阅读将不可用。`,
              primaryButton: {
                value: '清除', fontColor: '#ef5350',
                action: () => {
                  ContentCache.getInstance().clearAll();
                  this.cacheSize = 0;
                }
              },
              secondaryButton: { value: '取消', action: () => {} }
            });
          })
      }
      .width('100%').padding(16)
      .backgroundColor('#121212')
      .borderRadius(8).margin({ left: 12, right: 12, top: 16 })

      // Self-test row — runs 61 on-device module tests
      Row() {
        Column() {
          Text('自测').fontSize(15).fontColor('#e0e0e0')
          Text(this.testStatus || '运行模块自测（61项）').fontSize(12).fontColor('#888').margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)

        Button('运行', { type: ButtonType.Normal })
          .height(32).fontSize(13)
          .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
          .enabled(!this.testing)
          .onClick(() => {
            this.testing = true;
            this.testStatus = '正在运行...';
            SelfTest.run().then((results) => {
              const passed = results.filter(r => r.passed).length;
              const failed = results.filter(r => !r.passed).length;
              this.testStatus = `${passed}通过 ${failed}失败`;
              this.testing = false;
            });
          })
      }
      .width('100%').padding(16)
      .backgroundColor('#121212')
      .borderRadius(8).margin({ left: 12, right: 12, top: 8 })

      // About
      Column() {
        Row() {
          Text('版本').fontSize(14).fontColor('#e0e0e0').layoutWeight(1)
          Text('1.0.1').fontSize(14).fontColor('#888')
        }
        .width('100%').padding({ top: 14, bottom: 10 })

        Row() {
          Text('Bundle').fontSize(14).fontColor('#e0e0e0').layoutWeight(1)
          Text('com.legadoTeam.app').fontSize(12).fontColor('#888')
        }
        .width('100%').padding({ bottom: 14 })
      }
      .width('100%').padding({ left: 16, right: 16 })
      .backgroundColor('#121212')
      .borderRadius(8).margin({ left: 12, right: 12, top: 8 })
    }
    .width('100%').height('100%')
  }
}
