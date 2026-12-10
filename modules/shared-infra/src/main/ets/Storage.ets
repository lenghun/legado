import { preferences } from '@kit.ArkData';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { pickLegacyPrefKeys } from './MaintenanceFlow';

const TAG = 'Storage';
const DOMAIN = 0x9901;
const STORE_NAME = 'listenbook';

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

  /** 全量偏好快照，供配置备份使用。本项目所有配置都经 put(string) 写入，非字符串值忽略。 */
  async snapshot(): Promise<Record<string, string>> {
    const out: Record<string, string> = {};
    if (!this.prefs) return out;
    try {
      const all: Record<string, Object> = await this.prefs.getAll() as Record<string, Object>;
      const keys: string[] = Object.keys(all);
      for (let i = 0; i < keys.length; i++) {
        const value: Object = all[keys[i]];
        if (typeof value === 'string') out[keys[i]] = value as string;
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'snapshot failed: %s', String(e));
    }
    return out;
  }

  /** 恢复备份时一次写入、一次 flush，避免上百个键逐条落盘。 */
  async putBatch(values: Record<string, string>): Promise<void> {
    if (!this.prefs) return;
    try {
      const keys: string[] = Object.keys(values);
      for (let i = 0; i < keys.length; i++) {
        this.prefs.putSync(keys[i], values[keys[i]]);
      }
      await this.prefs.flush();
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'putBatch failed: %s', String(e));
    }
  }

  /**
   * 清理历史版本遗留的 preferences 死键（2026-11-02 存储审计）。
   * 实测：preferences 660KB 里 357KB 是 search_cache_ 与 switch_source_cache_ 这两类前缀的键，
   * 当前代码已零引用，但每次 put/flush 都会把这坨垃圾整体重写一遍 → 清掉即减去 54% 写放大。
   * 只删明确登记的遗留键，不碰未知键（避免误删将来新增的配置）。
   */
  async purgeLegacyKeys(): Promise<number> {
    if (!this.prefs) return 0;
    try {
      const all = await this.prefs.getAll();
      const doomed = pickLegacyPrefKeys(Object.keys(all));
      if (doomed.length === 0) return 0;
      for (let i = 0; i < doomed.length; i++) {
        this.prefs.deleteSync(doomed[i]);
      }
      await this.prefs.flush();
      hilog.info(DOMAIN, TAG, 'purged %{public}d legacy pref keys', doomed.length);
      return doomed.length;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'purgeLegacyKeys failed: %s', (e as Error).message);
      return 0;
    }
  }

  delete(key: string): void {
    if (!this.prefs) return;
    try {
      this.prefs.deleteSync(key);
      this.prefs.flush();
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'delete failed: %s', String(e));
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
    const tmpPath = path + '.tmp';
    let fd: fileIo.File | null = null;
    try {
      fd = fileIo.openSync(tmpPath, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(fd.fd, data);
      fileIo.fsyncSync(fd.fd);
      fileIo.closeSync(fd);
      fd = null;
      fileIo.renameSync(tmpPath, path);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'putFile failed: %s', String(e));
      try { fileIo.unlinkSync(tmpPath); } catch (ignored) { /* 首次写入失败时临时文件可能不存在 */ }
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
      const readLen = fileIo.readSync(fd.fd, buf);
      const decoder = util.TextDecoder.create('utf-8');
      return decoder.decodeWithStream(new Uint8Array(buf.slice(0, readLen)));
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getFile failed: %s', String(e));
      return defaultVal;
    } finally {
      if (fd) { try { fileIo.closeSync(fd); } catch (e) { hilog.error(DOMAIN, TAG, 'closeSync failed: %s', String(e)); } }
    }
  }
}
