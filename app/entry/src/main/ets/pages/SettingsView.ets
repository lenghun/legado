import { ContentCache } from '../common/ContentCache';

@Component
export struct SettingsView {
  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @State cacheSize: number = 0;

  onRefresh(): void {
    this.cacheSize = ContentCache.getInstance().getCacheSize();
  }

  build() {
    Column() {
      Text('设置').fontSize(18).fontWeight(FontWeight.Medium).fontColor('#e0e0e0')
        .width('100%').padding({ left: 16, top: 16, bottom: 12 })

      // Cache section
      Text('缓存').fontSize(13).fontColor('#888')
        .width('100%').padding({ left: 16, bottom: 4 })

      Row() {
        Column() {
          Text('章节缓存').fontSize(14).fontColor('#e0e0e0')
          Text(`${this.cacheSize} 条`).fontSize(12).fontColor('#666')
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)

        Button('清除缓存', { type: ButtonType.Normal })
          .height(36)
          .backgroundColor('#2a2a2a').fontColor('#e0e0e0').borderRadius(8)
          .onClick(() => {
            ContentCache.getInstance().clearAll();
            this.cacheSize = 0;
          })
      }
      .width('100%').padding(16)
      .backgroundColor('#1e1e1e')
      .borderRadius(8).margin({ left: 12, right: 12, bottom: 8 })

      // About section
      Text('关于').fontSize(13).fontColor('#888')
        .width('100%').padding({ left: 16, top: 8, bottom: 4 })

      Column() {
        Row() {
          Text('版本').fontSize(14).fontColor('#e0e0e0').layoutWeight(1)
          Text('1.0.1').fontSize(14).fontColor('#666')
        }
        .width('100%').padding({ top: 12, bottom: 8 })

        Row() {
          Text('Bundle').fontSize(14).fontColor('#e0e0e0').layoutWeight(1)
          Text('com.legadoTeam.app').fontSize(12).fontColor('#666')
        }
        .width('100%').padding({ bottom: 12 })
      }
      .width('90%').padding({ left: 16, right: 16 })
      .backgroundColor('#1e1e1e')
      .borderRadius(8).margin({ left: 12, right: 12 })
    }
    .width('100%').height('100%')
  }
}
