import { common, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from '@audiobook/shared-infra';

const TAG = 'AVSessionBg';
const DOMAIN = 0x9902;

export interface BgStateHolder {
  isBgRunning: boolean;
  context: common.UIAbilityContext | null;
}

export async function startBackground(holder: BgStateHolder): Promise<boolean> {
  if (holder.isBgRunning || !holder.context) return true;
  try {
    const wantAgentInfo: wantAgent.WantAgentInfo = {
      wants: [{ bundleName: 'com.opensource.audiobook', abilityName: 'EntryAbility' }],
      operationType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
    };
    const agent = await wantAgent.getWantAgent(wantAgentInfo);
    await backgroundTaskManager.startBackgroundRunning(
      holder.context, backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, agent
    );
    holder.isBgRunning = true;
    return true;
  } catch (e) {
    const err = e as BusinessError;
    if (err.code === 9800005) {
      // 9800005 = 长时任务已申请过(重复申请被拒)——视为已在保护中,非失败
      FileLogger.getInstance().log(TAG, 'startBackground: 9800005 already applied — treat as held');
      holder.isBgRunning = true;
      return true;
    }
    hilog.error(DOMAIN, TAG, 'startBackground failed: code=%d msg=%s', err.code, err.message);
    FileLogger.getInstance().logCritical(TAG, `startBackground failed: code=${err.code} msg=${err.message}`);
    holder.isBgRunning = false;
    return false;
  }
}

export async function stopBackground(holder: BgStateHolder): Promise<void> {
  if (!holder.isBgRunning || !holder.context) return;
  try {
    await backgroundTaskManager.stopBackgroundRunning(holder.context);
    holder.isBgRunning = false;
  } catch (e) {
    hilog.error(DOMAIN, TAG, 'stopBackground failed: %s', String(e));
    FileLogger.getInstance().logCritical(TAG, `stopBackground failed: ${String(e)}`);
  }
  FileLogger.getInstance().log(TAG, `stopBackground isBgRunning=${holder.isBgRunning}`);
}

// ===== 挂起监听(官方缓冲通道, API 20+) =====
// 官方文档: 注册continuousTaskSuspend后,系统检测到"无有效音频播放"时不会直接取消长时任务,
// 而是标记暂停态并回调通知app——app可立即恢复播放状态触发系统复检,阻断"挂起→取消→杀进程"链路
let suspendListenerRegistered = false;

export function registerSuspendListener(onSuspend: (uid: number) => void): void {
  if (suspendListenerRegistered) return;
  try {
    backgroundTaskManager.on('continuousTaskSuspend', (data: backgroundTaskManager.ContinuousTaskSuspendInfo) => {
      FileLogger.getInstance().logCritical(TAG, `continuousTaskSuspend: taskId=${data.continuousTaskId} suspendState=${data.suspendState} reason=${data.suspendReason}`);
      // 事件溯源: 长时任务被挂起记ST（suspendState=false是恢复通知,不记SUSPENDED防时间线倒挂）
      if (data.suspendState === true) {
        FileLogger.getInstance().logEvent('ST', 'ANY', 'SUSPENDED', 'SYSTEM',
          `taskSuspend_reason${data.suspendReason}`, `taskId=${data.continuousTaskId}`);
      }
      onSuspend(data.continuousTaskId);
    });
    suspendListenerRegistered = true;
    FileLogger.getInstance().log(TAG, 'continuousTaskSuspend listener registered OK');
  } catch (e) {
    const err = e as BusinessError;
    // 801=设备不支持该API, 202=非系统应用被拒——都只记日志不崩
    hilog.error(DOMAIN, TAG, 'registerSuspendListener failed: code=%d msg=%s', err.code, err.message);
    FileLogger.getInstance().logCritical(TAG, `registerSuspendListener failed: code=${err.code} msg=${err.message}`);
  }
}
