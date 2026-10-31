import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { notificationManager } from '@kit.NotificationKit';
import { FileLogger } from '../common/FileLogger';
import { TTSManager } from '../common/TTSManager';

const DOMAIN = 0x9900;
const TAG = 'EntryAbility';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'onCreate: launchReason=%d', launchParam.launchReason);
    FileLogger.getInstance().init(this.context.filesDir);
    FileLogger.getInstance().log(TAG, `onCreate: launchReason=${launchParam.launchReason}`);
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'onCreate: setColorMode failed: %{public}s', JSON.stringify(err));
    }
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'onDestroy: app being killed');
    FileLogger.getInstance().logCritical(TAG, 'onDestroy: app being killed');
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
    FileLogger.getInstance().logEvent('EV', 'onForeground', '', 'LIFECYCLE', 'onForeground',
      `isListening=${fgTts.isCurrentlyListening()} chunk=${fgTts.getCurrentChunk()}/${fgTts.getTotalChunks()}`);
    // 回前台健康检查已删（20号, 2026-10-30用户拍板）：退后台已销毁重建引擎(17号)，回前台无需再检；引擎真哑由 startWatchdog(14号) 兜底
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
    FileLogger.getInstance().flushNow();
  }
}
