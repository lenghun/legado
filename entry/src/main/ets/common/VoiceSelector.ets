import { textToSpeech } from '@kit.CoreSpeechKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Storage } from './Storage';

const TAG = 'VoiceSelector';
const DOMAIN = 0x9902;

/**
 * VoiceSelector — owns TTS engine creation.
 * Voice switching removed: HarmonyOS listVoices returns person IDs that
 * createEngine rejects with 1002300003. Using system default (person=0).
 */
export class VoiceSelector {
  private static instance: VoiceSelector | null = null;
  private person: number = 0;

  private constructor() {}

  static getInstance(): VoiceSelector {
    if (!VoiceSelector.instance) { VoiceSelector.instance = new VoiceSelector(); }
    return VoiceSelector.instance;
  }

  /** Load saved person from storage. Returns the person id. */
  loadSaved(): number {
    try {
      const savedPerson = Storage.getInstance().get('tts_person', '0');
      this.person = parseInt(savedPerson) || 0;
    } catch (e) { this.person = 0; }
    return this.person;
  }

  getPerson(): number { return this.person; }

  /** Create a TTS engine with the currently selected person. */
  async createEngine(): Promise<textToSpeech.TextToSpeechEngine> {
    hilog.info(DOMAIN, TAG, '[createEngine] person=%d language=zh-CN', this.person);
    const initParams: textToSpeech.CreateEngineParams = {
      language: 'zh-CN', person: this.person, online: 1,
      extraParams: { 'style': 'interaction-broadcast', 'locate': 'CN', 'name': 'EngineName' } as Record<string, Object>,
    };
    try {
      const engine = await textToSpeech.createEngine(initParams);
      hilog.info(DOMAIN, TAG, '[createEngine] OK — engine created person=%d', this.person);
      return engine;
    } catch (e) {
      const err = e as BusinessError;
      hilog.error(DOMAIN, TAG, '[createEngine] FAILED: code=%d msg=%s', err.code, err.message);
      // 回退到 person=0 重试
      if (this.person !== 0) {
        hilog.info(DOMAIN, TAG, '[createEngine] retry with person=0 (default)');
        this.person = 0;
        Storage.getInstance().put('tts_person', '0');
        const fallbackParams: textToSpeech.CreateEngineParams = {
          language: 'zh-CN', person: 0, online: 1,
          extraParams: { 'style': 'interaction-broadcast', 'locate': 'CN', 'name': 'EngineName' } as Record<string, Object>,
        };
        const engine = await textToSpeech.createEngine(fallbackParams);
        hilog.info(DOMAIN, TAG, '[createEngine] OK with person=0 (fallback)');
        return engine;
      }
      throw new Error(`TTS引擎初始化失败(code=${err.code})`);
    }
  }
}
