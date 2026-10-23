import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { notificationManager } from '@kit.NotificationKit';
import { FileLogger } from '../common/FileLogger';
import { TTSManager, TtsMachineState } from '../common/TTSManager';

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
    // 2026-10-23兜底: 后台音频回调被系统冻结时, TTS表面SPEAKING实际已死。
    // 回前台后若isListening=true, 用短延时检查引擎活性——3秒内无新回调则强制重读当前段。
    // onBackground已stepBack后退一段, 重读正好落在用户听到的位置, 不跳段不重读整页。
    if (fgTts.isCurrentlyListening()) {
      setTimeout(() => {
        try {
          if (fgTts.isCurrentlyListening()) {
            const st = fgTts.getMachineState();
            FileLogger.getInstance().logCritical(TAG, `[fgHealthCheck] state=${st} — force re-speak current chunk if stuck`);
            if (st === TtsMachineState.SPEAKING) { // SPEAKING且3秒无onComplete推进 → 视为冻结, 停稳后重读当前段
              fgTts.forceRefresh();
            }
          }
        } catch (e) {
          FileLogger.getInstance().logCritical(TAG, `[fgHealthCheck] failed: ${String(e)}`);
        }
      }, 3000) as number;
    }
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'onBackground: app moved to background');
    FileLogger.getInstance().logCritical(TAG, 'onBackground: app entering background — stepBack to prevent lock-screen skip');
    // v2.0.2: onBackground时后退targetChunk一格，防止锁屏onComplete/onStop乱序导致跳段
    const tts = TTSManager.getInstance();
    if (tts.isCurrentlyListening()) {
      tts.stepBack();
      FileLogger.getInstance().logCritical(TAG, `onBackground: stepBack done, targetChunk=${tts.getCurrentChunk()}`);
      // 事件溯源: 后台快照EV（不变迁仅快照,设计§5最后一行 onBackground_snapshot）
      FileLogger.getInstance().logEvent('EV', 'onBackground_snapshot', '', 'LIFECYCLE', 'onBackground',
        `isListening=true chunk=${tts.getCurrentChunk()}/${tts.getTotalChunks()}`);
    } else {
      FileLogger.getInstance().logCritical(TAG, 'onBackground: not listening — no stepBack needed');
    }
    FileLogger.getInstance().flushNow();
  }
}
