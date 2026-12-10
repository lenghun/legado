import { window } from '@kit.ArkUI';
import { showAlert } from '../common/ui/AlertDialogHelper';
import { BookSourceManager, BookSource } from '../common/source/BookSourceManager';
import { BookshelfManager } from '../common/bookshelf/BookshelfManager';
import { doNetworkImport, scanQRCode, doFileImport } from './SourceActions';
import { BTN_UNIFORM_HEIGHT, BTN_UNIFORM_RADIUS, SEARCH_UNIFORM_HEIGHT, SEARCH_UNIFORM_RADIUS, TOP_BAR_PADDING_H, EMPTY_STATE_FONT_SIZE, EMPTY_STATE_SUB_FONT_SIZE, STATUS_LINE_FONT_SIZE, ICON_BUTTON_FONT_SIZE, SEARCH_HINT_FONT_SIZE, STATUS_MSG_FONT_SIZE, TAG_SMALL_FONT_SIZE, SOURCE_NAME_FONT_SIZE, PAGE_PADDING } from '../common/ui/StyleSpec';
import { SourceHelpDialog } from './components/SourceHelpDialog';
import { LazyArray } from '../common/ui/LazyArray';
import { ThemeColors } from '@audiobook/shared-infra';

@Component
export struct SourceView {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @State allSources: BookSource[] = []; @State filteredSources: BookSource[] = [];
  @State filterKeyword: string = ''; @State showMoreActions: boolean = false;
  @State batchMode: boolean = false; @State selectedUrls: string[] = [];
  @State networkImportUrl: string = ''; @State showImportInput: boolean = false;
  @State checkStatus: string = ''; @State importStatus: string = '';
  @State importDone: number = 0; @State importTotal: number = 0;
  @State importing: boolean = false; @State statusBarInset: number = 36;
  private srcMgr: BookSourceManager = BookSourceManager.getInstance();
  /** 书源列表数据源（698 源规模必须 LazyForEach，见 common/ui/LazyArray） */
  private sourceDs: LazyArray<BookSource> = new LazyArray<BookSource>();
  /** 帮助弹窗（结构化说明，替代原文的一坨纯文本 Alert） */
  private helpDialog: CustomDialogController = new CustomDialogController({
    builder: SourceHelpDialog(),
    autoCancel: true,
    alignment: DialogAlignment.Center,
    customStyle: true,
  });

  onRefresh(): void { this.allSources = this.srcMgr.getAllSources(); this.applyFilter(); }

  async aboutToAppear() {
    this.allSources = this.srcMgr.getAllSources(); this.applyFilter();
    try {
      const mainWin = await window.getLastWindow(getContext(this));
      const area = mainWin.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.statusBarInset = px2vp(area.topRect.height);
    } catch (e) { this.statusBarInset = 36; }
  }

  private applyFilter(): void {
    if (!this.filterKeyword) { this.filteredSources = this.allSources; }
    else { this.filteredSources = this.allSources.filter((s: BookSource) =>
      s.name.toLowerCase().includes(this.filterKeyword.toLowerCase()) ); }
    this.sourceDs.reset(this.filteredSources);
  }

  private refreshSources(): void { this.allSources = this.srcMgr.getAllSources(); this.applyFilter(); }

  private async startFileImport(): Promise<void> {
    await doFileImport(
      (v: boolean): void => { this.importing = v; },
      (st: string): void => { this.importStatus = st; },
      (): void => { this.refreshSources(); },
      BookSourceManager.getInstance(),
      (done: number, total: number): void => { this.importDone = done; this.importTotal = total; },
    );
    this.importDone = 0; this.importTotal = 0;
  }

  private startNetworkImport(): void {
    doNetworkImport(
      this.networkImportUrl,
      (v: boolean): void => { this.importing = v; },
      (s: string): void => { this.importStatus = s; },
      (): void => { this.refreshSources(); },
      this.srcMgr,
    );
  }

  private startScanQRCode(): void {
    scanQRCode(
      (url: string): void => { this.networkImportUrl = url; },
      (v: boolean): void => { this.importing = v; },
      (s: string): void => { this.importStatus = s; },
      (): void => { this.refreshSources(); },
      this.srcMgr,
      getContext(this),
    );
  }

  private doCheckClean(): void {
    this.checkStatus = '正在检测书源，无效书源将被清除...';
    const before = this.srcMgr.getAllSources().length;
    this.srcMgr.checkAllSources((done: number, removed: number, total: number): void => {
      this.checkStatus = `已检测 ${done}/${total}，已删除 ${removed}...`;
    }).then(() => {
      this.allSources = this.srcMgr.getAllSources(); this.applyFilter(); this.checkStatus = '';
      const removed = before - this.allSources.length;
      showAlert('检测清除完成',
        `检测 ${before} 个书源\n可用: ${this.srcMgr.getEnabledCount()} 个\n已清除无效: ${removed} 个\n剩余: ${this.allSources.length} 个`,
        '知道了', () => {});
    }).catch(() => { this.checkStatus = ''; showAlert('检测失败', '请稍后重试', '知道了', () => {}); });
  }

  build() {
    Column() {
      // 搜索栏：统一圆角20高度48
      Row({ space: TOP_BAR_PADDING_H }) {
        TextInput({ placeholder: '搜索书源...', text: this.filterKeyword })
          .layoutWeight(1).height(SEARCH_UNIFORM_HEIGHT)
          .backgroundColor(this.themeColors.bgButton).borderRadius(SEARCH_UNIFORM_RADIUS).fontColor(this.themeColors.textPrimary)
          .placeholderColor(this.themeColors.textHint)
          .onChange((v: string) => { this.filterKeyword = v; this.applyFilter(); })
        Button('⋮', { type: ButtonType.Normal })
          .width(SEARCH_UNIFORM_HEIGHT).height(SEARCH_UNIFORM_HEIGHT).fontSize(ICON_BUTTON_FONT_SIZE)
          .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textSecondary)
          .borderRadius(SEARCH_UNIFORM_RADIUS)
          .onClick(() => { this.showMoreActions = !this.showMoreActions; })
      }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 4, bottom: 4 })

      if (this.showMoreActions && !this.batchMode) {
        // 操作区：三行两列等宽按钮（layoutWeight 均分），8pt 间距、统一 44vp 触控高度与 14 字号。
        // 不再用「宽度不一 + margin(4)」的 Flex 换行，避免按钮长短不一、换行错位。
        // 主操作只有一个（网络导入用 accent），其余保持同一视觉层级。
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            Button('网络导入', { type: ButtonType.Normal }).height(44).fontSize(14).layoutWeight(1)
              .backgroundColor(this.themeColors.accent).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
              .onClick(() => { this.showMoreActions = false; this.networkImportUrl = ''; this.showImportInput = true; })
            Button('文件导入', { type: ButtonType.Normal }).height(44).fontSize(14).layoutWeight(1)
              .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
              .onClick(() => { this.showMoreActions = false; this.startFileImport(); })
          }.width('100%')
          Row({ space: 8 }) {
            Button('二维码导入', { type: ButtonType.Normal }).height(44).fontSize(14).layoutWeight(1)
              .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
              .onClick(() => { this.showMoreActions = false; this.startScanQRCode(); })
            Button('批量编辑', { type: ButtonType.Normal }).height(44).fontSize(14).layoutWeight(1)
              .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
              .onClick(() => { this.showMoreActions = false; this.batchMode = true; this.selectedUrls = []; })
          }.width('100%')
          Row({ space: 8 }) {
            Button('检测清除', { type: ButtonType.Normal }).height(44).fontSize(14).layoutWeight(1)
              .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
              .onClick(() => { this.showMoreActions = false; this.doCheckClean(); })
            Button('帮助', { type: ButtonType.Normal }).height(44).fontSize(14).layoutWeight(1)
              .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textHint).borderRadius(BTN_UNIFORM_RADIUS)
              .onClick(() => { this.showMoreActions = false; this.helpDialog.open(); })
          }.width('100%')
        }
        .width('100%')
        .padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 4, bottom: 8 })
      }

      if (this.showImportInput) {
        Row({ space: TOP_BAR_PADDING_H }) {
          TextInput({ placeholder: '书源URL或合集链接', text: this.networkImportUrl })
            .layoutWeight(1).height(SEARCH_UNIFORM_HEIGHT).fontSize(SEARCH_HINT_FONT_SIZE)
            .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textPrimary).borderRadius(SEARCH_UNIFORM_RADIUS)
            .onChange((v: string) => { this.networkImportUrl = v })
          Button('导入', { type: ButtonType.Normal }).height(BTN_UNIFORM_HEIGHT).fontSize(SEARCH_HINT_FONT_SIZE)
            .backgroundColor(this.themeColors.accent).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
            .onClick(() => { if (this.networkImportUrl) { this.showImportInput = false; this.startNetworkImport(); } })
          Button('取消', { type: ButtonType.Normal }).height(BTN_UNIFORM_HEIGHT).fontSize(SEARCH_HINT_FONT_SIZE)
            .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.textSecondary).borderRadius(BTN_UNIFORM_RADIUS)
            .onClick(() => { this.showImportInput = false; })
        }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, bottom: 4 })
      }

      if (this.checkStatus) {
        Row({ space: 8 }) { LoadingProgress().width(20).height(20).color(this.themeColors.accent)
          Text(this.checkStatus).fontSize(STATUS_MSG_FONT_SIZE).fontColor(this.themeColors.accent)
        }.width('100%').padding(PAGE_PADDING)
      }
      if (this.importStatus) {
        Column({ space: 6 }) {
          Row({ space: 8 }) {
            LoadingProgress().width(18).height(18).color(this.themeColors.accent)
            Text(this.importStatus).fontSize(STATUS_MSG_FONT_SIZE).fontColor(this.themeColors.accent).layoutWeight(1)
            if (this.importTotal > 0) {
              Text(`${this.importDone}/${this.importTotal}`)
                .fontSize(STATUS_MSG_FONT_SIZE).fontColor(this.themeColors.textHint)
            }
          }.width('100%').alignItems(VerticalAlign.Center)
          if (this.importTotal > 0) {
            Progress({ value: this.importDone, total: this.importTotal, type: ProgressType.Linear })
              .width('100%').height(4).color(this.themeColors.accent)
          }
        }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 6, bottom: 6 })
      }

      if (this.batchMode) {
        // 批量操作栏：三个动作等宽（layoutWeight），字号从 10 提到 13，间距统一 8
        Row({ space: 8 }) {
          Text(`已选 ${this.selectedUrls.length} 项`).fontSize(STATUS_MSG_FONT_SIZE).fontColor(this.themeColors.textSecondary).layoutWeight(1.4)
          Button('全选', { type: ButtonType.Normal }).height(BTN_UNIFORM_HEIGHT).fontSize(13).layoutWeight(1)
            .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
            .onClick(() => { const all: string[] = []; for (const s of this.filteredSources) { all.push(s.url); } this.selectedUrls = all; })
          Button('删除', { type: ButtonType.Normal }).height(BTN_UNIFORM_HEIGHT).fontSize(13).layoutWeight(1)
            .backgroundColor(this.themeColors.danger).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
            .onClick(() => { if (this.selectedUrls.length === 0) return; const count = this.selectedUrls.length;
              showAlert('批量删除', `确定删除选中的 ${count} 个书源？`, '删除', () => {
                for (const url of this.selectedUrls) { this.srcMgr.removeSource(url); BookshelfManager.getInstance().removeSourceFromBooks(url); }
                this.allSources = this.srcMgr.getAllSources(); this.applyFilter(); this.batchMode = false; this.selectedUrls = [];
              }, '取消', true); })
          Button('完成', { type: ButtonType.Normal }).height(BTN_UNIFORM_HEIGHT).fontSize(13).layoutWeight(1)
            .backgroundColor(this.themeColors.bgButton).fontColor(this.themeColors.onButton).borderRadius(BTN_UNIFORM_RADIUS)
            .onClick(() => { this.batchMode = false; this.selectedUrls = []; })
        }.width('100%').padding({ left: PAGE_PADDING, right: PAGE_PADDING, top: 4, bottom: 4 })
      }

      if (!this.batchMode) {
        Text(`${this.allSources.length} 个书源 · 已启用 ${this.srcMgr.getEnabledCount()} 个 · 长按删除`)
          .width('100%').fontSize(STATUS_LINE_FONT_SIZE).fontColor(this.themeColors.textSecondary)
          .padding({ left: PAGE_PADDING, top: 4, bottom: 4 })
      }

      if (this.filteredSources.length === 0) {
        Column({ space: 12 }) {
          Text('📥')
            .fontSize(48)
          Text($r('app.string.empty_source_title')).fontSize(EMPTY_STATE_FONT_SIZE).fontColor(this.themeColors.textSecondary)
          Text($r('app.string.empty_source_hint')).fontSize(EMPTY_STATE_SUB_FONT_SIZE).fontColor(this.themeColors.textHint)
          Button('导入书源', { type: ButtonType.Normal })
            .height(BTN_UNIFORM_HEIGHT).fontSize(SEARCH_HINT_FONT_SIZE)
            .backgroundColor(this.themeColors.accent).fontColor(this.themeColors.onButton)
            .borderRadius(BTN_UNIFORM_RADIUS).padding({ left: 32, right: 32 })
            .margin({ top: 8 })
            .onClick(() => { this.showMoreActions = true; })
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        // 书源列表：无色块，极淡分割线分隔
        List() {
          LazyForEach(this.sourceDs, (source: BookSource) => {
            ListItem() {
              Row() {
                if (this.batchMode) {
                  Checkbox().select(this.selectedUrls.indexOf(source.url) >= 0)
                    .onChange((checked: boolean) => {
                      const exists = this.selectedUrls.indexOf(source.url) >= 0;
                      if (checked && !exists) { this.selectedUrls = [...this.selectedUrls, source.url]; }
                      else if (!checked && exists) { this.selectedUrls = this.selectedUrls.filter((u: string) => u !== source.url); }
                    }).margin({ right: 8 })
                }
                Column({ space: 2 }) {
                  Text(source.name).fontSize(SOURCE_NAME_FONT_SIZE)
                    .fontColor(source.available ? this.themeColors.textPrimary : this.themeColors.textHint)
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (!source.available) {
                    Text($r('app.string.source_invalid')).fontSize(TAG_SMALL_FONT_SIZE).fontColor(this.themeColors.danger)
                  }
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)

                if (!this.batchMode) {
                  Toggle({ type: ToggleType.Switch, isOn: source.enabled })
                    .onChange((on: boolean) => { this.srcMgr.toggleSource(source.url); this.allSources = this.srcMgr.getAllSources(); this.applyFilter(); })
                    .margin({ right: 0 })
                }
              }
              .width('100%').height(52).padding({ left: PAGE_PADDING, right: PAGE_PADDING })
              .gesture(LongPressGesture().onAction(() => {
                if (!this.batchMode) {
                  showAlert('删除书源', `确定删除「${source.name}」？`, '删除', () => {
                    this.srcMgr.removeSource(source.url); BookshelfManager.getInstance().removeSourceFromBooks(source.url);
                    this.allSources = this.srcMgr.getAllSources(); this.applyFilter();
                  }, '取消', true);
                }
              }))
            }
          })
        }
        .width('100%').layoutWeight(1)
        .cachedCount(10)
        .divider({ strokeWidth: 1, color: this.themeColors.divider, startMargin: PAGE_PADDING, endMargin: PAGE_PADDING })
      }
    }
    .width('100%').height('100%').backgroundColor(this.themeColors.bgMain)
  }
}
