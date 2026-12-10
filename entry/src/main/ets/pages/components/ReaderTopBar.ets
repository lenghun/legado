import { BACK_BUTTON_TEXT, BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS, TITLE_LARGE, SUBTITLE_FONT_SIZE, PAGE_PADDING } from '../../common/ui/StyleSpec';
import { shouldShowReaderTopBar, shouldShowReaderActionButtons } from '../../common/ui/UiVisibility';
import { ThemeColors } from '@audiobook/shared-infra';

@Component
export struct ReaderTopBar {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @Prop showControls: boolean;
  @Prop listLoading: boolean;
  @Prop loading: boolean;
  @Prop errorMsg: string;
  @Prop statusBarInset: number;
  @Prop currentIdx: number;
  @Prop totalChapters: number;
  @Prop bookName: string;
  @Prop chapterName: string = '';
  onBack: () => void = () => {};
  onChapterList: () => void = () => {};
  onSwitchSource: () => void = () => {};

  build() {
    if (shouldShowReaderTopBar(this.showControls, this.listLoading, this.loading, this.errorMsg)) {
      // 半透明悬浮胶囊：bg_button带透明度+圆角20
      Column() {
        // 第一行：返回← + 目录(中间layoutWeight) + 换源 —— 三个按钮始终显示，不受loading影响
        Row() {
          Button(BACK_BUTTON_TEXT, { type: ButtonType.Normal }).width(BTN_UNIFORM_HEIGHT).height(BTN_UNIFORM_HEIGHT)
            .backgroundColor(Color.Transparent).fontColor(this.themeColors.textPrimary).borderRadius(BTN_UNIFORM_RADIUS)
            .onClick(() => { this.onBack(); })
          Button('目录', { type: ButtonType.Normal }).layoutWeight(1).height(BTN_UNIFORM_HEIGHT)
            .backgroundColor(Color.Transparent).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
            .onClick(() => { this.onChapterList(); })
          Button('换源', { type: ButtonType.Normal }).height(BTN_UNIFORM_HEIGHT).padding({ left: 12, right: 12 })
            .backgroundColor(Color.Transparent).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
            .onClick(() => { this.onSwitchSource(); })
        }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: this.statusBarInset, bottom: 8 })

        // 第二行：章节标题 + 书名进度（loading时显示"加载中..."）
        if (shouldShowReaderActionButtons(this.listLoading, this.loading, this.errorMsg)) {
          Row() {
            Column() {
              Text(this.chapterName).fontSize(TITLE_LARGE).fontWeight(FontWeight.Medium).fontColor(this.themeColors.textPrimary).maxLines(1).margin({ bottom: 4 })
              Text(`${this.bookName} · ${this.currentIdx + 1}/${this.totalChapters}章`)
                .fontSize(SUBTITLE_FONT_SIZE).fontColor(this.themeColors.textHint).maxLines(1)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 4, bottom: 12 })
        } else {
          Row() {
            Text($r('app.string.reader_loading')).fontSize(TITLE_LARGE).fontWeight(FontWeight.Medium)
              .fontColor(this.themeColors.textHint).maxLines(1)
          }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 4, bottom: 12 })
        }
      }
      .width('100%')
      // 不要用 .opacity()：它作用于整棵子树（标题文字也会变透明），且背景透出正文造成字压字。
      .backgroundColor(this.themeColors.floatBg)
      .borderRadius({ topLeft: BTN_UNIFORM_RADIUS, topRight: BTN_UNIFORM_RADIUS })
      .position({ x: 0, y: 0 })
    }
  }
}
