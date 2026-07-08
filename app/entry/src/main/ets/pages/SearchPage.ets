import { webview } from '@kit.ArkWeb';
import { router } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BookSourceEngine, BookItem, BookSource } from '../common/BookSourceEngine';
import { TTSManager } from '../common/TTSManager';
import { Storage } from '../common/Storage';
import { BookshelfManager, BookshelfItem } from '../common/BookshelfManager';
import { hilog } from '@kit.PerformanceAnalysisKit';


const TAG = 'SearchPage';

interface SourceInfo {
  code: string;
  name: string;
}

@Entry
@Component
struct SearchPage {
  @State keyword: string = '';
  @State results: BookItem[] = [];
  @State searching: boolean = false;
  @State sources: BookSource[] = [];
  @State bookshelf: BookshelfItem[] = [];
  @State importUrl: string = '';
  @State showImport: boolean = false;
  @State statusMsg: string = '请导入书源后搜索';
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private tts: TTSManager = TTSManager.getInstance();
  private webController: webview.WebviewController = new webview.WebviewController();
  private resultSourceMap: Map<string, SourceInfo> = new Map();

  async aboutToAppear() {
    // Initialize storage
    const ctx = getContext(this) as common.UIAbilityContext;
    await Storage.getInstance().init(ctx);

    // Load persisted sources and bookshelf
    this.engine.loadSources();
    this.sources = this.engine.getSources();
    BookshelfManager.getInstance().load();
    this.refreshBookshelf();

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
          .onClick(() => { this.showImport = !this.showImport; })
      }
      .width('100%')
      .padding(8)

      // Import panel
      if (this.showImport) {
        Row({ space: 8 }) {
          TextInput({ placeholder: '书源URL', text: this.importUrl })
            .width('70%')
            .onChange((v: string) => { this.importUrl = v; })
          Button('导入')
            .width('30%')
            .onClick(() => { this.doImport(); })
        }
        .width('100%')
        .padding({ left: 8, right: 8, bottom: 8 })
      }

      Text(this.statusMsg)
        .width('100%').fontSize(12).fontColor('#888')
        .padding({ left: 12, bottom: 4 })

      // Bookshelf section
      if (this.bookshelf.length > 0) {
        Text('书架')
          .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#333')
          .width('100%').padding({ left: 12, top: 8, bottom: 4 })

        List({ space: 4 }) {
          ForEach(this.bookshelf, (item: BookshelfItem) => {
            ListItem() {
              Row({ space: 12 }) {
                Column() {
                  Text(item.bookName).fontSize(15).fontWeight(FontWeight.Medium).maxLines(1)
                  Text(item.author).fontSize(12).fontColor('#666').maxLines(1)
                  if (item.lastChapterName) {
                    Text('读到: ' + item.lastChapterName).fontSize(11).fontColor('#999').maxLines(1)
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
              }
              .width('100%').padding(12).borderRadius(8)
              .backgroundColor('#e8f5e9')
              .onClick(() => { this.openBookshelfItem(item); })
            }
          })
        }
        .width('100%').height(180)
        .padding({ left: 8, right: 8 })
      }

      // Search results
      if (this.results.length > 0) {
        Text('搜索结果')
          .fontSize(14).fontWeight(FontWeight.Medium).fontColor('#333')
          .width('100%').padding({ left: 12, top: 8, bottom: 4 })
      }

      List({ space: 4 }) {
        ForEach(this.results, (item: BookItem) => {
          ListItem() {
            Row({ space: 12 }) {
              Column() {
                Text(item.name).fontSize(16).fontWeight(FontWeight.Medium).maxLines(1)
                Text(item.author).fontSize(12).fontColor('#666').maxLines(1)
                if (item.lastChapter) {
                  Text(item.lastChapter).fontSize(11).fontColor('#999').maxLines(1)
                }
              }
              .alignItems(HorizontalAlign.Start).layoutWeight(1)
            }
            .width('100%').padding(12).borderRadius(8)
            .backgroundColor('#f5f5f5')
            .onClick(() => { this.openBook(item); })
          }
        })
      }
      .width('100%').layoutWeight(1).padding({ left: 8, right: 8 })

      if (this.searching) {
        LoadingProgress().width(32).height(32).margin({ bottom: 12 })
      }
    }
    .width('100%').height('100%')
  }

  private async doImport(): Promise<void> {
    if (!this.importUrl) return;
    this.statusMsg = '正在导入书源...';
    try {
      const imported = await this.engine.importFromUrl(this.importUrl);
      this.sources = this.engine.getSources();
      if (imported.length > 0) {
        this.statusMsg = `已导入 ${imported.length} 个书源，共 ${this.sources.length} 个可用`;
        this.showImport = false;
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

    // Search all sources in parallel with 10s timeout each
    const searchPromises = this.sources.map(async (source: BookSource) => {
      try {
        const timeout = new Promise<BookItem[]>((resolve) => setTimeout(() => resolve([]), 10000));
        const items = await Promise.race([
          this.engine.search(source.code, this.keyword, 1),
          timeout,
        ]);
        // Tag each result with source info via a side map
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
      // Merge and deduplicate by bookUrl
      const seen = new Set<string>();
      const merged: BookItem[] = [];
      for (const list of allResults) {
        for (const item of list) {
          if (!seen.has(item.bookUrl)) {
            seen.add(item.bookUrl);
            merged.push(item);
          }
        }
      }
      this.results = merged;
      this.statusMsg = merged.length > 0 ? `找到 ${merged.length} 本（来自 ${this.sources.length} 个书源）` : '未找到结果';
    } catch (e) {
      this.statusMsg = '搜索失败: ' + (e as Error).message;
    } finally {
      this.searching = false;
    }
  }

  private openBook(item: BookItem): void {
    let sourceCode: string = this.sources[0].code;
    const cached = this.resultSourceMap.get(item.bookUrl);
    if (cached) {
      sourceCode = cached.code;
    }
    // Add to bookshelf
    const bookshelfItem: BookshelfItem = {
      bookUrl: item.bookUrl,
      bookName: item.name,
      author: item.author,
      sourceCode: sourceCode,
      coverUrl: item.coverUrl || '',
      lastChapterIndex: 0,
      lastChapterName: '',
      lastChunkIndex: 0,
      updatedAt: Date.now(),
    };
    BookshelfManager.getInstance().addBook(bookshelfItem);
    this.refreshBookshelf();

    const params: Record<string, string> = {
      'bookUrl': item.bookUrl,
      'bookName': item.name,
      'author': item.author,
      'sourceCode': sourceCode,
    };
    router.pushUrl({ url: 'pages/ChapterListPage', params: params });
  }

  private openBookshelfItem(item: BookshelfItem): void {
    const params: Record<string, string> = {
      'bookUrl': item.bookUrl,
      'bookName': item.bookName,
      'author': item.author,
      'sourceCode': item.sourceCode,
    };
    router.pushUrl({ url: 'pages/ChapterListPage', params: params });
  }
}
