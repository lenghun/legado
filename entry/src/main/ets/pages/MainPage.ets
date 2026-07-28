import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { BookSourceEngine } from '../common/BookSourceEngine';
import { BookSourceManager } from '../common/BookSourceManager';
import { BookshelfManager } from '../common/BookshelfManager';
import { ContentCache } from '../common/ContentCache';
import { TTSManager } from '../common/TTSManager';
import { Storage } from '../common/Storage';
import { AVSessionManager } from '../common/AVSessionManager';
import { LocalBookManager } from '../common/LocalBookManager';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BookshelfView } from './BookshelfView';
import { SourceView } from './SourceView';
import { SettingsView } from './SettingsView';

const TAG = 'MainPage';

@Entry
@Component
struct MainPage {
  @State currentTab: number = 0;
  @State refreshTrigger: number = 0;
  @State statusBarInset: number = 36; // vp, dynamic from system
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private tts: TTSManager = TTSManager.getInstance();
  private webController: webview.WebviewController = new webview.WebviewController();

  async aboutToAppear() {
    const ctx = getContext(this) as common.UIAbilityContext;
    await Storage.getInstance().init(ctx);
    LocalBookManager.getInstance().init(ctx);

    // Load local data FIRST — bookshelf should appear instantly
    BookSourceManager.getInstance().load();
    BookshelfManager.getInstance().load();
    ContentCache.getInstance().load();
    // refreshTrigger++ removed — BookshelfView.aboutToAppear loads data directly
    // refreshTrigger still used for later updates (source check, tab switch)

    // Get status bar height in background — don't block UI
    window.getLastWindow(ctx).then((win: window.Window) => {
      const area = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.statusBarInset = px2vp(area.topRect.height);
    }).catch((e: Error) => {
      hilog.error(0x9901, TAG, 'getWindowAvoidArea failed: %s', e.message);
    });

    AVSessionManager.getInstance().init(ctx).catch((e: Error) => {
      hilog.error(0x9901, TAG, 'AVSession init failed: %s', e.message);
    });

    // Source check in background — only refresh after it completes
    if (BookSourceManager.getInstance().getAllSources().length > 0) {
      BookSourceManager.getInstance().checkAllSources().then(() => {
        this.refreshTrigger++; // refresh after source availability changes
      });
    }

    this.tts.init().then(() => {
      hilog.info(0x9901, TAG, 'TTS ready');
    }).catch((e: Error) => {
      hilog.error(0x9901, TAG, 'TTS init failed: %s', e.message);
    });
  }

  aboutToDisappear() {
    ContentCache.getInstance().flush();
    this.tts.shutdown();
    AVSessionManager.getInstance().deactivate();
  }

  @Builder tabBuilder(title: string, index: number) {
    Text(title)
      .fontSize(14)
      .fontWeight(this.currentTab === index ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.currentTab === index ? '#ffffff' : '#666')
      .height(56)
      .textAlign(TextAlign.Center)
  }

  build() {
    Column() {
      Web({ src: $rawfile('bridge.html'), controller: this.webController })
        .width('1px')
        .height('1px')
        .onControllerAttached(() => {
          this.engine.setController(this.webController);
        })
        .onUrlLoadIntercept((e) => {
          if (!e) { return false; }
          const url: string = typeof e.data === 'string' ? e.data : '';
          if (url.startsWith('bridge://')) {
            return this.engine.handleUrl(url);
          }
          return false;
        })

      Tabs({ barPosition: BarPosition.End }) {
        TabContent() {
          BookshelfView({ refreshTrigger: this.refreshTrigger })
        }
        .tabBar(this.tabBuilder('书架', 0))

        TabContent() {
          SourceView({ refreshTrigger: this.refreshTrigger })
        }
        .tabBar(this.tabBuilder('书源', 1))

        TabContent() {
          SettingsView({ refreshTrigger: this.refreshTrigger })
        }
        .tabBar(this.tabBuilder('设置', 2))
      }
      .barMode(BarMode.Fixed)
      .onChange((index: number) => {
        this.currentTab = index;
        this.refreshTrigger++;
      })
      .barWidth('100%')
      .barHeight(56)
      .backgroundColor('#121212')
    }
    .width('100%').height('100%').backgroundColor('#000000')
    .padding({ top: this.statusBarInset })
    .expandSafeArea()
  }
}
