import { webview } from '@kit.ArkWeb';
import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BookSourceEngine, BookItem, BookSource } from '../common/BookSourceEngine';
import { BookSourceManager } from '../common/BookSourceManager';
import { TTSManager } from '../common/TTSManager';
import { Storage } from '../common/Storage';
import { BookshelfManager, BookshelfItem } from '../common/BookshelfManager';
import { ContentCache } from '../common/ContentCache';
import { AVSessionManager } from '../common/AVSessionManager';
import { SelfTest } from '../common/SelfTest';
import { hilog } from '@kit.PerformanceAnalysisKit';


const TAG = 'SearchPage';

interface SourceInfo {
  code: string;
  name: string;
}

interface RecSource {
  name: string;
  url: string;
}

@Entry
@Component
struct SearchPage {
  @State keyword: string = '';
  @State results: BookItem[] = [];
  @State searching: boolean = false;
  @State sources: BookSource[] = [];
  @State allSources: BookSource[] = [];
  @State bookshelf: BookshelfItem[] = [];
  @State importUrl: string = '';
  @State showSourcePanel: boolean = false;
  @State statusMsg: string = '请导入书源后搜索';
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private srcMgr: BookSourceManager = BookSourceManager.getInstance();
  private tts: TTSManager = TTSManager.getInstance();
  private webController: webview.WebviewController = new webview.WebviewController();
  private resultSourceMap: Map<string, SourceInfo> = new Map();
  private recommendedSources: RecSource[] = [];

  async aboutToAppear() {
    // Initialize storage
    const ctx = getContext(this) as common.UIAbilityContext;
    await Storage.getInstance().init(ctx);

    // Init AVSession for lock-screen + background controls
    AVSessionManager.getInstance().init(ctx).catch((e: Error) => {
      hilog.error(0x9901, TAG, 'AVSession init failed: %s', e.message);
    });

    // Load persisted sources, bookshelf, and cache
    this.srcMgr.load();
    BookshelfManager.getInstance().load();
    ContentCache.getInstance().load();
    this.refreshSources();
    this.refreshBookshelf();

    // Auto-check source availability (3s timeout each, parallel)
    if (this.srcMgr.getAllSources().length > 0) {
      this.statusMsg = '正在校验书源...';
      this.srcMgr.checkAllSources().then(() => {
        this.refreshSources();
        this.statusMsg = `已加载 ${this.sources.length} 个可用书源`;
      });
    }

    // Init TTS
    this.tts.init().then(() => {
      hilog.info(0x9901, TAG, 'TTS ready');
    }).catch((e: Error) => {
      hilog.error(0x9901, TAG, 'TTS init failed: %s', e.message);
    });

    if (this.sources.length > 0) {
      this.statusMsg = `已加载 ${this.sources.length} 个书源`;
    }
  }

  private refreshSources(): void {
    this.sources = this.srcMgr.getSources();
    this.allSources = this.srcMgr.getAllSources();
  }

  private isSourceImported(url: string): boolean {
    return this.allSources.some(s => s.url === url);
  }

  private async importRecommended(src: RecSource): Promise<void> {
    if (this.isSourceImported(src.url)) return;
    this.importUrl = src.url;
    await this.doImport();
  }

  private refreshBookshelf() {
    this.bookshelf = BookshelfManager.getInstance().getBookshelf();
  }

  build() {
    Column() {
      Web({ src: $rawfile('bridge.html'), controller: this.webController })
        .width('1px')
        .height('1px')
        .onControllerAttached(() => {
          this.engine.setController(this.webController);
        })
        .onPageEnd(() => {
          hilog.info(0x9901, TAG, 'Bridge page loaded');
        })
        .onUrlLoadIntercept((e) => {
          if (!e) { return false; }
          const url: string = typeof e.data === 'string' ? e.data : '';
          if (url.startsWith('bridge://')) {
            return this.engine.handleUrl(url);
          }
          return false;
        })

      // Search bar
      Row({ space: 8 }) {
        TextInput({ placeholder: '搜索小说...', text: this.keyword })
          .width('60%')
          .onChange((v: string) => { this.keyword = v; })
          .onSubmit(() => { this.doSearch(); })
        Button('搜索')
          .width('20%')
          .enabled(!this.searching && this.sources.length > 0)
          .onClick(() => { this.doSearch(); })
        Button('书源')
          .width('20%')
          .onClick(() => { this.showSourcePanel = !this.showSourcePanel; })
      }
      .width('100%')
      .padding(8)

      // Source management panel
      if (this.showSourcePanel) {
        Column() {
          Row() {
            Text(`书源管理 (${this.allSources.length}个，${this.srcMgr.getEnabledCount()}个可用)`)
              .fontSize(13).fontColor('#888').layoutWeight(1)
            Button('校验')
              .fontSize(11).height(26)
              .fontColor('#64b5f6')
              .onClick(() => {
                this.statusMsg = '正在校验书源...';
                this.srcMgr.checkAllSources().then(() => {
                  this.refreshSources();
                  this.statusMsg = `校验完成，${this.sources.length} 个可用`;
                });
              })
            Button('自测')
              .fontSize(11).height(26).margin({ left: 4 })
              .fontColor('#64b5f6')
              .onClick(() => {
                this.statusMsg = '正在运行自测...';
                SelfTest.run().then((results) => {
                  const passed = results.filter(r => r.passed).length;
                  const failed = results.filter(r => !r.passed).length;
                  this.statusMsg = `自测: ${passed}通过 ${failed}失败`;
                  if (failed > 0) {
                    results.filter(r => !r.passed).forEach(r => {
                      hilog.error(0x9901, TAG, 'TEST FAIL: %s - %s', r.name, r.message);
                    });
                  }
                });
              })
          }
          .width('100%').padding({ left: 12, bottom: 4 })

          if (this.allSources.length === 0) {
            Text('暂无书源，请在下方导入')
              .fontSize(12).fontColor('#888')
              .width('100%').padding(12)
          } else {
            List({ space: 1 }) {
              ForEach(this.allSources, (source: BookSource) => {
                ListItem() {
                  Row() {
                    Text(source.name)
                      .fontSize(14).layoutWeight(1).maxLines(1)
                    Toggle({ type: ToggleType.Switch, isOn: source.enabled })
                      .onChange((on: boolean) => {
                        this.srcMgr.toggleSource(source.url);
                        this.refreshSources();
                      })
                    Button('删除')
                      .fontSize(12).height(28).margin({ left: 8 })
                      .fontColor('#e0e0e0').backgroundColor('#ef5350')
                      .onClick(() => {
                        AlertDialog.show({
                          title: '删除书源',
                          message: `确定删除「${source.name}」？`,
                          primaryButton: {
                            value: '删除',
                            fontColor: '#ef5350',
                            action: () => {
                              this.srcMgr.removeSource(source.url);
                              BookshelfManager.getInstance().removeSourceFromBooks(source.url);
                              this.refreshSources();
                              this.refreshBookshelf();
                              this.statusMsg = `已删除「${source.name}」`;
                            }
                          },
                          secondaryButton: { value: '取消', action: () => {} }
                        });
                      })
                  }
                  .width('100%').padding({ left: 12, right: 12, top: 8, bottom: 8 })
                  .backgroundColor('#121212')
                }
              })
            }
            .width('100%')
            .height(Math.min(this.allSources.length * 52, 208))
            .divider({ strokeWidth: 0.5, color: '#1A1A1A', startMargin: 12, endMargin: 12 })
          }

          // Import input
          Row({ space: 8 }) {
            TextInput({ placeholder: '书源URL', text: this.importUrl })
              .width('70%')
              .onChange((v: string) => { this.importUrl = v; })
            Button('导入')
              .width('30%')
              .onClick(() => { this.doImport(); })
          }
          .width('100%')
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })

          // Recommended sources — one-tap import
          Text('推荐书源（点击导入）')
            .fontSize(12).fontColor('#888')
            .width('100%').padding({ left: 12, bottom: 4 })

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.recommendedSources, (src: RecSource) => {
              Button(src.name)
                .fontSize(12).height(30).margin(4)
                .backgroundColor(this.isSourceImported(src.url) ? '#1A1A1A' : '#0D2840')
                .fontColor(this.isSourceImported(src.url) ? '#666' : '#64b5f6')
                .onClick(() => { this.importRecommended(src); })
            })
          }
          .width('100%')
          .padding({ left: 8, right: 8, bottom: 8 })
        }
        .width('100%')
        .backgroundColor('#0A0A0A')
        .border({ width: { bottom: 0.5 }, color: '#1A1A1A' })
      }

      Text(this.statusMsg)
        .width('100%').fontSize(12).fontColor('#888')
        .padding({ left: 12, bottom: 4 })

      // Bookshelf section
      if (this.bookshelf.length > 0) {
        Text(`书架 (${this.bookshelf.length}本)`)
          .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#e0e0e0')
          .width('100%').padding({ left: 12, top: 8, bottom: 4 })

        List({ space: 4 }) {
          ForEach(this.bookshelf, (item: BookshelfItem) => {
            ListItem() {
              Row({ space: 12 }) {
                Column() {
                  Text(item.bookName).fontSize(15).fontWeight(FontWeight.Medium).maxLines(1)
                  Row({ space: 6 }) {
                    Text(item.author).fontSize(12).fontColor('#888').maxLines(1).layoutWeight(1)
                    if (item.sourceUrls.length > 1) {
                      Text(`${item.sourceUrls.length}源`).fontSize(10).fontColor('#64b5f6')
                    }
                  }
                  if (item.lastChapterName) {
                    Text('读到: ' + item.lastChapterName).fontSize(11).fontColor('#666').maxLines(1)
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
              }
              .width('100%').padding(12).borderRadius(8)
              .backgroundColor('#0D1F0D')
              .onClick(() => { this.openBookshelfItem(item); })
              .gesture(
                LongPressGesture()
                  .onAction(() => {
                    AlertDialog.show({
                      title: '移出书架',
                      message: `确定将「${item.bookName}」移出书架？`,
                      primaryButton: {
                        value: '移出',
                        fontColor: '#ef5350',
                        action: () => {
                          BookshelfManager.getInstance().removeBook(item.bookKey);
                          this.refreshBookshelf();
                        }
                      },
                      secondaryButton: { value: '取消', action: () => {} }
                    });
                  })
              )
            }
          })
        }
        .width('100%')
        .height(this.results.length > 0 ? 200 : 0)
        .layoutWeight(this.results.length > 0 ? 0 : 1)
        .padding({ left: 8, right: 8 })
      }

      // Search results
      if (this.results.length > 0) {
        Text('搜索结果')
          .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#e0e0e0')
          .width('100%').padding({ left: 12, top: 8, bottom: 4 })

        List({ space: 4 }) {
          ForEach(this.results, (item: BookItem) => {
            ListItem() {
              Row({ space: 12 }) {
                Column() {
                  Text(item.name).fontSize(16).fontWeight(FontWeight.Medium).maxLines(1)
                  Text(item.author).fontSize(12).fontColor('#888').maxLines(1)
                  if (item.lastChapter) {
                    Text(item.lastChapter).fontSize(11).fontColor('#666').maxLines(1)
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
              }
              .width('100%').padding(12).borderRadius(8)
              .backgroundColor('#121212')
              .onClick(() => { this.openBook(item); })
            }
          })
        }
        .width('100%').layoutWeight(1).padding({ left: 8, right: 8 })
      }

      // Empty state when no bookshelf and no results
      if (this.bookshelf.length === 0 && this.results.length === 0 && !this.searching) {
        Column({ space: 8 }) {
          Text('📚').fontSize(48)
          Text('导入书源后搜索小说')
            .fontSize(14).fontColor('#888')
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      }

      if (this.searching) {
        LoadingProgress().width(32).height(32).margin({ bottom: 12 })
      }
    }
    .width('100%').height('100%').backgroundColor('#000000')
  }

  private async doImport(): Promise<void> {
    if (!this.importUrl) return;
    this.statusMsg = '正在导入书源...';
    try {
      const imported = await this.srcMgr.importFromUrl(this.importUrl);
      this.refreshSources();
      if (imported.length > 0) {
        this.statusMsg = `已导入 ${imported.length} 个书源，正在校验...`;
        // Auto-check imported sources
        this.srcMgr.checkAllSources().then(() => {
          this.refreshSources();
          this.statusMsg = `已导入 ${imported.length} 个书源，${this.sources.length} 个可用`;
        });
        this.importUrl = '';
      } else {
        this.statusMsg = '导入失败，请检查URL';
      }
    } catch (e) {
      this.statusMsg = '导入失败: ' + (e as Error).message;
    }
  }

  private async doSearch(): Promise<void> {
    if (!this.keyword || this.sources.length === 0) return;
    this.searching = true;
    this.results = [];
    this.resultSourceMap.clear();
    this.statusMsg = `正在搜索 ${this.sources.length} 个书源...`;

    // Search all available sources in parallel with 10s timeout each
    const searchPromises = this.sources.map(async (source: BookSource) => {
      try {
        const timeout = new Promise<BookItem[]>((resolve) => setTimeout(() => resolve([]), 10000));
        const items = await Promise.race([
          this.engine.search(source.code, this.keyword, 1),
          timeout,
        ]);
        return items.map((item: BookItem) => {
          const info: SourceInfo = { code: source.code, name: source.name };
          this.resultSourceMap.set(item.bookUrl, info);
          return item;
        });
      } catch {
        return [];
      }
    });

    try {
      const allResults = await Promise.all(searchPromises);
      // Merge and deduplicate by name+author (multi-source merge)
      const seen = new Set<string>();
      const merged: BookItem[] = [];
      for (const list of allResults) {
        for (const item of list) {
          const key = BookshelfManager.makeBookKey(item.name, item.author);
          if (!seen.has(key)) {
            seen.add(key);
            merged.push(item);
          }
        }
      }
      this.results = merged;
      this.statusMsg = merged.length > 0 ? `找到 ${merged.length} 本` : '未找到结果';
    } catch (e) {
      this.statusMsg = '搜索失败: ' + (e as Error).message;
    } finally {
      this.searching = false;
    }
  }

  private openBook(item: BookItem): void {
    const cached = this.resultSourceMap.get(item.bookUrl);
    const sourceUrl = cached ? this.allSources.find(s => s.code === cached.code)?.url || '' : '';
    // Add to bookshelf (multi-source)
    BookshelfManager.getInstance().addBook(item.name, item.author, sourceUrl, item.bookUrl, item.coverUrl);
    this.refreshBookshelf();

    const sourceCode = cached ? cached.code : this.sources[0]?.code || '';
    const params: Record<string, Object> = {
      'bookUrl': item.bookUrl,
      'bookName': item.name,
      'author': item.author,
      'sourceCode': sourceCode,
      'lastChapterIndex': 0,
      'lastChapterName': '',
      'lastChunkIndex': 0,
      'autoOpenReader': true,
    };
    router.pushUrl({ url: 'pages/ChapterListPage', params: params });
  }

  private openBookshelfItem(item: BookshelfItem): void {
    const bookUrl = BookshelfManager.getInstance().getBookUrl(item.bookKey, item.activeSourceUrl);
    const sourceCode = this.srcMgr.getSourceCode(item.activeSourceUrl);
    const params: Record<string, Object> = {
      'bookUrl': bookUrl,
      'bookName': item.bookName,
      'author': item.author,
      'sourceCode': sourceCode,
      'lastChapterIndex': item.lastChapterIndex,
      'lastChapterName': item.lastChapterName,
      'lastChunkIndex': item.lastChunkIndex,
      'autoOpenReader': true,
    };
    router.pushUrl({ url: 'pages/ChapterListPage', params: params });
  }
}
