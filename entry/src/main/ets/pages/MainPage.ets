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
import { BUTTON_FONT_SIZE,
  TAB_BAR_HEIGHT, TAB_BAR_MARGIN_H, TAB_BAR_MARGIN_BOTTOM,
  TAB_ITEM_RADIUS } from '../common/StyleSpec';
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
  // 2026-11-03 方案B：Web 组件是否挂在树上。空闲释放后置 false，下次请求再挂回来。
  @State webviewMounted: boolean = true;
  @StorageProp('bookshelfHasSearch') bookshelfHasSearch: boolean = false;
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  private tts: TTSManager = TTSManager.getInstance();
  private webController: webview.WebviewController = new webview.WebviewController();

  onBackPress(): boolean {
    if (this.currentTab === 0 && this.bookshelfHasSearch) {
      AppStorage.setOrCreate('bookshelfHasSearch', false);
      this.refreshTrigger++;
      return true;
    }
    return false;
  }

  async aboutToAppear() {
    // 方案B：把"挂/卸 Web 组件"交给引擎按需触发（引擎只管决策，UI 由这里执行）
    this.engine.setMountHooks(
      (): void => { this.webviewMounted = true; },
      (): void => { this.webviewMounted = false; }
    );
    const ctx = getContext(this) as common.UIAbilityContext;
    FileLogger.getInstance().init(ctx.filesDir);
    await Storage.getInstance().init(ctx);
    // 2026-11-02 存储卫生：一次性清掉历史遗留的 preferences 死键（搜索/换源缓存，代码已零引用）。
    // 不 await：清理失败不影响启动，且它只是省磁盘/省写放大，不参与任何业务判定。
    Storage.getInstance().purgeLegacyKeys().catch((e: Error) => {
      hilog.error(0x9901, TAG, 'purge legacy keys failed: %s', e.message);
    });
    LocalBookManager.getInstance().init(ctx);
    BookSourceManager.getInstance().load();
    BookshelfManager.getInstance().load();
    ContentCache.getInstance().load();

    window.getLastWindow(ctx).then((win: window.Window) => {
      this.statusBarInset = px2vp(win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height);
    }).catch((e: Error) => { hilog.error(0x9901, TAG, 'getWindowAvoidArea failed: %s', e.message); });

    AVSessionManager.getInstance().init(ctx).catch((e: Error) => { hilog.error(0x9901, TAG, 'AVSession init failed: %s', e.message); });

    this.tts.init().then(() => { hilog.info(0x9901, TAG, 'TTS ready'); })
      .catch((e: Error) => { hilog.error(0x9901, TAG, 'TTS init failed: %s', e.message); });
  }

  aboutToDisappear() {
    this.engine.markDetached();
    ContentCache.getInstance().flush();
    this.tts.shutdown();
    AVSessionManager.getInstance().deactivate();
  }

  @Builder tabBuilder(title: string, index: number) {
    Text(title)
      .fontSize(BUTTON_FONT_SIZE)
      .fontWeight(this.currentTab === index ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.currentTab === index ? $r('app.color.bg_main') : $r('app.color.text_hint'))
      .height(40)
      .padding({ left: 20, right: 20 })
      .textAlign(TextAlign.Center)
      .backgroundColor(this.currentTab === index ? $r('app.color.text_primary') : Color.Transparent)
      .borderRadius(TAB_ITEM_RADIUS)
  }

  build() {
    Column() {
      // 方案B：条件挂载——空闲释放后这里不渲染 Web，render 进程随之回收（约 48MB）
      if (this.webviewMounted) {
        Web({ src: $rawfile('bridge.html'), controller: this.webController })
          .width('1px')
          .height('1px')
          .onControllerAttached(() => {
            this.engine.setController(this.webController);
            this.engine.markAttached();
          })
          .onUrlLoadIntercept((e) => {
            if (!e) { return false; }
            return this.engine.handleUrl(typeof e.data === 'string' ? e.data : '');
          })
      }

      Tabs({ barPosition: BarPosition.End }) {
        TabContent() { BookshelfView({ refreshTrigger: this.refreshTrigger }) }.tabBar(this.tabBuilder('书架', 0))
        TabContent() { SourceView({ refreshTrigger: this.refreshTrigger }) }.tabBar(this.tabBuilder('书源', 1))
        TabContent() { SettingsView({ refreshTrigger: this.refreshTrigger }) }.tabBar(this.tabBuilder('设置', 2))
      }
      .barMode(BarMode.Fixed)
      .onChange((index: number) => { this.currentTab = index; this.refreshTrigger++; })
      .barWidth('100%')
      .barHeight(TAB_BAR_HEIGHT)
      .backgroundColor(Color.Transparent)
      .padding({ left: TAB_BAR_MARGIN_H, right: TAB_BAR_MARGIN_H, bottom: TAB_BAR_MARGIN_BOTTOM })
    }
    .width('100%').height('100%').backgroundColor($r('app.color.bg_main'))
    .padding({ top: this.statusBarInset })
    .expandSafeArea()
  }
}
