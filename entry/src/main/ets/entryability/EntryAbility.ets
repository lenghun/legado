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
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'onBackground: app moved to background');
    FileLogger.getInstance().logCritical(TAG, 'onBackground: app entering background — stepBack to prevent lock-screen skip');
    // v2.0.2: onBackground时后退targetChunk一格，防止锁屏onComplete/onStop乱序导致跳段
    const tts = TTSManager.getInstance();
    if (tts.isCurrentlyListening()) {
      tts.stepBack();
      FileLogger.getInstance().logCritical(TAG, `onBackground: stepBack done, targetChunk=${tts.getCurrentChunk()}`);
    } else {
      FileLogger.getInstance().logCritical(TAG, 'onBackground: not listening — no stepBack needed');
    }
    FileLogger.getInstance().flushNow();
  }
}
