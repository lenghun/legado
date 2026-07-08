import { preferences } from '@kit.ArkData';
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

  private constructor() {}

  static getInstance(): Storage {
    if (!Storage.instance) {
      Storage.instance = new Storage();
    }
    return Storage.instance;
  }

  async init(context: common.UIAbilityContext): Promise<void> {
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
}
