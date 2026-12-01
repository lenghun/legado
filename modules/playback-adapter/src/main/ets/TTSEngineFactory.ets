import { textToSpeech } from '@kit.CoreSpeechKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from '@audiobook/shared-infra';

const TAG = 'TTSManager';
const DOMAIN = 0x9902;

/** 系统 TTS 引擎创建参数集中在此，避免 TTSManager 直接散落 CoreSpeechKit 初始化细节。 */
export async function createSystemEngine(): Promise<textToSpeech.TextToSpeechEngine> {
  hilog.info(DOMAIN, TAG, '[createSystemEngine] language=zh-CN person=0');
  const initParams: textToSpeech.CreateEngineParams = {
    language: 'zh-CN', person: 0, online: 1,
    extraParams: { 'style': 'interaction-broadcast', 'locate': 'CN' } as Record<string, Object>,
  };
  try {
    const engine = await textToSpeech.createEngine(initParams);
    FileLogger.getInstance().log(TAG, `[createSystemEngine] engine created, extraParams=${JSON.stringify(initParams.extraParams)}`);
    hilog.info(DOMAIN, TAG, '[createSystemEngine] OK');
    return engine;
  } catch (e) {
    hilog.error(DOMAIN, TAG, '[createSystemEngine] FAILED: %s', String(e));
    FileLogger.getInstance().logCritical(TAG, `[createSystemEngine] FAILED: ${String(e)}`);
    throw new Error(String(e));
  }
}
