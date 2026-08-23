import { SourceOption } from '../../common/SwitchSourceManager';
import { BACK_BUTTON_TEXT, BACK_BUTTON_SIZE, BUTTON_RADIUS, TOP_BAR_PADDING_H,
  LIST_ITEM_PADDING, LOADING_HINT_FONT_SIZE, SOURCE_NAME_FONT_SIZE,
  META_FONT_SIZE, HINT_SMALL_FONT_SIZE } from '../../common/StyleSpec';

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
      Row({ space: TOP_BAR_PADDING_H }) {
        Button(BACK_BUTTON_TEXT, { type: ButtonType.Normal })
          .width(BACK_BUTTON_SIZE).height(BACK_BUTTON_SIZE)
          .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_primary')).borderRadius(BUTTON_RADIUS)
          .onClick(() => { this.onClose(); })

        Text('换源 - ' + this.bookName)
          .fontSize(SOURCE_NAME_FONT_SIZE).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          .layoutWeight(1).maxLines(1)
      }
      .width('100%').padding({ left: TOP_BAR_PADDING_H, right: TOP_BAR_PADDING_H, top: this.statusBarInset })
      if (this.switchLoading) {
        Column({ space: 8 }) {
          LoadingProgress().width(40).height(40)
          Text('正在搜索书源...').fontSize(LOADING_HINT_FONT_SIZE).fontColor($r('app.color.text_secondary'))
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        List({ space: 4 }) {
          ForEach(this.sourceOptions, (opt: SourceOption, idx: number) => {
            ListItem() {
              Row({ space: 12 }) {
                Column() {
                  Text(opt.name)
                    .fontSize(SOURCE_NAME_FONT_SIZE).fontWeight(FontWeight.Medium)
                    .fontColor(opt.isCurrent ? $r('app.color.text_hint') : $r('app.color.text_primary')).maxLines(1)
                  if (opt.isCurrent) {
                    Text('当前书源').fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint'))
                  } else if (opt.status) {
                    Text(opt.status).fontSize(META_FONT_SIZE).fontColor(opt.status === '未找到' ? $r('app.color.danger_red') : $r('app.color.accent_blue'))
                  } else if (!opt.isAssociated) {
                    Text('未关联').fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint'))
                  } else {
                    Text('已关联').fontSize(META_FONT_SIZE).fontColor($r('app.color.accent_blue'))
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
              }
              .width('100%').padding(LIST_ITEM_PADDING).borderRadius(BUTTON_RADIUS)
              .backgroundColor(opt.isCurrent ? $r('app.color.bg_button') : $r('app.color.bg_card'))
              .opacity(opt.isCurrent ? 0.5 : 1.0)
              .onClick(() => {
                if (!opt.isCurrent) {
                  this.onSelect(opt, idx);
                }
              })
            }
          }, (opt: SourceOption) => opt.name)
        }
        .width('100%').layoutWeight(1)
      }
    }
    .width('100%').height('100%').backgroundColor($r('app.color.bg_main'))
  }
}
