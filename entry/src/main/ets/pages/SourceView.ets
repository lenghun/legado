import { window } from '@kit.ArkUI';
import { showAlert } from '../common/AlertDialogHelper';
import { BookSourceManager, BookSource } from '../common/BookSourceManager';
import { BookshelfManager } from '../common/BookshelfManager';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BUTTON_RADIUS, TOP_BAR_PADDING_H, TOP_BAR_BUTTON_HEIGHT, MORE_BUTTON_WIDTH,
  SMALL_BUTTON_HEIGHT, EMPTY_STATE_FONT_SIZE, EMPTY_STATE_SUB_FONT_SIZE,
  STATUS_LINE_FONT_SIZE, TEXT_ON_BUTTON } from '../common/StyleSpec';

const TAG = 'SourceView';

@Component
export struct SourceView {
  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @State allSources: BookSource[] = [];
  @State filteredSources: BookSource[] = [];
  @State filterKeyword: string = '';
  @State showMoreActions: boolean = false;
  @State batchMode: boolean = false;
  @State selectedUrls: string[] = [];
  @State networkImportUrl: string = '';
  @State showImportInput: boolean = false;
  @State checkStatus: string = '';
  @State statusBarInset: number = 36;
  private srcMgr: BookSourceManager = BookSourceManager.getInstance();

  onRefresh(): void {
    this.allSources = this.srcMgr.getAllSources();
    this.applyFilter();
  }

  async aboutToAppear() {
    this.allSources = this.srcMgr.getAllSources();
    this.applyFilter();
    try {
      const mainWin = await window.getLastWindow(getContext(this));
      const area = mainWin.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.statusBarInset = px2vp(area.topRect.height);
    } catch (e) {
      this.statusBarInset = 36;
    }
  }

  private applyFilter(): void {
    if (!this.filterKeyword) {
      this.filteredSources = this.allSources;
    } else {
      this.filteredSources = this.allSources.filter((s: BookSource) =>
        s.name.toLowerCase().includes(this.filterKeyword.toLowerCase())
      );
    }
  }

  build() {
    Column() {
      // Search bar — filter existing sources
      Row({ space: TOP_BAR_PADDING_H }) {
        TextInput({ placeholder: '搜索书源...', text: this.filterKeyword })
          .layoutWeight(1)
          .backgroundColor($r('app.color.bg_button')).borderRadius(BUTTON_RADIUS).fontColor($r('app.color.text_primary'))
          .onChange((v: string) => {
            this.filterKeyword = v;
            this.applyFilter();
          })
        Button('⋮', { type: ButtonType.Normal })
          .width(MORE_BUTTON_WIDTH).height(TOP_BAR_BUTTON_HEIGHT).fontSize(18)
          .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
          .onClick(() => { this.showMoreActions = !this.showMoreActions; })
      }
      .width('100%').padding(TOP_BAR_PADDING_H)

      // More actions — wrap to multiple rows if needed
      if (this.showMoreActions && !this.batchMode) {
        Flex({ wrap: FlexWrap.Wrap }) {
          Button('网络导入', { type: ButtonType.Normal })
            .height(SMALL_BUTTON_HEIGHT).margin(4)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
            .onClick(() => {
              this.showMoreActions = false;
              this.networkImportUrl = '';
              this.showImportInput = true;
            })
          Button('二维码导入', { type: ButtonType.Normal })
            .height(SMALL_BUTTON_HEIGHT).margin(4)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
            .onClick(() => {
              this.showMoreActions = false;
              this.scanQRCode();
            })
          Button('检测清除', { type: ButtonType.Normal })
            .height(SMALL_BUTTON_HEIGHT).margin(4)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
            .onClick(() => {
              this.showMoreActions = false;
              this.checkStatus = '正在检测书源，无效书源将被清除...';
              this.srcMgr.checkAllSources().then(() => {
                const before = this.allSources.length;
                // 删除不可用的书源
                const unavailable = this.allSources.filter((s: BookSource) => !s.available);
                for (const s of unavailable) {
                  this.srcMgr.removeSource(s.url);
                }
                this.allSources = this.srcMgr.getAllSources();
                this.applyFilter();
                this.checkStatus = '';
                const removed = before - this.allSources.length;
                showAlert('检测清除完成',
                  `检测 ${before} 个书源\n可用: ${this.srcMgr.getEnabledCount()} 个\n已清除无效: ${removed} 个\n剩余: ${this.allSources.length} 个`,
                  '知道了', () => {});
              }).catch(() => {
                this.checkStatus = '';
                showAlert('检测失败', '请稍后重试', '知道了', () => {});
              });
            })
          Button('批量编辑', { type: ButtonType.Normal })
            .height(SMALL_BUTTON_HEIGHT).margin(4)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
            .onClick(() => {
              this.showMoreActions = false;
              this.batchMode = true;
              this.selectedUrls = [];
            })
          Button('帮助 ⓘ', { type: ButtonType.Normal })
            .height(SMALL_BUTTON_HEIGHT).margin(4)
            .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_secondary')).borderRadius(BUTTON_RADIUS)
            .onClick(() => {
              this.showMoreActions = false;
              showAlert('书源管理说明',
                '本应用支持开源书源格式，可导入第三方书源脚本（JSON 格式）。\n\n' +
                '导入方式：\n' +
                '• 网络导入：粘贴书源 JSON 链接\n' +
                '• 二维码导入：扫描书源二维码\n\n' +
                '功能说明：\n' +
                '• 搜索框：实时过滤已有书源\n' +
                '• 检测清除：检测并删除无效书源\n' +
                '• 开关：启用/禁用书源\n' +
                '• 长按书源：删除单个\n' +
                '• 批量编辑：勾选删除',
                '知道了', () => {});
            })
        }
        .width('100%').padding({ left: 4, right: 4, bottom: 4 })
      }

      // Inline URL import input
      if (this.showImportInput) {
        Row({ space: TOP_BAR_PADDING_H }) {
          TextInput({ placeholder: '书源URL或合集链接', text: this.networkImportUrl })
            .layoutWeight(1).height(36).fontSize(13)
            .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_primary')).borderRadius(BUTTON_RADIUS)
            .onChange((v: string) => { this.networkImportUrl = v })
          Button('导入', { type: ButtonType.Normal })
            .height(36).fontSize(13)
            .backgroundColor($r('app.color.accent_blue')).fontColor($r('app.color.bg_main')).borderRadius(BUTTON_RADIUS)
            .onClick(() => {
              if (this.networkImportUrl) {
                this.showImportInput = false;
                this.doNetworkImport();
              }
            })
          Button('取消', { type: ButtonType.Normal })
            .height(36).fontSize(13)
            .backgroundColor($r('app.color.bg_button')).fontColor($r('app.color.text_secondary')).borderRadius(BUTTON_RADIUS)
            .onClick(() => { this.showImportInput = false; })
        }
        .width('100%').padding({ left: 12, right: 12, bottom: 8 })
      }

      // Check status indicator
      if (this.checkStatus) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color($r('app.color.accent_blue'))
          Text(this.checkStatus).fontSize(13).fontColor($r('app.color.accent_blue'))
        }
        .width('100%').padding(12)
      }

      // Import status indicator
      if (this.importStatus) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color($r('app.color.accent_blue'))
          Text(this.importStatus).fontSize(13).fontColor($r('app.color.accent_blue'))
        }
        .width('100%').padding(12)
      }

      // Batch edit bar
      if (this.batchMode) {
        Row({ space: TOP_BAR_PADDING_H }) {
          Text(`已选 ${this.selectedUrls.length} 项`)
            .fontSize(13).fontColor($r('app.color.text_secondary')).layoutWeight(1)
          Button('全选', { type: ButtonType.Normal })
            .height(SMALL_BUTTON_HEIGHT).fontSize(12)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
            .onClick(() => {
              const all: string[] = [];
              for (const s of this.filteredSources) { all.push(s.url); }
              this.selectedUrls = all;
            })
          Button('删除', { type: ButtonType.Normal })
            .height(SMALL_BUTTON_HEIGHT).fontSize(12)
            .backgroundColor($r('app.color.danger_red')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
            .onClick(() => {
              if (this.selectedUrls.length === 0) return;
              const count = this.selectedUrls.length;
              showAlert('批量删除', `确定删除选中的 ${count} 个书源？`, '删除', () => {
                for (const url of this.selectedUrls) {
                  this.srcMgr.removeSource(url);
                  BookshelfManager.getInstance().removeSourceFromBooks(url);
                }
                this.allSources = this.srcMgr.getAllSources();
                this.applyFilter();
                this.batchMode = false;
                this.selectedUrls = [];
              }, '取消', true);
            })
          Button('完成', { type: ButtonType.Normal })
            .height(SMALL_BUTTON_HEIGHT).fontSize(12)
            .backgroundColor($r('app.color.bg_button')).fontColor(TEXT_ON_BUTTON).borderRadius(BUTTON_RADIUS)
            .onClick(() => {
              this.batchMode = false;
              this.selectedUrls = [];
            })
        }
        .width('100%').padding({ left: TOP_BAR_PADDING_H, right: TOP_BAR_PADDING_H, top: 4, bottom: 4 })
      }

      // Status line
      if (!this.batchMode) {
        Text(`${this.allSources.length}个书源 · ${this.srcMgr.getEnabledCount()}个可用 · 长按删除`)
          .width('100%').fontSize(STATUS_LINE_FONT_SIZE).fontColor($r('app.color.text_secondary'))
          .padding({ left: 12, top: 4, bottom: 4 })
      }

      // Source list
      if (this.filteredSources.length === 0) {
        Column() {
          Text('暂无书源').fontSize(EMPTY_STATE_FONT_SIZE).fontColor($r('app.color.text_hint'))
          Text('点击右上角 ⋮ 导入书源').fontSize(EMPTY_STATE_SUB_FONT_SIZE).fontColor($r('app.color.text_hint')).margin({ top: 4 })
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        List({ space: 1 }) {
          ForEach(this.filteredSources, (source: BookSource) => {
            ListItem() {
              Row() {
                if (this.batchMode) {
                  Checkbox()
                    .select(this.selectedUrls.indexOf(source.url) >= 0)
                    .onChange((checked: boolean) => {
                      const exists = this.selectedUrls.indexOf(source.url) >= 0;
                      if (checked && !exists) {
                        this.selectedUrls = [...this.selectedUrls, source.url];
                      } else if (!checked && exists) {
                        this.selectedUrls = this.selectedUrls.filter((u: string) => u !== source.url);
                      }
                    })
                    .margin({ right: 8 })
                } else {
                  Text(source.available ? '●' : '○')
                    .fontSize(10).fontColor(source.available ? $r('app.color.text_secondary') : $r('app.color.text_hint')).width(12)
                }
                Text(source.name)
                  .fontSize(16).fontColor($r('app.color.text_primary')).layoutWeight(1).maxLines(1)
                if (!this.batchMode) {
                  Toggle({ type: ToggleType.Switch, isOn: source.enabled })
                    .onChange((on: boolean) => {
                      this.srcMgr.toggleSource(source.url);
                      this.allSources = this.srcMgr.getAllSources();
                      this.applyFilter();
                    })
                }
              }
              .width('100%').padding({ left: 12, right: 12, top: 14, bottom: 14 })
              .backgroundColor($r('app.color.bg_card'))
              .gesture(
                LongPressGesture().onAction(() => {
                  if (!this.batchMode) {
                    showAlert('删除书源', `确定删除「${source.name}」？`, '删除', () => {
                      this.srcMgr.removeSource(source.url);
                      BookshelfManager.getInstance().removeSourceFromBooks(source.url);
                      this.allSources = this.srcMgr.getAllSources();
                      this.applyFilter();
                    }, '取消', true);
                  }
                })
              )
            }
          })
        }
        .width('100%').layoutWeight(1)
        .divider({ strokeWidth: 0.5, color: $r('app.color.divider'), startMargin: 12, endMargin: 12 })
      }
    }
    .width('100%').height('100%').backgroundColor($r('app.color.bg_main'))
  }

  @State importStatus: string = '';
  @State importing: boolean = false;

  private async doNetworkImport(): Promise<void> {
    if (!this.networkImportUrl) return;
    this.importing = true;
    this.importStatus = '正在获取合集...';
    try {
      this.srcMgr.onImportProgress((current: number, total: number) => {
        this.importStatus = `导入中 ${current}/${total}`;
      });
      const result = await this.srcMgr.importFromUrl(this.networkImportUrl);
      this.allSources = this.srcMgr.getAllSources();
      this.applyFilter();
      this.importing = false;
      if (result.sources.length > 0) {
        this.importStatus = `正在校验 ${result.sources.length} 个书源...`;
        this.srcMgr.checkAllSources().then(() => {
          this.allSources = this.srcMgr.getAllSources();
          this.applyFilter();
          this.importStatus = '';
          const availableCount = result.sources.filter((s: BookSource) => s.available).length;
          const unavailableCount = result.sources.length - availableCount;
          showAlert('导入成功', `已导入 ${result.sources.length} 个书源\n可用: ${availableCount} 个\n不可用: ${unavailableCount} 个`, '知道了', () => {});
        }).catch((e: Error) => {
          this.importStatus = '';
          showAlert('导入失败', '部分书源检测出错: ' + e.message, '知道了', () => {});
        });
      } else {
        this.importStatus = '';
        showAlert('导入失败', result.error || '未知错误，请检查URL是否正确', '知道了', () => {});
      }
    } catch (e) {
      this.importing = false;
      this.importStatus = '';
      showAlert('导入失败', (e as Error).message, '知道了', () => {});
    }
  }

  private async scanQRCode(): Promise<void> {
    try {
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.ALL],
        enableMultiMode: false,
        enableAlbum: true,
      };
      const result = await scanBarcode.startScanForResult(getContext(this), options);
      const url = result.originalValue;
      if (!url) {
        showAlert('扫描结果', '未识别到内容', '知道了', () => {});
        return;
      }
      this.networkImportUrl = url;
      this.doNetworkImport();
    } catch (e) {
      hilog.error(0x9901, TAG, 'scanQRCode failed: %s', (e as Error).message);
      showAlert('扫描失败', (e as Error).message, '知道了', () => {});
    }
  }
}
