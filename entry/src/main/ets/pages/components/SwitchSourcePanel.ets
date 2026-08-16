import { SourceOption } from '../../common/SwitchSourceManager';

/**
 * SwitchSourcePanel — 换源面板 UI 组件。
 * 从 ReaderPage 提取为独立组件。
 */
@Component
export struct SwitchSourcePanel {
  @Prop bookName: string = '';
  @Prop switchLoading: boolean = false;
  @Prop sourceOptions: SourceOption[] = [];
  @Prop statusBarInset: number = 36;
  onClose: () => void = () => {};
  onSelect: (opt: SourceOption, idx: number) => void = () => {};

  build() {
    Column() {
      // Header
      Row({ space: 8 }) {
        Button('返回', { type: ButtonType.Normal })
          .height(36)
          .backgroundColor($r('app.color.bg_button')).fontColor('#ffffff').borderRadius(8)
          .onClick(() => { this.onClose(); })

        Text('换源 - ' + this.bookName)
          .fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          .layoutWeight(1).maxLines(1)
      }
      .width('100%').padding({ left: 8, right: 8, top: this.statusBarInset })

      // Source list
      if (this.switchLoading) {
        Column({ space: 8 }) {
          LoadingProgress().width(40).height(40)
          Text('正在搜索书源...').fontSize(14).fontColor($r('app.color.text_secondary'))
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        List({ space: 4 }) {
          ForEach(this.sourceOptions, (opt: SourceOption, idx: number) => {
            ListItem() {
              Row({ space: 12 }) {
                Column() {
                  Text(opt.name)
                    .fontSize(16).fontWeight(FontWeight.Medium)
                    .fontColor(opt.isCurrent ? $r('app.color.text_hint') : $r('app.color.text_primary')).maxLines(1)
                  if (opt.isCurrent) {
                    Text('当前书源').fontSize(11).fontColor($r('app.color.text_hint'))
                  } else if (opt.status) {
                    Text(opt.status).fontSize(11).fontColor(opt.status === '未找到' ? $r('app.color.danger_red') : $r('app.color.accent_blue'))
                  } else if (!opt.isAssociated) {
                    Text('未关联').fontSize(11).fontColor($r('app.color.text_hint'))
                  } else {
                    Text('已关联').fontSize(11).fontColor($r('app.color.accent_blue'))
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
              }
              .width('100%').padding(12).borderRadius(8)
              .backgroundColor(opt.isCurrent ? '#0A0A0A' : $r('app.color.bg_card'))
              .opacity(opt.isCurrent ? 0.5 : 1.0)
              .onClick(() => {
                if (!opt.isCurrent) {
                  this.onSelect(opt, idx);
                }
              })
            }
          })
        }
        .width('100%').layoutWeight(1).padding({ left: 8, right: 8 })
      }
    }
  }
}
