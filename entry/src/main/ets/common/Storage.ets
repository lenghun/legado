import { preferences } from '@kit.ArkData';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { TtsEngineType, parseEngineType, engineTypeToString } from './TtsEngineType';

const TAG = 'Storage';
const DOMAIN = 0x9901;
const STORE_NAME = 'listenbook';

/** TTS引擎选择的存储key */
export const KEY_TTS_ENGINE: string = 'tts_engine';

export class Storage {
  private static instance: Storage | null = null;
  private prefs: preferences.Preferences | null = null;
  private ctx: common.UIAbilityContext | null = null;

  private constructor() {}

  static getInstance(): Storage {
    if (!Storage.instance) {
      Storage.instance = new Storage();
    }
    return Storage.instance;
  }

  async init(context: common.UIAbilityContext): Promise<void> {
    this.ctx = context;
    try {
      this.prefs = await preferences.getPreferences(context, STORE_NAME);
      hilog.info(DOMAIN, TAG, 'Storage initialized');
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'Storage init failed: %s', String(e));
    }
  }

  async put(key: string, value: string): Promise<void> {
    if (!this.prefs) return;
    try {
      await this.prefs.putSync(key, value);
      await this.prefs.flush();
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'put failed: %s', String(e));
    }
  }

  get(key: string, defaultValue: string): string {
    if (!this.prefs) return defaultValue;
    try {
      return this.prefs.getSync(key, defaultValue) as string;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'get failed: %s', String(e));
      return defaultValue;
    }
  }

  has(key: string): boolean {
    if (!this.prefs) return false;
    try {
      return this.prefs.hasSync(key);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'has failed: %s', String(e));
      return false;
    }
  }
  putFile(filename: string, data: string): void {
    if (!this.ctx || filename.includes('..') || filename.includes('/')) return;
    const path = this.ctx.filesDir + '/' + filename;
    let fd: fileIo.File | null = null;
    try {
      fd = fileIo.openSync(path, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(fd.fd, data);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'putFile failed: %s', String(e));
    } finally {
      if (fd) { try { fileIo.closeSync(fd); } catch (e) { hilog.error(DOMAIN, TAG, 'closeSync failed: %s', String(e)); } }
    }
  }

  getFile(filename: string, defaultVal: string): string {
    if (!this.ctx || filename.includes('..') || filename.includes('/')) return defaultVal;
    const path = this.ctx.filesDir + '/' + filename;
    let fd: fileIo.File | null = null;
    try {
      fileIo.accessSync(path);
      fd = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(path);
      if (stat.size === 0) { return defaultVal; }
      const buf = new ArrayBuffer(stat.size);
      fileIo.readSync(fd.fd, buf);
      const decoder = util.TextDecoder.create('utf-8');
      return decoder.decodeWithStream(new Uint8Array(buf));
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getFile failed: %s', String(e));
      return defaultVal;
    } finally {
      if (fd) { try { fileIo.closeSync(fd); } catch (e) { hilog.error(DOMAIN, TAG, 'closeSync failed: %s', String(e)); } }
    }
  }

  /**
   * 读取TTS引擎类型，默认为系统TTS。
   */
  getTtsEngine(): TtsEngineType {
    return parseEngineType(this.get(KEY_TTS_ENGINE, '0'));
  }

  /**
   * 持久化TTS引擎类型。
   */
  async putTtsEngine(type: TtsEngineType): Promise<void> {
    await this.put(KEY_TTS_ENGINE, engineTypeToString(type));
  }
}
