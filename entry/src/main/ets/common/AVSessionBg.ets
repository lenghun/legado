import { common, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from './FileLogger';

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
