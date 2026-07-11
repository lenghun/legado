import { BookSourceManager, BookSource } from '../common/BookSourceManager';
import { BookshelfManager } from '../common/BookshelfManager';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'SourceView';

@Component
export struct SourceView {
  @Prop @Watch('onRefresh') refreshTrigger: number = 0;
  @State allSources: BookSource[] = [];
  @State importUrl: string = '';
  @State statusMsg: string = '';
  private srcMgr: BookSourceManager = BookSourceManager.getInstance();

  onRefresh(): void {
    this.allSources = this.srcMgr.getAllSources();
  }

  build() {
    Column() {
      // Import bar — top
      Row({ space: 8 }) {
        TextInput({ placeholder: '书源URL 或 合集链接', text: this.importUrl })
          .layoutWeight(1)
          .backgroundColor('#2a2a2a').borderRadius(8).fontColor('#e0e0e0')
          .onChange((v: string) => { this.importUrl = v; })
        Button('导入', { type: ButtonType.Normal })
          .width(70).height(40)
          .backgroundColor('#2a2a2a').fontColor('#ffffff').borderRadius(8)
          .onClick(() => { this.doImport(); })
          .gesture(
            LongPressGesture().onAction(() => {
              AlertDialog.show({
                title: '导入说明',
                message: '粘贴 Legado 书源 JSON 链接或合集链接。\n支持单个书源和批量合集导入。\n导入后自动检测可用性。',
                primaryButton: { value: '知道了', action: () => {} },
                secondaryButton: { value: '', action: () => {} }
              });
            })
          )
        Button('⋮', { type: ButtonType.Normal })
          .width(36).height(40).fontSize(18)
          .backgroundColor('#2a2a2a').fontColor('#ffffff').borderRadius(8)
          .onClick(() => {
            AlertDialog.show({
              title: '更多操作',
              message: '选择要执行的操作',
              primaryButton: {
                value: '检测书源',
                action: () => {
                  this.statusMsg = '正在检测书源...';
                  this.srcMgr.checkAllSources().then(() => {
                    this.allSources = this.srcMgr.getAllSources();
                    this.statusMsg = `检测完成，${this.srcMgr.getEnabledCount()} 个可用`;
                  });
                }
              },
              secondaryButton: { value: '取消', action: () => {} }
            });
          })
      }
      .width('100%').padding(8)

      // Stats
      Row() {
        Text(`书源 (${this.allSources.length}个，${this.srcMgr.getEnabledCount()}个可用)`)
          .fontSize(13).fontColor('#888').layoutWeight(1)
      }
      .width('100%').padding({ left: 12, right: 12, bottom: 4 })

      if (this.statusMsg) {
        Text(this.statusMsg)
          .width('100%').fontSize(13).fontColor('#888')
          .padding({ left: 12, bottom: 4 })
      }

      // Source list
      if (this.allSources.length === 0) {
        Column({ space: 8 }) {
          Text('📋').fontSize(48)
          Text('暂无书源，请在上方导入').fontSize(14).fontColor('#666')
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        List({ space: 1 }) {
          ForEach(this.allSources, (source: BookSource) => {
            ListItem() {
              Row() {
                Text(source.available ? '●' : '○')
                  .fontSize(12).fontColor(source.available ? '#64b5f6' : '#555').width(16)
                Text(source.name)
                  .fontSize(15).fontColor('#e0e0e0').layoutWeight(1).maxLines(1)
                Toggle({ type: ToggleType.Switch, isOn: source.enabled })
                  .onChange((on: boolean) => {
                    this.srcMgr.toggleSource(source.url);
                    this.allSources = this.srcMgr.getAllSources();
                  })
                Button('删除', { type: ButtonType.Normal })
                  .fontSize(13).height(28).margin({ left: 8 })
                  .backgroundColor('#ef5350').fontColor('#e0e0e0').borderRadius(8)
                  .onClick(() => {
                    AlertDialog.show({
                      title: '删除书源',
                      message: `确定删除「${source.name}」？`,
                      primaryButton: {
                        value: '删除', fontColor: '#ef5350',
                        action: () => {
                          this.srcMgr.removeSource(source.url);
                          BookshelfManager.getInstance().removeSourceFromBooks(source.url);
                          this.allSources = this.srcMgr.getAllSources();
                          this.statusMsg = `已删除「${source.name}」`;
                        }
                      },
                      secondaryButton: { value: '取消', action: () => {} }
                    });
                  })
              }
              .width('100%').padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .backgroundColor('#1e1e1e')
            }
          })
        }
        .width('100%').layoutWeight(1)
        .divider({ strokeWidth: 0.5, color: '#333', startMargin: 12, endMargin: 12 })
      }
    }
    .width('100%').height('100%')
  }

  private async doImport(): Promise<void> {
    if (!this.importUrl) return;
    this.statusMsg = '正在导入书源...';
    try {
      const imported = await this.srcMgr.importFromUrl(this.importUrl);
      this.allSources = this.srcMgr.getAllSources();
      if (imported.length > 0) {
        this.statusMsg = `已导入 ${imported.length} 个，正在检测...`;
        this.srcMgr.checkAllSources().then(() => {
          this.allSources = this.srcMgr.getAllSources();
          this.statusMsg = `${imported.length} 个已导入，${this.srcMgr.getEnabledCount()} 个可用`;
        });
        this.importUrl = '';
      } else {
        this.statusMsg = '导入失败，请检查URL';
      }
    } catch (e) {
      this.statusMsg = '导入失败: ' + (e as Error).message;
    }
  }
}
