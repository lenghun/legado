import { BookSourceManager, BookSource } from '../common/BookSourceManager';
import { BookshelfManager } from '../common/BookshelfManager';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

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
  private srcMgr: BookSourceManager = BookSourceManager.getInstance();

  onRefresh(): void {
    this.allSources = this.srcMgr.getAllSources();
    this.applyFilter();
  }

  aboutToAppear() {
    this.allSources = this.srcMgr.getAllSources();
    this.applyFilter();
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
      // Search bar — filter existing sources + search button
      Row({ space: 8 }) {
        TextInput({ placeholder: '搜索书源...', text: this.filterKeyword })
          .layoutWeight(1)
          .backgroundColor('#1E1E1E').borderRadius(8).fontColor('#e0e0e0')
          .onChange((v: string) => {
            this.filterKeyword = v;
            this.applyFilter();
          })
        Button('搜索', { type: ButtonType.Normal })
          .width(60).height(40)
          .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
          .onClick(() => { this.applyFilter(); })
        Button('⋮', { type: ButtonType.Normal })
          .width(36).height(40).fontSize(18)
          .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
          .onClick(() => { this.showMoreActions = !this.showMoreActions; })
      }
      .width('100%').padding(8)

      // More actions — wrap to multiple rows if needed
      if (this.showMoreActions && !this.batchMode) {
        Flex({ wrap: FlexWrap.Wrap }) {
          Button('网络导入', { type: ButtonType.Normal })
            .height(32).margin(4)
            .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
            .onClick(() => {
              this.showMoreActions = false;
              this.networkImportUrl = '';
              this.showImportInput = true;
            })
          Button('二维码导入', { type: ButtonType.Normal })
            .height(32).margin(4)
            .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
            .onClick(() => {
              this.showMoreActions = false;
              this.scanQRCode();
            })
          Button('连接检测', { type: ButtonType.Normal })
            .height(32).margin(4)
            .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
            .onClick(() => {
              this.showMoreActions = false;
              this.checkStatus = '正在检验书源，完成后通知您...';
              this.srcMgr.checkAllSources().then(() => {
                this.allSources = this.srcMgr.getAllSources();
                this.applyFilter();
                this.checkStatus = '';
                AlertDialog.show({
                  title: '检测完成',
                  message: `共 ${this.allSources.length} 个书源\n可用: ${this.srcMgr.getEnabledCount()} 个\n不可用: ${this.allSources.length - this.srcMgr.getEnabledCount()} 个`,
                  primaryButton: { value: '知道了', action: () => {} },
                  secondaryButton: { value: '', action: () => {} }
                });
              }).catch(() => {
                this.checkStatus = '';
                AlertDialog.show({
                  title: '检测失败', message: '请稍后重试',
                  primaryButton: { value: '知道了', action: () => {} },
                  secondaryButton: { value: '', action: () => {} }
                });
              });
            })
          Button('批量编辑', { type: ButtonType.Normal })
            .height(32).margin(4)
            .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
            .onClick(() => {
              this.showMoreActions = false;
              this.batchMode = true;
              this.selectedUrls = [];
            })
          Button('帮助 ⓘ', { type: ButtonType.Normal })
            .height(32).margin(4)
            .backgroundColor('#1E1E1E').fontColor('#888').borderRadius(8)
            .onClick(() => {
              this.showMoreActions = false;
              AlertDialog.show({
                title: '书源管理说明',
                message: '• 搜索框：过滤当前已有书源\n\n• 网络导入：从URL导入书源\n• 二维码导入：扫码导入\n• 连接检测：检测书源可用性\n• 批量编辑：勾选删除\n\n• 开关：启用/禁用书源\n• 长按书源：删除单个',
                primaryButton: { value: '知道了', action: () => {} },
                secondaryButton: { value: '', action: () => {} }
              });
            })
        }
        .width('100%').padding({ left: 4, right: 4, bottom: 4 })
      }

      // Inline URL import input
      if (this.showImportInput) {
        Row({ space: 8 }) {
          TextInput({ placeholder: '书源URL或合集链接', text: this.networkImportUrl })
            .layoutWeight(1).height(36).fontSize(13)
            .backgroundColor('#1E1E1E').fontColor('#ffffff')
            .onChange((v: string) => { this.networkImportUrl = v })
          Button('导入', { type: ButtonType.Normal })
            .height(36).fontSize(13)
            .backgroundColor('#64b5f6').fontColor('#000000').borderRadius(8)
            .onClick(() => {
              if (this.networkImportUrl) {
                this.showImportInput = false;
                this.doNetworkImport();
              }
            })
          Button('取消', { type: ButtonType.Normal })
            .height(36).fontSize(13)
            .backgroundColor('#1E1E1E').fontColor('#888').borderRadius(8)
            .onClick(() => { this.showImportInput = false; })
        }
        .width('100%').padding({ left: 12, right: 12, bottom: 8 })
      }

      // Check status indicator
      if (this.checkStatus) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color('#64b5f6')
          Text(this.checkStatus).fontSize(13).fontColor('#64b5f6')
        }
        .width('100%').padding(12)
      }

      // Import status indicator
      if (this.importStatus) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color('#64b5f6')
          Text(this.importStatus).fontSize(13).fontColor('#64b5f6')
        }
        .width('100%').padding(12)
      }

      // Batch edit bar
      if (this.batchMode) {
        Row({ space: 8 }) {
          Text(`已选 ${this.selectedUrls.length} 项`)
            .fontSize(13).fontColor('#888').layoutWeight(1)
          Button('全选', { type: ButtonType.Normal })
            .height(28).fontSize(12)
            .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
            .onClick(() => {
              const all: string[] = [];
              for (const s of this.filteredSources) { all.push(s.url); }
              this.selectedUrls = all;
            })
          Button('删除', { type: ButtonType.Normal })
            .height(28).fontSize(12)
            .backgroundColor('#ef5350').fontColor('#ffffff').borderRadius(8)
            .onClick(() => {
              if (this.selectedUrls.length === 0) return;
              const count = this.selectedUrls.length;
              AlertDialog.show({
                title: '批量删除',
                message: `确定删除选中的 ${count} 个书源？`,
                primaryButton: {
                  value: '删除', fontColor: '#ef5350',
                  action: () => {
                    for (const url of this.selectedUrls) {
                      this.srcMgr.removeSource(url);
                      BookshelfManager.getInstance().removeSourceFromBooks(url);
                    }
                    this.allSources = this.srcMgr.getAllSources();
                    this.applyFilter();
                    this.batchMode = false;
                    this.selectedUrls = [];
                  }
                },
                secondaryButton: { value: '取消', action: () => {} }
              });
            })
          Button('完成', { type: ButtonType.Normal })
            .height(28).fontSize(12)
            .backgroundColor('#1E1E1E').fontColor('#ffffff').borderRadius(8)
            .onClick(() => {
              this.batchMode = false;
              this.selectedUrls = [];
            })
        }
        .width('100%').padding({ left: 8, right: 8, top: 4, bottom: 4 })
      }

      // Status line
      if (!this.batchMode) {
        Text(`${this.allSources.length}个书源 · ${this.srcMgr.getEnabledCount()}个可用 · 长按删除`)
          .width('100%').fontSize(12).fontColor('#888')
          .padding({ left: 12, top: 4, bottom: 4 })
      }

      // Source list
      if (this.filteredSources.length === 0) {
        Column() {
          Text('暂无书源').fontSize(15).fontColor('#666')
          Text('点击右上角 ⋮ 导入书源').fontSize(13).fontColor('#555').margin({ top: 4 })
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
                      if (checked) {
                        this.selectedUrls = [...this.selectedUrls, source.url];
                      } else {
                        this.selectedUrls = this.selectedUrls.filter((u: string) => u !== source.url);
                      }
                    })
                    .margin({ right: 8 })
                } else {
                  Text(source.available ? '●' : '○')
                    .fontSize(10).fontColor(source.available ? '#888' : '#555').width(12)
                }
                Text(source.name)
                  .fontSize(15).fontColor('#e0e0e0').layoutWeight(1).maxLines(1)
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
              .backgroundColor('#121212')
              .gesture(
                LongPressGesture().onAction(() => {
                  if (!this.batchMode) {
                    AlertDialog.show({
                      title: '删除书源',
                      message: `确定删除「${source.name}」？`,
                      primaryButton: {
                        value: '删除', fontColor: '#ef5350',
                        action: () => {
                          this.srcMgr.removeSource(source.url);
                          BookshelfManager.getInstance().removeSourceFromBooks(source.url);
                          this.allSources = this.srcMgr.getAllSources();
                          this.applyFilter();
                        }
                      },
                      secondaryButton: { value: '取消', action: () => {} }
                    });
                  }
                })
              )
            }
          })
        }
        .width('100%').layoutWeight(1)
        .divider({ strokeWidth: 0.5, color: '#1A1A1A', startMargin: 12, endMargin: 12 })
      }
    }
    .width('100%').height('100%')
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
      const imported = await this.srcMgr.importFromUrl(this.networkImportUrl);
      this.allSources = this.srcMgr.getAllSources();
      this.applyFilter();
      this.importing = false;
      if (imported.length > 0) {
        this.importStatus = `正在校验 ${imported.length} 个书源...`;
        this.srcMgr.checkAllSources().then(() => {
          this.allSources = this.srcMgr.getAllSources();
          this.applyFilter();
          this.importStatus = '';
          AlertDialog.show({
            title: '导入成功',
            message: `已导入 ${imported.length} 个书源\n可用: ${this.srcMgr.getEnabledCount()} 个\n不可用: ${imported.length - this.srcMgr.getEnabledCount()} 个`,
            primaryButton: { value: '知道了', action: () => {} },
            secondaryButton: { value: '', action: () => {} }
          });
        });
      } else {
        this.importStatus = '';
        AlertDialog.show({
          title: '导入失败',
          message: '请检查URL是否正确',
          primaryButton: { value: '知道了', action: () => {} },
          secondaryButton: { value: '', action: () => {} }
        });
      }
    } catch (e) {
      this.importing = false;
      this.importStatus = '';
      AlertDialog.show({
        title: '导入失败',
        message: (e as Error).message,
        primaryButton: { value: '知道了', action: () => {} },
        secondaryButton: { value: '', action: () => {} }
      });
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
        AlertDialog.show({
          title: '扫描结果', message: '未识别到内容',
          primaryButton: { value: '知道了', action: () => {} },
          secondaryButton: { value: '', action: () => {} }
        });
        return;
      }
      this.networkImportUrl = url;
      this.doNetworkImport();
    } catch (e) {
      hilog.error(0x9901, TAG, 'scanQRCode failed: %s', (e as Error).message);
      AlertDialog.show({
        title: '扫描失败',
        message: (e as Error).message,
        primaryButton: { value: '知道了', action: () => {} },
        secondaryButton: { value: '', action: () => {} }
      });
    }
  }
}
