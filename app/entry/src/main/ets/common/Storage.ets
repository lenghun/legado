import { preferences } from '@kit.ArkData';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'Storage';
const DOMAIN = 0x9901;
const STORE_NAME = 'listenbook';

/**
 * Storage — singleton wrapper for HarmonyOS preferences.
 * Persist book sources, bookshelf, and reading positions.
 */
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
    await this.prefs.putSync(key, value);
    await this.prefs.flush();
  }

  get(key: string, defaultValue: string): string {
    if (!this.prefs) return defaultValue;
    return this.prefs.getSync(key, defaultValue) as string;
  }

  has(key: string): boolean {
    if (!this.prefs) return false;
    return this.prefs.hasSync(key);
  }

  // File-based storage for large data (sources, cache)
  putFile(filename: string, data: string): void {
    if (!this.ctx) return;
    try {
      const path = this.ctx.filesDir + '/' + filename;
      const fd = fileIo.openSync(path, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(fd.fd, data);
      fileIo.closeSync(fd);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'putFile failed: %s', String(e));
    }
  }

  getFile(filename: string, defaultVal: string): string {
    if (!this.ctx) return defaultVal;
    try {
      const path = this.ctx.filesDir + '/' + filename;
      // accessSync throws if file doesn't exist
      fileIo.accessSync(path);
      const fd = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const stat = fileIo.statSync(path);
      if (stat.size === 0) { fileIo.closeSync(fd); return defaultVal; }
      const buf = new ArrayBuffer(stat.size);
      fileIo.readSync(fd.fd, buf);
      fileIo.closeSync(fd);
      const decoder = util.TextDecoder.create('utf-8');
      return decoder.decodeWithStream(new Uint8Array(buf));
    } catch (e) {
      return defaultVal;
    }
  }
}
