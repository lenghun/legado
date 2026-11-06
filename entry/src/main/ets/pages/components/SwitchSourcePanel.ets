import { SourceOption, isNoticeChapter } from '../../common/SwitchSourceManager';
import { BACK_BUTTON_TEXT, BACK_BUTTON_SIZE,
  BTN_UNIFORM_RADIUS,
  TOP_BAR_PADDING_H, SOURCE_NAME_FONT_SIZE,
  META_FONT_SIZE, BUTTON_FONT_SIZE, BUTTON_DISABLED_OPACITY,
  PAGE_PADDING, DIVIDER_COLOR,
  TITLE_LARGE, FLOAT_MENU_BG_ALPHA } from '../../common/StyleSpec';

@Component
export struct SwitchSourcePanel {
  @Prop bookName: string = '';
  @Prop sourceOptions: SourceOption[] = [];
  @Prop statusBarInset: number = 36;
  /** 缓存刷新进行中：按钮置灰改文案，旧结果列表保持显示不变，新任务跑完瞬间整表替换 */
  @Prop refreshing: boolean = false;
  /** 探测总进度：done<total 显示"探测中 x/N"，全部判定完成即隐藏（简报10-B） */
  @Prop probeDone: number = 0;
  @Prop probeTotal: number = 0;
  onClose: () => void = () => {};
  onSelect: (opt: SourceOption) => void = () => {};
  onRefreshCache: () => void = () => {};

  /** 全或无制：刷新未完成的源（'刷新中'）不显示；初始只有当前源+已关联源，探测成功的源逐个出现 */
  private visibleOptions(): SourceOption[] {
    return this.sourceOptions.filter((o: SourceOption): boolean => {
      return o.isCurrent || o.isAssociated || o.status !== '刷新中';
    });
  }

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

        // 缓存刷新：手动重算（旧结果保持显示，新任务跑完才原子替换缓存并整表重铺）
        Button(this.refreshing ? '刷新中…' : '缓存刷新', { type: ButtonType.Normal })
          .fontSize(BUTTON_FONT_SIZE)
          .height(BACK_BUTTON_SIZE)
          .padding({ left: 12, right: 12 })
          .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_primary'))
          .borderRadius(BTN_UNIFORM_RADIUS)
          .enabled(!this.refreshing)
          .opacity(this.refreshing ? BUTTON_DISABLED_OPACITY : 1)
          .onClick(() => { this.onRefreshCache(); })
      }
      .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: this.statusBarInset, bottom: 12 })

      // 探测进度行：任务进行中显示"探测中 x/N"（x=已判定源数，N=总源数），全部完成即隐藏
      if (this.probeTotal > 0 && this.probeDone < this.probeTotal) {
        Text(`刷新中 ${this.probeDone}/${this.probeTotal}`)
          .fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint'))
          .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, bottom: 4 })
      }

      // 列表项无色块，极淡分割线
      List() {
        ForEach(this.visibleOptions(), (opt: SourceOption) => {
          ListItem() {
            Row({ space: 12 }) {
              // 左列：源名+状态行（当前源高亮/切换中临时态；其余仅章节数+末章）
              Column({ space: 4 }) {
                Text(opt.name)
                  .fontSize(SOURCE_NAME_FONT_SIZE).fontWeight(FontWeight.Medium)
                  .fontColor(opt.isCurrent ? $r('app.color.accent_blue') : $r('app.color.text_primary')).maxLines(1)
                if (opt.isCurrent) {
                  Text('当前书源').fontSize(META_FONT_SIZE).fontColor($r('app.color.accent_blue'))
                } else if (opt.status) {
                  Text(opt.status).fontSize(META_FONT_SIZE).fontColor((opt.status === '未找到' || opt.status === '本书未命中') ? $r('app.color.text_hint') : $r('app.color.accent_blue'))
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
                this.onSelect(opt);
              }
            })
          }

        }, (opt: SourceOption) => opt.url)
      }
      .width('100%').layoutWeight(1).padding({ top: 4, bottom: 4 })
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg_button')).opacity(FLOAT_MENU_BG_ALPHA)
    .borderRadius({ topLeft: BTN_UNIFORM_RADIUS, topRight: BTN_UNIFORM_RADIUS })
  }
}
