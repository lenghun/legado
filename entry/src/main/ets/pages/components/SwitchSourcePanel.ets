import { SourceOption, isNoticeChapter } from '../../common/SwitchSourceManager';
import { BACK_BUTTON_TEXT, BACK_BUTTON_SIZE,
  BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS,
  TOP_BAR_PADDING_H, LOADING_HINT_FONT_SIZE, SOURCE_NAME_FONT_SIZE,
  META_FONT_SIZE,
  PAGE_PADDING, DIVIDER_COLOR,
  TITLE_LARGE, FLOAT_MENU_BG_ALPHA } from '../../common/StyleSpec';

@Component
export struct SwitchSourcePanel {
  @Prop bookName: string = '';
  @Prop switchLoading: boolean = false;
  @Prop sourceOptions: SourceOption[] = [];
  @Prop statusBarInset: number = 36;
  onClose: () => void = () => {};
  onSelect: (opt: SourceOption, idx: number) => void = () => {};

  build() {
    // 底部弹出，半透明深色底+大圆角顶部20
    Column() {
      // 标题栏
      Row({ space: TOP_BAR_PADDING_H }) {
        Button(BACK_BUTTON_TEXT, { type: ButtonType.Normal })
          .width(BACK_BUTTON_SIZE).height(BACK_BUTTON_SIZE)
          .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_primary')).borderRadius(BTN_UNIFORM_RADIUS)
          .onClick(() => { this.onClose(); })

        Text('换源 - ' + this.bookName)
          .fontSize(TITLE_LARGE).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          .layoutWeight(1).maxLines(1)
      }
      .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: this.statusBarInset, bottom: 12 })

      if (this.switchLoading) {
        Column({ space: 16 }) {
          LoadingProgress().width(48).height(48)
          Text('正在搜索书源...').fontSize(LOADING_HINT_FONT_SIZE).fontColor($r('app.color.text_secondary'))
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        // 列表项无色块，极淡分割线
        List() {
          ForEach(this.sourceOptions, (opt: SourceOption, idx: number) => {
            ListItem() {
              Row({ space: 12 }) {
                // 左列：源名+状态行
                Column({ space: 4 }) {
                  Text(opt.name)
                    .fontSize(SOURCE_NAME_FONT_SIZE).fontWeight(FontWeight.Medium)
                    .fontColor(opt.isCurrent ? $r('app.color.accent_blue') : $r('app.color.text_primary')).maxLines(1)
                  if (opt.isCurrent) {
                    Text('当前书源').fontSize(META_FONT_SIZE).fontColor($r('app.color.accent_blue'))
                  } else if (opt.status) {
                    Text(opt.status).fontSize(META_FONT_SIZE).fontColor(opt.status === '未找到' ? $r('app.color.danger_red') : $r('app.color.accent_blue'))
                  } else if (!opt.isAssociated) {
                    Text('未关联').fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint'))
                  } else {
                    Text('已关联').fontSize(META_FONT_SIZE).fontColor($r('app.color.accent_blue'))
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)

                // 右列：章节数+最新章，右对齐
                Column({ space: 4 }) {
                  if (opt.chapterCount >= 0) {
                    Text(opt.chapterCount + '章').fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint'))
                  }
                  if (opt.lastChapter && !isNoticeChapter(opt.lastChapter)) {
                    Text(opt.lastChapter).fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint')).maxLines(2)
                  }
                }
                .alignItems(HorizontalAlign.End).justifyContent(FlexAlign.Center)
              }
              .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 8, bottom: 8 })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                if (!opt.isCurrent) {
                  this.onSelect(opt, idx);
                }
              })
            }

          }, (opt: SourceOption) => opt.name)
        }
        .width('100%').layoutWeight(1).padding({ top: 4, bottom: 4 })
      }
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg_button')).opacity(FLOAT_MENU_BG_ALPHA)
    .borderRadius({ topLeft: BTN_UNIFORM_RADIUS, topRight: BTN_UNIFORM_RADIUS })
  }
}
