import { router } from '@kit.ArkUI';
import { BookSourceEngine, ChapterItem } from '../common/BookSourceEngine';
import { TTSManager, TTSState } from '../common/TTSManager';
import { BookshelfManager } from '../common/BookshelfManager';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ReaderPage';

interface ReaderParams {
  chapterIndex: number;
  chapterName: string;
  chapterUrl: string;
  bookUrl: string;
  bookName: string;
  sourceCode: string;
  totalChapters: number;
  chapterList: ChapterItem[];
}

@Entry
@Component
struct ReaderPage {
  @State content: string = '';
  @State loading: boolean = true;
  @State errorMsg: string = '';
  @State statusMsg: string = '';
  @State ttsState: TTSState = { isPlaying: false, currentChunk: 0, totalChunks: 0, speed: 1.0 };
  @State showSpeedPicker: boolean = false;
  @State sleepTimerMinutes: number = 0;
  @State sleepTimerRemaining: number = 0;
  private sleepTimerId: number = -1;
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private tts: TTSManager = TTSManager.getInstance();
  private params: ReaderParams = {} as ReaderParams;
  private currentIdx: number = 0;
  private autoContinue: boolean = false;

  aboutToAppear() {
    const args = router.getParams() as ReaderParams;
    if (args) {
      this.params = args;
      this.currentIdx = args.chapterIndex;
      this.loadContent();
    }
    this.tts.onStateChange((state: TTSState) => {
      this.ttsState = state;
    });
    this.tts.onChapterComplete(() => {
      this.handleChapterComplete();
    });
  }

  aboutToDisappear() {
    this.stopSleepTimer();
    // Clear TTS callbacks to prevent fires on destroyed page
    this.tts.onChapterComplete(() => {});
    this.tts.onStateChange(() => {});
    if (this.params.bookUrl && this.params.chapterList && this.params.chapterList.length > 0) {
      const chapterName = this.params.chapterList[this.currentIdx]?.name || '';
      BookshelfManager.getInstance().updatePosition(
        this.params.bookUrl, this.currentIdx, chapterName, this.ttsState.currentChunk
      );
    }
    this.tts.pause();
  }

  async loadContent() {
    this.loading = true;
    this.errorMsg = '';
    this.tts.pause();
    try {
      const url = this.params.chapterList[this.currentIdx].url;
      const text = await this.engine.chapterContent(this.params.sourceCode, url);
      this.content = text;
      // Save reading position
      if (this.params.bookUrl && this.params.chapterList[this.currentIdx]) {
        BookshelfManager.getInstance().updatePosition(
          this.params.bookUrl, this.currentIdx, this.params.chapterList[this.currentIdx].name, 0
        );
      }
      if (this.autoContinue && this.content) {
        this.tts.speak(this.content);
      } else if (this.autoContinue && !this.content) {
        // Empty content — defer auto-advance to avoid loading state race with finally block
        hilog.warn(0x9901, TAG, 'Empty content, auto-advancing to next chapter');
        setTimeout(() => { this.handleChapterComplete(); }, 0);
      }
    } catch (e) {
      this.errorMsg = '加载失败: ' + (e as Error).message;
      this.autoContinue = false;
      hilog.error(0x9901, TAG, 'Load content failed: %s', (e as Error).message);
    } finally {
      this.loading = false;
    }
  }

  private handleChapterComplete(): void {
    if (this.currentIdx < this.params.totalChapters - 1) {
      this.autoContinue = true;
      this.currentIdx++;
      this.loadContent();
    } else {
      this.autoContinue = false;
      this.statusMsg = '本书已读完';
    }
  }

  build() {
    Column() {
      // Top bar
      Row({ space: 8 }) {
        Button('←')
          .width(36).height(36)
          .onClick(() => { router.back(); })

        Text(this.params.chapterList?.[this.currentIdx]?.name || '')
          .fontSize(15)
          .maxLines(1)
          .layoutWeight(1)

        Button(this.ttsState.isPlaying ? '⏸' : '▶')
          .width(40).height(36)
          .enabled(!this.loading)
          .onClick(() => { this.togglePlay(); })
      }
      .width('100%')
      .padding(8)

      // Content
      if (this.loading) {
        Column({ space: 8 }) {
          LoadingProgress().width(40).height(40)
          Text('正在加载...')
            .fontSize(14).fontColor('#666')
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else if (this.errorMsg) {
        Column({ space: 8 }) {
          Text(this.errorMsg).fontSize(14).fontColor('#f00')
          Button('重试').onClick(() => { this.loadContent(); })
        }
        .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Text(this.content)
            .fontSize(16)
            .lineHeight(28)
            .padding(12)
            .width('100%')
        }
        .width('100%')
        .layoutWeight(1)
      }

      // Bottom TTS control bar — two rows
      if (this.content && !this.loading) {
        Column() {
          // Row 1: playback controls + speed slider + timer
          Row({ space: 8 }) {
            Button('⏮')
              .width(40).height(40).fontSize(16)
              .enabled(this.ttsState.currentChunk > 0)
              .onClick(() => { this.tts.previous(); })

            Button(this.ttsState.isPlaying ? '⏸' : '▶')
              .width(50).height(40).fontSize(18)
              .onClick(() => { this.togglePlay(); })

            Button('⏭')
              .width(40).height(40).fontSize(16)
              .enabled(this.ttsState.currentChunk < this.ttsState.totalChunks - 1)
              .onClick(() => { this.tts.next(); })

            // Speed slider
            Slider({
              value: this.ttsState.speed,
              min: 0.5,
              max: 2.0,
              step: 0.25,
              style: SliderStyle.OutSet
            })
            .width(100)
            .onChange((value: number) => {
              this.tts.setSpeed(value);
            })

            Text(`${this.ttsState.speed}x`)
              .fontSize(11).fontColor('#666')
              .width(30)

            // Sleep timer
            Button(this.sleepTimerMinutes > 0 ? `${this.sleepTimerRemaining}分` : '🌙')
              .fontSize(12)
              .height(40)
              .onClick(() => { this.toggleSleepTimer(); })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ top: 4, left: 8, right: 8 })

          // Row 2: chapter navigation + progress
          Row({ space: 8 }) {
            Button('上一章')
              .fontSize(12)
              .enabled(this.currentIdx > 0)
              .onClick(() => { this.prevChapter(); })

            Text(this.ttsState.totalChunks > 0
              ? `${this.currentIdx + 1}/${this.params.totalChapters} · 段${this.ttsState.currentChunk + 1}/${this.ttsState.totalChunks}`
              : `${this.currentIdx + 1}/${this.params.totalChapters}`)
              .fontSize(11).fontColor('#888')
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .maxLines(1)

            Button('下一章')
              .fontSize(12)
              .enabled(this.currentIdx < this.params.totalChapters - 1)
              .onClick(() => { this.nextChapter(); })
          }
          .width('100%')
          .padding({ bottom: 8, left: 8, right: 8 })
        }
        .backgroundColor('#f8f8f8')
        .border({ width: { top: 0.5 }, color: '#ddd' })
      }
    }
    .width('100%')
    .height('100%')
  }

  private togglePlay() {
    if (this.ttsState.isPlaying) {
      this.autoContinue = false;
      this.tts.pause();
    } else {
      this.autoContinue = true;
      if (this.tts.isEngineReady()) {
        this.tts.speak(this.content);
      } else {
        this.tts.init().then(() => {
          this.tts.speak(this.content);
        }).catch((e: Error) => {
          this.errorMsg = 'TTS初始化失败: ' + e.message;
        });
      }
    }
  }

  private prevChapter() {
    if (this.currentIdx > 0) {
      this.autoContinue = false;
      this.currentIdx--;
      this.loadContent();
    }
  }

  private nextChapter() {
    if (this.currentIdx < this.params.totalChapters - 1) {
      this.autoContinue = false;
      this.currentIdx++;
      this.loadContent();
    }
  }

  private toggleSleepTimer(): void {
    this.stopSleepTimer();
    // Cycle: 0 → 15 → 30 → 60 → 0
    if (this.sleepTimerMinutes === 0) {
      this.sleepTimerMinutes = 15;
    } else if (this.sleepTimerMinutes === 15) {
      this.sleepTimerMinutes = 30;
    } else if (this.sleepTimerMinutes === 30) {
      this.sleepTimerMinutes = 60;
    } else {
      this.sleepTimerMinutes = 0;
    }
    if (this.sleepTimerMinutes > 0) {
      this.sleepTimerRemaining = this.sleepTimerMinutes;
      this.sleepTimerId = setInterval(() => {
        this.sleepTimerRemaining--;
        if (this.sleepTimerRemaining <= 0) {
          this.stopSleepTimer();
          this.autoContinue = false;
          this.tts.pause();
        }
      }, 60000) as number;
    }
  }

  private stopSleepTimer(): void {
    if (this.sleepTimerId !== -1) {
      clearInterval(this.sleepTimerId);
      this.sleepTimerId = -1;
    }
    this.sleepTimerMinutes = 0;
    this.sleepTimerRemaining = 0;
  }
}
