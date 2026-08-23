import { Storage } from './Storage';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { TtsEngineType, parseEngineType, engineTypeName } from './TtsEngineType';

/**
 * VoiceSelector — TTS引擎选择器
 *
 * 原 person/listVoices/downloadVoice 逻辑已删除。
 * 现在只管理引擎类型（系统TTS / MultiTTS转发器）。
 *
 * 引擎创建逻辑已移入 TTSManager（createSystemEngine / MultiTtsEngine.speakChunk）。
 * 本类只负责读取/持久化用户选择的引擎类型。
 */

const TAG = 'VoiceSelector';
const DOMAIN = 0x9902;
const ENGINE_KEY = 'tts_engine';

export class VoiceSelector {
  private static instance: VoiceSelector | null = null;
  private engineType: TtsEngineType = TtsEngineType.SYSTEM;

  private constructor() {}

  static getInstance(): VoiceSelector {
    if (!VoiceSelector.instance) { VoiceSelector.instance = new VoiceSelector(); }
    return VoiceSelector.instance;
  }

  /**
   * 从Storage加载保存的引擎类型。
   * 默认为系统TTS。
   */
  loadSaved(): TtsEngineType {
    try {
      const saved = Storage.getInstance().get(ENGINE_KEY, '0');
      this.engineType = parseEngineType(saved);
    } catch (e) {
      this.engineType = TtsEngineType.SYSTEM;
    }
    hilog.info(DOMAIN, TAG, '[loadSaved] engineType=%s', engineTypeName(this.engineType));
    return this.engineType;
  }

  /**
   * 获取当前引擎类型。
   */
  getEngineType(): TtsEngineType { return this.engineType; }

  /**
   * 设置引擎类型并持久化。
   */
  setEngineType(type: TtsEngineType): void {
    this.engineType = type;
    Storage.getInstance().put(ENGINE_KEY, type === TtsEngineType.MULTITTS ? '1' : '0');
    hilog.info(DOMAIN, TAG, '[setEngineType] type=%s', engineTypeName(type));
  }
}
