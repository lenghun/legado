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
import { FileLogger } from '../common/FileLogger';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { TEXT_ON_BUTTON } from '../common/StyleSpec';
import { BookshelfView } from './BookshelfView';
import { SourceView } from './SourceView';
import { SettingsView } from './SettingsView';

const TAG = 'MainPage';

@Entry
@Component
struct MainPage {
  @State currentTab: number = 0;
  @State refreshTrigger: number = 0;
  @State statusBarInset: number = 36;
  @StorageProp('bookshelfHasSearch') bookshelfHasSearch: boolean = false;
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private tts: TTSManager = TTSManager.getInstance();
  private webController: webview.WebviewController = new webview.WebviewController();

  onBackPress(): boolean {
    // 书架搜索界面 → 返回书架（不退出应用）
    if (this.currentTab === 0 && this.bookshelfHasSearch) {
      AppStorage.setOrCreate('bookshelfHasSearch', false);
      this.refreshTrigger++;
      return true;
    }
    return false;
  }

  async aboutToAppear() {
    const ctx = getContext(this) as common.UIAbilityContext;
    FileLogger.getInstance().init(ctx.filesDir);
    await Storage.getInstance().init(ctx);
    LocalBookManager.getInstance().init(ctx);
    // Load local data FIRST — bookshelf appears instantly. refreshTrigger only for later updates.
    BookSourceManager.getInstance().load();
    BookshelfManager.getInstance().load();
    ContentCache.getInstance().load();

    window.getLastWindow(ctx).then((win: window.Window) => {
      this.statusBarInset = px2vp(win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height);
    }).catch((e: Error) => { hilog.error(0x9901, TAG, 'getWindowAvoidArea failed: %s', e.message); });

    AVSessionManager.getInstance().init(ctx).catch((e: Error) => { hilog.error(0x9901, TAG, 'AVSession init failed: %s', e.message); });

    // 启动时不检测书源 — 需要时由用户手动触发（书源→检测清除）

    this.tts.init().then(() => { hilog.info(0x9901, TAG, 'TTS ready'); })
      .catch((e: Error) => { hilog.error(0x9901, TAG, 'TTS init failed: %s', e.message); });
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
      .fontColor(this.currentTab === index ? TEXT_ON_BUTTON : $r('app.color.text_hint'))
      .height(56)
      .textAlign(TextAlign.Center)
  }

  build() {
    Column() {
      Web({ src: $rawfile('bridge.html'), controller: this.webController })
        .width('1px')
        .height('1px')
        .onControllerAttached(() => { this.engine.setController(this.webController); })
        .onUrlLoadIntercept((e) => {
          // handleUrl returns true for bridge:// URLs (intercept), false otherwise (load normally)
          if (!e) { return false; }
          return this.engine.handleUrl(typeof e.data === 'string' ? e.data : '');
        })

      Tabs({ barPosition: BarPosition.End }) {
        TabContent() { BookshelfView({ refreshTrigger: this.refreshTrigger }) }.tabBar(this.tabBuilder('书架', 0))
        TabContent() { SourceView({ refreshTrigger: this.refreshTrigger }) }.tabBar(this.tabBuilder('书源', 1))
        TabContent() { SettingsView({ refreshTrigger: this.refreshTrigger }) }.tabBar(this.tabBuilder('设置', 2))
      }
      .barMode(BarMode.Fixed)
      .onChange((index: number) => { this.currentTab = index; this.refreshTrigger++; })
      .barWidth('100%')
      .barHeight(56)
      .backgroundColor($r('app.color.bg_card'))
    }
    .width('100%').height('100%').backgroundColor($r('app.color.bg_main'))
    .padding({ top: this.statusBarInset })
    .expandSafeArea()
  }
}
