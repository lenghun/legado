import { textToSpeech } from '@kit.CoreSpeechKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';
import type { TTSManager } from './TTSManager';

const TAG = 'VoiceSelector';
const DOMAIN = 0x9902;

/**
 * VoiceSelector — owns TTS voice selection (person) + engine creation.
 * Extracted from TTSManager for single-responsibility files.
 * The engine instance itself lives in TTSManager; VoiceSelector only
 * creates engines and exposes person/voice queries.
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
      // 清除之前切换失败的无效 person 值
      if (this.person !== 0) {
        hilog.warn(DOMAIN, TAG, '[loadSaved] person=%d 非默认，清除回0', this.person);
        this.person = 0;
        Storage.getInstance().put('tts_person', '0');
        Storage.getInstance().put('tts_person_desc', '默认');
      }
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
      hilog.info(DOMAIN, TAG, '[createEngine] OK — engine created');
      return engine;
    } catch (e) {
      hilog.error(DOMAIN, TAG, '[createEngine] FAILED: %s', String(e));
      // 如果 person 非 0，回退到默认 person=0 重试
      if (this.person !== 0) {
        hilog.info(DOMAIN, TAG, '[createEngine] retry with person=0 (default)');
        this.person = 0;
        Storage.getInstance().put('tts_person', '0');
        Storage.getInstance().put('tts_person_desc', '默认');
        const fallbackParams: textToSpeech.CreateEngineParams = {
          language: 'zh-CN', person: 0, online: 1,
          extraParams: { 'style': 'interaction-broadcast', 'locate': 'CN', 'name': 'EngineName' } as Record<string, Object>,
        };
        try {
          const engine = await textToSpeech.createEngine(fallbackParams);
          hilog.info(DOMAIN, TAG, '[createEngine] OK with person=0 (fallback)');
          return engine;
        } catch (e2) {
          hilog.error(DOMAIN, TAG, '[createEngine] fallback FAILED: %s', String(e2));
          throw new Error(String(e2));
        }
      }
      throw new Error(String(e));
    }
  }

  /** Query system-available TTS voices. */
  async listVoices(engine: textToSpeech.TextToSpeechEngine | null): Promise<textToSpeech.VoiceInfo[]> {
    if (!engine) return [];
    try {
      const query: textToSpeech.VoiceQuery = { requestId: 'voice-query-' + Date.now(), online: 1 };
      return await engine.listVoices(query);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'listVoices failed: %s', String(e));
      return [];
    }
  }

  /** Switch TTS voice — requires recreating the engine. mgr.recreateEngine() handles that. */
  async setPerson(mgr: TTSManager, personId: number, description: string): Promise<void> {
    hilog.info(DOMAIN, TAG, '[setPerson] start: person=%d desc=%s isPlaying=%s', personId, description, String(mgr.isCurrentlyPlaying()));
    this.person = personId;
    Storage.getInstance().put('tts_person', String(personId));
    Storage.getInstance().put('tts_person_desc', description);
    hilog.info(DOMAIN, TAG, '[setPerson] saved to storage — person=%d', personId);
    if (mgr.isCurrentlyPlaying()) {
      hilog.info(DOMAIN, TAG, '[setPerson] pausing current playback...');
      mgr.pause();
      hilog.info(DOMAIN, TAG, '[setPerson] paused');
    }
    hilog.info(DOMAIN, TAG, '[setPerson] calling recreateEngine...');
    await mgr.recreateEngine();
    hilog.info(DOMAIN, TAG, '[setPerson] recreateEngine done — person=%d', personId);
  }
}
