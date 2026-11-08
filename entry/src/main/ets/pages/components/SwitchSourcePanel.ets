import { SourceOption, isNoticeChapter } from '../../common/SwitchSourceManager';
import { splitPanelRows, PanelRows } from '../../common/SwitchPanelFlow';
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

  /** 未命中折叠区是否展开（默认收起：避免 190 行"本书未命中"糊满整屏） */
  @State private showMissed: boolean = false;

  private rows(): PanelRows {
    return splitPanelRows(this.sourceOptions, this.showMissed);
  }

  build() {
    Column() {
      // ── 标题栏：返回 / 书名 / 刷新（三区对齐，按钮统一高度与圆角）
      Row({ space: TOP_BAR_PADDING_H }) {
        Button(BACK_BUTTON_TEXT, { type: ButtonType.Normal })
          .width(BACK_BUTTON_SIZE).height(BACK_BUTTON_SIZE)
          .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_primary'))
          .borderRadius(BTN_UNIFORM_RADIUS)
          .onClick(() => { this.onClose(); })

        Column({ space: 2 }) {
          Text($r('app.string.switch_source')).fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint'))
          Text(this.bookName || '未命名')
            .fontSize(TITLE_LARGE).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)

        Button(this.refreshing ? '刷新中…' : '缓存刷新', { type: ButtonType.Normal })
          .fontSize(BUTTON_FONT_SIZE).height(BACK_BUTTON_SIZE)
          .padding({ left: 14, right: 14 })
          .backgroundColor($r('app.color.bg_button'))
          .fontColor(this.refreshing ? $r('app.color.text_hint') : $r('app.color.accent_blue'))
          .borderRadius(BTN_UNIFORM_RADIUS)
          .enabled(!this.refreshing)
          .opacity(this.refreshing ? BUTTON_DISABLED_OPACITY : 1)
          .onClick(() => { this.onRefreshCache(); })
      }
      .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: this.statusBarInset, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      // ── 进度：胶囊底 + 计数，全部判定完成自动消失
      if (this.probeTotal > 0 && this.probeDone < this.probeTotal) {
        Row({ space: 8 }) {
          LoadingProgress().width(16).height(16).color($r('app.color.accent_blue'))
          Text(`正在刷新 ${this.probeDone}/${this.probeTotal}`)
            .fontSize(META_FONT_SIZE).fontColor($r('app.color.text_secondary'))
        }
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .backgroundColor($r('app.color.bg_button')).borderRadius(BTN_UNIFORM_RADIUS)
        .width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, bottom: 6 })
      }

      // ── 主列表：当前源 / 已关联源 / 本次命中源（分隔线，无卡片）
      List() {
        ForEach(this.rows().visible, (opt: SourceOption) => {
          ListItem() {
            Row({ space: 12 }) {
              Column({ space: 4 }) {
                Row({ space: 6 }) {
                  Text(opt.name)
                    .fontSize(SOURCE_NAME_FONT_SIZE).fontWeight(FontWeight.Medium)
                    .fontColor(opt.isCurrent ? $r('app.color.accent_blue') : $r('app.color.text_primary'))
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (opt.isCurrent) {
                    Text($r('app.string.current_source')).fontSize(META_FONT_SIZE)
                      .fontColor($r('app.color.accent_blue'))
                      .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                      .borderRadius(4).borderWidth(1).borderColor($r('app.color.accent_blue'))
                  }
                }
                if (!opt.isCurrent && opt.status) {
                  Text(opt.status).fontSize(META_FONT_SIZE)
                    .fontColor(opt.status === '未找到' ? $r('app.color.text_hint') : $r('app.color.text_secondary'))
                }
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)

              Column({ space: 4 }) {
                if (opt.chapterCount >= 0) {
                  Text(opt.chapterCount + ' 章').fontSize(META_FONT_SIZE).fontColor($r('app.color.text_secondary'))
                }
                if (opt.lastChapter && !isNoticeChapter(opt.lastChapter)) {
                  Text(opt.lastChapter).fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint')).maxLines(2)
                }
              }.alignItems(HorizontalAlign.End).justifyContent(FlexAlign.Center)
            }
            .width('100%')
            .padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 12, bottom: 12 })
            .alignItems(VerticalAlign.Center)
            .onClick(() => { if (!opt.isCurrent) { this.onSelect(opt); } })
          }
          .border({ width: { bottom: 0.5 }, color: $r('app.color.divider') })
        }, (opt: SourceOption) => opt.url)
      }
      .width('100%').layoutWeight(1).padding({ top: 4 })

      // ── 未命中折叠条：只报数量，点一下才铺开（默认收起，面板永远干净）
      if (this.rows().missed.length > 0 || this.showMissed) {
        Row({ space: 6 }) {
          Text(this.showMissed
            ? `收起未命中的 ${this.rows().missed.length} 个源`
            : `有 ${this.rows().missed.length} 个源未找到本书 · 点击查看`)
            .fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint'))
          Text(this.showMissed ? '▲' : '▼').fontSize(META_FONT_SIZE).fontColor($r('app.color.text_hint'))
        }
        .width('100%').justifyContent(FlexAlign.Center)
        .padding({ top: 10, bottom: 10 })
        .onClick(() => { this.showMissed = !this.showMissed; })
      }
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg_main'))
    .borderRadius({ topLeft: 20, topRight: 20 })
  }
}
