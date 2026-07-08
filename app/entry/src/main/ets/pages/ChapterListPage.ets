import { router } from '@kit.ArkUI';
import { BookSourceEngine, ChapterItem, BookInfo } from '../common/BookSourceEngine';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ChapterListPage';

interface BookParams {
  bookUrl: string;
  bookName: string;
  author: string;
  sourceCode: string;
}

@Entry
@Component
struct ChapterListPage {
  @State chapters: ChapterItem[] = [];
  @State loading: boolean = true;
  @State errorMsg: string = '';
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private params: BookParams = { bookUrl: '', bookName: '', author: '', sourceCode: '' };

  aboutToAppear(): void {
    const args = router.getParams() as BookParams;
    if (args) {
      this.params = args;
      this.loadChapters();
    } else {
      this.loading = false;
      this.errorMsg = '参数错误：无法加载章节';
    }
  }

  async loadChapters(): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    try {
      const info: BookInfo = await this.engine.bookInfo(this.params.sourceCode, this.params.bookUrl);
      const tocUrl: string = info.tocUrl || this.params.bookUrl;
      const list = await this.engine.chapterList(this.params.sourceCode, tocUrl);
      this.chapters = list;
    } catch (e) {
      this.errorMsg = '加载目录失败: ' + (e as Error).message;
      hilog.error(0x9901, TAG, 'Load chapters failed: %s', (e as Error).message);
    } finally {
      this.loading = false;
    }
  }

  build() {
    Column() {
      // Header
      Row({ space: 8 }) {
        Button('←')
          .width(36).height(36)
          .onClick(() => { router.back(); })

        Column() {
          Text(this.params.bookName || '未知')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
          Text(this.params.author || '')
            .fontSize(12)
            .fontColor('#666')
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding(8)

      if (this.loading) {
        Column({ space: 8 }) {
          LoadingProgress().width(40).height(40)
          Text('正在加载目录...')
            .fontSize(14).fontColor('#666')
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else if (this.errorMsg) {
        Column({ space: 8 }) {
          Text(this.errorMsg).fontSize(14).fontColor('#f00')
          Button('重试').onClick(() => { this.loadChapters(); })
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        List({ space: 1 }) {
          ForEach(this.chapters, (item: ChapterItem, idx: number) => {
            ListItem() {
              Row() {
                Text(`${idx + 1}.`)
                  .fontSize(12).fontColor('#999').width(40)
                Text(item.name)
                  .fontSize(14).maxLines(1).layoutWeight(1)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .backgroundColor('#fff')
              .onClick(() => { this.openChapter(idx); })
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
        .divider({ strokeWidth: 0.5, color: '#eee', startMargin: 12, endMargin: 12 })
      }
    }
    .width('100%').height('100%').backgroundColor('#fafafa')
  }

  private openChapter(index: number): void {
    const params: Record<string, Object> = {
      'chapterIndex': index,
      'chapterName': this.chapters[index].name,
      'chapterUrl': this.chapters[index].url,
      'bookUrl': this.params.bookUrl,
      'bookName': this.params.bookName,
      'sourceCode': this.params.sourceCode,
      'totalChapters': this.chapters.length,
      'chapterList': this.chapters,
    };
    router.pushUrl({ url: 'pages/ReaderPage', params: params });
  }
}
