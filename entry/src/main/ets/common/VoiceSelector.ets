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
    } catch (e) { this.person = 0; }
    return this.person;
  }

  getPerson(): number { return this.person; }

  /** Create a TTS engine with the currently selected person. */
  async createEngine(): Promise<textToSpeech.TextToSpeechEngine> {
    const initParams: textToSpeech.CreateEngineParams = {
      language: 'zh-CN', person: this.person, online: 1,
      extraParams: { 'style': 'interaction-broadcast', 'locate': 'CN', 'name': 'EngineName' } as Record<string, Object>,
    };
    return await textToSpeech.createEngine(initParams);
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
    this.person = personId;
    Storage.getInstance().put('tts_person', String(personId));
    Storage.getInstance().put('tts_person_desc', description);
    hilog.info(DOMAIN, TAG, 'setPerson: person=%d desc=%s — will recreate engine', personId, description);
    if (mgr.isCurrentlyPlaying()) { mgr.pause(); }
    await mgr.recreateEngine();
  }
}
