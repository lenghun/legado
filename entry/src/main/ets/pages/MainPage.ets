import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { BookSourceManager } from '../common/source/BookSourceManager';
import { BookshelfManager } from '../common/bookshelf/BookshelfManager';
import { CacheService } from '../common/reader/CacheService';
import { TTSManager } from '@audiobook/playback-adapter';
import { Storage, ThemeColors } from '@audiobook/shared-infra';
import { AVSessionManager } from '@audiobook/playback-adapter';
import { LocalBookManager } from '../common/bookshelf/LocalBookManager';
import { FileLogger } from '@audiobook/shared-infra';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BUTTON_FONT_SIZE,
  TAB_BAR_HEIGHT, TAB_BAR_MARGIN_H, TAB_BAR_MARGIN_BOTTOM,
  TAB_ITEM_RADIUS } from '../common/ui/StyleSpec';
import { restoreTheme } from '../common/ui/ThemeSetting';
import { autoBackupIfNeeded } from '../common/platform/ConfigBackupIO';
import { BookshelfView } from './BookshelfView';
import { SourceView } from './SourceView';
import { SettingsView } from './SettingsView';

const TAG = 'MainPage';

@Entry
@Component
struct MainPage {
  @StorageProp('themePreset') themePreset: string = 'dark';
  @StorageProp('themeBg') themeBg: string = '';
  @StorageProp('themeText') themeText: string = '';
  @StorageProp('themeColors') themeColors: ThemeColors = ThemeColors.dark();

  @State currentTab: number = 0;
  @State refreshTrigger: number = 0;
  @State statusBarInset: number = 36;
  @State showSplash: boolean = true;
  private splashTimer: number = 0;
  // 2026-11-03 方案B：Web 组件是否挂在树上。空闲释放后置 false，下次请求再挂回来。
  @StorageProp('bookshelfHasSearch') bookshelfHasSearch: boolean = false;
  private tts: TTSManager = TTSManager.getInstance();

  onBackPress(): boolean {
    if (this.currentTab === 0 && this.bookshelfHasSearch) {
      AppStorage.setOrCreate('bookshelfHasSearch', false);
      this.refreshTrigger++;
      return true;
    }
    return false;
  }

  async aboutToAppear() {
    // 启动图停留 1.6s 后淡出，定时器句柄在 aboutToDisappear 释放（arkui-audit A1）
    this.splashTimer = setTimeout(() => { this.showSplash = false; }, 1600);
    // 2026-11-05 L4：规则引擎已迁到 ArkTS，不再需要挂载 bridge WebView
    const ctx = getContext(this) as common.UIAbilityContext;
    FileLogger.getInstance().init(ctx.filesDir);
    await Storage.getInstance().init(ctx);
    // 主题必须在 Storage 就绪后恢复：AppStorage 一变，所有页面当帧重绘
    restoreTheme(ctx);
    // 2026-11-02 存储卫生：一次性清掉历史遗留的 preferences 死键（搜索/换源缓存，代码已零引用）。
    // 不 await：清理失败不影响启动，且它只是省磁盘/省写放大，不参与任何业务判定。
    Storage.getInstance().purgeLegacyKeys().catch((e: Error) => {
      hilog.error(0x9901, TAG, 'purge legacy keys failed: %s', e.message);
    });
    // 每天首次启动自动备份一次，失败不影响启动；自动开关与保留份数由备份页管理。
    autoBackupIfNeeded(ctx).catch((e: Error) => {
      hilog.error(0x9901, TAG, 'auto backup failed: %s', e.message);
    });
    LocalBookManager.getInstance().init(ctx);
    BookSourceManager.getInstance().load();
    BookshelfManager.getInstance().load();
    CacheService.load();

    window.getLastWindow(ctx).then((win: window.Window) => {
      this.statusBarInset = px2vp(win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height);
    }).catch((e: Error) => { hilog.error(0x9901, TAG, 'getWindowAvoidArea failed: %s', e.message); });

    AVSessionManager.getInstance().init(ctx).catch((e: Error) => { hilog.error(0x9901, TAG, 'AVSession init failed: %s', e.message); });

    this.tts.init().then(() => { hilog.info(0x9901, TAG, 'TTS ready'); })
      .catch((e: Error) => { hilog.error(0x9901, TAG, 'TTS init failed: %s', e.message); });
  }

  aboutToDisappear() {
    clearTimeout(this.splashTimer);
    CacheService.flush();
    this.tts.shutdown();
    AVSessionManager.getInstance().deactivate();
  }

  @Builder tabBuilder(title: string, index: number) {
    Text(title)
      .fontSize(BUTTON_FONT_SIZE)
      .fontWeight(this.currentTab === index ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.currentTab === index ? this.themeColors.bgMain : this.themeColors.textHint)
      .height(40)
      .padding({ left: 20, right: 20 })
      .textAlign(TextAlign.Center)
      .backgroundColor(this.currentTab === index ? this.themeColors.textPrimary : Color.Transparent)
      .borderRadius(TAB_ITEM_RADIUS)
  }

  build() {
    Stack() {
      Column() {
        // 2026-11-05 L4：这里原本挂 1x1 的 bridge WebView（render 进程 ~48MB）；引擎已迁 ArkTS，整块移除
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
      .width('100%').height('100%').backgroundColor(this.themeColors.bgMain)
      .padding({ top: this.statusBarInset })
      .expandSafeArea()

      // 启动图：水墨画铺满屏幕，1.6s 后撤掉；盖在内容之上且拦截点击
      if (this.showSplash) {
        Image($r('app.media.splash'))
          .width('100%').height('100%')
          .objectFit(ImageFit.Cover)
          .expandSafeArea()
          .onClick(() => { this.showSplash = false; })
      }
    }
    .width('100%').height('100%')
  }
}
