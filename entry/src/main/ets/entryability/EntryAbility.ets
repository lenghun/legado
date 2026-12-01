import { AbilityConstant, ConfigurationConstant, UIAbility, Want, errorManager } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { notificationManager } from '@kit.NotificationKit';
import { FileLogger } from '@audiobook/shared-infra';
import { TTSManager } from '@audiobook/playback-adapter';
import { ContentCache } from '../common/reader/ContentCache';
import { installCrashWatcher } from '../common/platform/CrashForensics';

const DOMAIN = 0x9900;
const TAG = 'EntryAbility';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // 2026-11-19：先装系统崩溃/卡死订阅，下一次被杀时死因能落到日志里
    installCrashWatcher();
    hilog.info(DOMAIN, TAG, 'onCreate: launchReason=%d', launchParam.launchReason);
    FileLogger.getInstance().init(this.context.filesDir);
    FileLogger.getInstance().log(TAG, `onCreate: launchReason=${launchParam.launchReason}`);
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'onCreate: setColorMode failed: %{public}s', JSON.stringify(err));
    }
    this.registerCrashForensics();
  }

  /**
   * 崩溃/冻结信号监听（21号崩溃取证②）：onCreate即注册四路errorManager，回调死前留证。
   * 只取证不干预——回调里任何恢复动作都可能雪上加霜；loopObserver例外不flushNow
   * （主线程已卡死，立即写盘会加剧卡死）。
   * 注意：2026-11-02 日志降压后 logCritical 改为 50ms 合并落盘，因此 loopObserver 这一路
   * 若恰好被 SIGKILL，该行有 <=50ms 丢失窗口——它本身就是"主线程卡死"的证据，可接受。
   * loopObserver注册需在主线程空闲期（onCreate即官方推荐时机）。
   */
  private registerCrashForensics(): void {
    try {
      // ① JS未捕获异常：errMsg为系统拼好的字符串（含name/msg/stack），截前800字防刷屏
      errorManager.on('error', {
        onUnhandledException: (errMsg: string) => {
          FileLogger.getInstance().logCritical(TAG, `[crash] jsError: ${errMsg.slice(0, 800)}`);
          FileLogger.getInstance().flushNow();
        },
      });
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'register on(error) failed: %s', String(e));
    }
    try {
      // ② 未处理的Promise rejection
      errorManager.on('unhandledRejection', (reason: Error) => {
        FileLogger.getInstance().logCritical(TAG, `[crash] unhandledRejection name=${reason.name} msg=${reason.message}`);
        FileLogger.getInstance().flushNow();
      });
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'register on(unhandledRejection) failed: %s', String(e));
    }
    try {
      // ③ 主线程事件循环卡3秒（冻结前兆）
      errorManager.on('loopObserver', 3000, {
        onLoopTimeOut: (timeout: number) => {
          FileLogger.getInstance().logCritical(TAG, `[freeze] loop block ${timeout}ms`);
        },
      });
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'register on(loopObserver) failed: %s', String(e));
    }
    try {
      // ④ 应用冻结回调（FreezeObserver无参数，只留标记）
      errorManager.on('freeze', () => {
        FileLogger.getInstance().logCritical(TAG, '[freeze] app freeze detected');
        FileLogger.getInstance().flushNow();
      });
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'register on(freeze) failed: %s', String(e));
    }
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'onDestroy: app being killed');
    FileLogger.getInstance().logCritical(TAG, 'onDestroy: app being killed');
    // 2026-11-19：退后台立刻把章节缓存落盘——原来靠 500ms 去抖，进程在这窗口内被系统杀掉就丢缓存
    ContentCache.getInstance().flushNow();
    FileLogger.getInstance().flushNow();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, 'onWindowStageCreate');
    FileLogger.getInstance().log(TAG, 'onWindowStageCreate');

    windowStage.getMainWindow().then((mainWindow: window.Window) => {
      mainWindow.setWindowLayoutFullScreen(true);
    }).catch((e: Error) => {
      hilog.error(DOMAIN, TAG, 'onWindowStageCreate: setWindowLayoutFullScreen failed: %s', e.message);
    });

    windowStage.loadContent('pages/MainPage', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'onWindowStageCreate: loadContent failed: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'onWindowStageCreate: loadContent OK');
    });
    notificationManager.isNotificationEnabled().then((enabled: boolean) => {
      hilog.info(DOMAIN, TAG, 'notification enabled=%s', String(enabled));
      if (!enabled) {
        notificationManager.requestEnableNotification(this.context).then(() => {
          hilog.info(DOMAIN, TAG, 'notification enabled (after request)');
        }).catch((e: Error) => {
          hilog.warn(DOMAIN, TAG, 'notification not enabled: %s — user must enable in Settings', e.message);
        });
      }
    }).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'isNotificationEnabled failed: %s', e.message);
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'onWindowStageDestroy');
    FileLogger.getInstance().log(TAG, 'onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'onForeground: app brought to foreground');
    FileLogger.getInstance().log(TAG, 'onForeground');
    // 事件溯源: 回前台生命周期标记（EV留痕）。
    // 注意: 当前无"回前台自动恢复播放"逻辑（不改播放流程），实际恢复路径是焦点RESUME→interrupt_Resume(ST已接线)；
    // 故此处只记EV不记PAUSED_*→PLAYING，防止时间线出现无真实迁移的ST行。fg维度由本EV推算。
    const fgTts = TTSManager.getInstance();
    // 2026-11-07：退后台不再主动重建引擎（BG_PROACTIVE_REBUILD=false），回前台只需在"该播没播"时续读一次
    fgTts.onAppForeground();
    FileLogger.getInstance().logEvent('EV', 'onForeground', '', 'LIFECYCLE', 'onForeground',
      `isListening=${fgTts.isCurrentlyListening()} chunk=${fgTts.getCurrentChunk()}/${fgTts.getTotalChunks()}`);
    // 回前台续读：新增 onAppForeground（退后台不重建后，仅在"该播没播"时补一次；引擎真哑仍由 startWatchdog 兜底）
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'onBackground: app moved to background');
    FileLogger.getInstance().logCritical(TAG, 'onBackground: app entering background — rebuild TTS engine & re-read current chunk');
    // 2026-10-28(_briefs/17_bgrebuild.md): 退后台销毁重建TTS引擎并重读当前段(锚点targetChunk不动),
    // 连根替代旧v2.0.2"后退一格减1"补丁(已删除)。重建与EV快照逻辑统一在TTSManager.onAppBackground单一入口;
    // fire-and-forget: 生命周期回调不await阻塞, 失败兜底只log。
    TTSManager.getInstance().onAppBackground().catch((e: Error) => {
      FileLogger.getInstance().logCritical(TAG, `onBackground: rebuild FAILED: ${e.message}`);
    });
    // 2026-11-19：退后台立刻把章节缓存落盘——原来靠 500ms 去抖，进程在这窗口内被系统杀掉就丢缓存
    ContentCache.getInstance().flushNow();
    FileLogger.getInstance().flushNow();
  }
}
