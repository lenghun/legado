/**
 * SourceHelpDialog.ets — 书源页「帮助」弹窗（替换原来的一坨 AlertDialog 纯文本）
 *
 * 设计：
 *  - 分区（导入方式 / 列表操作 / 注意事项），每区一小标题 + 条目，条目用短句 + 行内代码样式
 *  - 固定最大高度 + 可滚动，避免长文本把屏幕撑爆
 *  - 底部单个主按钮，视觉上只有一个行动点
 */
import { META_FONT_SIZE, TITLE_LARGE, BUTTON_FONT_SIZE, BTN_UNIFORM_RADIUS, BTN_UNIFORM_HEIGHT } from '../../common/ui/StyleSpec';
import { ThemeColors } from '@audiobook/shared-infra';


interface HelpItem {
  text: string;
  hint: string;
}

interface HelpSection {
  title: string;
  items: HelpItem[];
}

const SECTIONS: HelpSection[] = [
  {
    title: '导入书源',
    items: [
      { text: '网络导入', hint: '粘贴合集链接（JSON 或书源地址）' },
      { text: '文件导入', hint: '选择本地 .json / .txt，支持一次多选' },
      { text: '二维码导入', hint: '扫描分享出的书源二维码' }
    ]
  },
  {
    title: '列表操作',
    items: [
      { text: '搜索框', hint: '按书名 / 分组实时过滤' },
      { text: '开关', hint: '启用或禁用单个书源' },
      { text: '长按条目', hint: '删除该源' },
      { text: '检测清除', hint: '批量探测并移除失效源' },
      { text: '批量编辑', hint: '多选后统一删除 / 启停' }
    ]
  },
  {
    title: '注意事项',
    items: [
      { text: '只解释规则，不执行脚本', hint: '含 @js: / <js> 的规则按空处理' },
      { text: '导入后会逐个校验', hint: '源多时耗时较长，属正常现象' },
      { text: '书源来自第三方', hint: '可用性取决于站点本身，失效请自行替换' }
    ]
  }
];

@CustomDialog
export struct SourceHelpDialog {
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  controller?: CustomDialogController;

  build() {
    Column({ space: 14 }) {
      Row() {
        Text($r('app.string.source_help_title'))
          .fontSize(TITLE_LARGE).fontWeight(FontWeight.Medium).fontColor(this.themeColors.textPrimary)
          .layoutWeight(1)
        Button('关闭', { type: ButtonType.Normal })
          .fontSize(BUTTON_FONT_SIZE).height(32).padding({ left: 14, right: 14 })
          .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textSecondary)
          .borderRadius(BTN_UNIFORM_RADIUS)
          .onClick(() => { this.controller?.close(); })
      }.width('100%').alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 16 }) {
          ForEach(SECTIONS, (sec: HelpSection) => {
            Column({ space: 8 }) {
              Text(sec.title)
                .fontSize(META_FONT_SIZE).fontWeight(FontWeight.Medium).fontColor(this.themeColors.accent)
              ForEach(sec.items, (it: HelpItem) => {
                Row({ space: 8 }) {
                  Text('·').fontSize(META_FONT_SIZE).fontColor(this.themeColors.textHint)
                  Text(it.text)
                    .fontSize(META_FONT_SIZE).fontColor(this.themeColors.textPrimary)
                    .fontWeight(FontWeight.Medium)
                  Text(it.hint)
                    .fontSize(META_FONT_SIZE).fontColor(this.themeColors.textHint)
                    .layoutWeight(1).maxLines(2)
                }.width('100%').alignItems(VerticalAlign.Top)
              }, (it: HelpItem) => it.text)
            }.alignItems(HorizontalAlign.Start).width('100%')
          }, (sec: HelpSection) => sec.title)
        }.width('100%')
      }
      .constraintSize({ maxHeight: 420 })
      .scrollBar(BarState.Auto)
      .align(Alignment.TopStart)

      Button('知道了', { type: ButtonType.Normal })
        .width('100%').height(BTN_UNIFORM_HEIGHT)
        .backgroundColor(this.themeColors.accent).fontColor(this.themeColors.onButton)
        .borderRadius(BTN_UNIFORM_RADIUS)
        .onClick(() => { this.controller?.close(); })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 18, bottom: 18 })
    .backgroundColor(this.themeColors.bgMain)
    .borderRadius(16)
  }
}
