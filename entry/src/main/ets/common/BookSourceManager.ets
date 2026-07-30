import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';
import { BookSourceEngine } from './BookSourceEngine';

const TAG = 'BookSourceManager';
const DOMAIN = 0x9901;
const KEY = 'sources';
const CHECK_TIMEOUT = 10000; // ponytail: was 3000 — engine.search internally awaits readyPromise (~2s bridge load), so 3s budget left only ~1s for real network (needs 1-2s) → intermittent false FAIL. 10s matches documented search timeout; upgrade path: await engine.ready before starting the race.
const DEFAULT_UA = 'Mozilla/5.0 (Linux; Android 12; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

export interface BookSource {
  name: string;
  url: string;
  code: string;
  enabled: boolean;
  available: boolean;
  lastCheckTime: number;
}

/**
 * BookSourceManager — 独立模块，管理书源生命周期。
 * 导入/删除/校验/查询。无硬编码源。
 */
export class BookSourceManager {
  private static instance: BookSourceManager | null = null;
  private sources: BookSource[] = [];
  private engine: BookSourceEngine = BookSourceEngine.getInstance();

  private constructor() {}

  static getInstance(): BookSourceManager {
    if (!BookSourceManager.instance) {
      BookSourceManager.instance = new BookSourceManager();
    }
    return BookSourceManager.instance;
  }

  load(): void {
    const json = Storage.getInstance().getFile('sources.json', '[]');
    try {
      this.sources = JSON.parse(json) as BookSource[];
      hilog.info(DOMAIN, TAG, 'Loaded %d sources', this.sources.length);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'Load failed: %s', String(e));
      this.sources = [];
    }
  }

  private save(): void {
    Storage.getInstance().putFile('sources.json', JSON.stringify(this.sources));
  }

  getSources(): BookSource[] {
    return this.sources.filter(s => s.enabled);
  }

  getAllSources(): BookSource[] {
    return this.sources;
  }

  getEnabledCount(): number {
    return this.sources.filter(s => s.enabled).length;
  }

  getSource(url: string): BookSource | null {
    return this.sources.find(s => s.url === url) || null;
  }

  getSourceCode(url: string): string {
    const s = this.getSource(url);
    return s ? s.code : '';
  }

  addSource(source: BookSource): void {
    const idx = this.sources.findIndex(s => s.url === source.url && source.url !== '');
    if (idx >= 0) {
      this.sources[idx] = source;
    } else {
      this.sources.push(source);
    }
    this.save();
  }

  removeSource(url: string): void {
    this.sources = this.sources.filter(s => s.url !== url);
    this.save();
    hilog.info(DOMAIN, TAG, 'Removed: %s, remaining: %d', url, this.sources.length);
  }

  toggleSource(url: string): void {
    const s = this.sources.find(s => s.url === url);
    if (s) {
      s.enabled = !s.enabled;
      this.save();
    }
  }

  parseSourceCode(code: string): BookSource {
    const trimmed = code.trimStart();
    if (trimmed.startsWith('{')) {
      try {
        const src = JSON.parse(trimmed) as Record<string, Object>;
        return {
          name: (src['bookSourceName'] as string) || (src['name'] as string) || 'Unknown',
          url: (src['bookSourceUrl'] as string) || (src['url'] as string) || '',
          code: trimmed,
          enabled: true,
          available: true,
          lastCheckTime: 0,
        };
      } catch (e) {
        hilog.error(DOMAIN, TAG, 'Parse Legado JSON failed: %s', String(e));
      }
    }
    // Tauri .js format
    const nameMatch = code.match(/@name\s+(.+)/);
    const urlMatch = code.match(/@url\s+(.+)/);
    return {
      name: nameMatch ? nameMatch[1].trim() : 'Unknown',
      url: urlMatch ? urlMatch[1].trim() : '',
      code: code,
      enabled: true,
      available: true,
      lastCheckTime: 0,
    };
  }

  private importProgressCallback: ((current: number, total: number) => void) | null = null;

  onImportProgress(cb: (current: number, total: number) => void): void {
    this.importProgressCallback = cb;
  }

  async importFromUrl(url: string): Promise<BookSource[]> {
    try {
      const code = await this.fetchUrl(url);
      if (!code || code.length < 10) return [];
      const trimmed = code.trimStart();

      const processItems = async (items: Object[]): Promise<BookSource[]> => {
        const imported: BookSource[] = [];
        const total = items.length;
        for (let i = 0; i < items.length; i++) {
          const obj = items[i] as Record<string, Object>;
          if (this.importProgressCallback) {
            this.importProgressCallback(i, total);
          }
          const downloadUrl = obj['downloadUrl'] as string;
          if (downloadUrl) {
            try {
              const srcCode = await this.fetchUrl(downloadUrl);
              if (srcCode && srcCode.length > 10) {
                const source = this.parseSourceCode(srcCode);
                if (source.url) {
                  this.addSource(source);
                  imported.push(source);
                  continue;
                }
              }
            } catch (e) {
              hilog.error(DOMAIN, TAG, 'Failed to fetch source from %s: %s', downloadUrl, String(e));
            }
          }
          const srcCode = JSON.stringify(items[i]);
          const source = this.parseSourceCode(srcCode);
          if (source.url) {
            this.addSource(source);
            imported.push(source);
          }
        }
        if (this.importProgressCallback) {
          this.importProgressCallback(total, total);
        }
        return imported;
      };

      if (trimmed.startsWith('[')) {
        const arr = JSON.parse(trimmed) as Object[];
        const imported = await processItems(arr);
        hilog.info(DOMAIN, TAG, 'Imported %d from collection (array)', imported.length);
        return imported;
      }
      if (trimmed.startsWith('{')) {
        const obj = JSON.parse(trimmed) as Record<string, Object>;
        if (obj['sources']) {
          const arr = obj['sources'] as Object[];
          const imported = await processItems(arr);
          hilog.info(DOMAIN, TAG, 'Imported %d from collection (object)', imported.length);
          return imported;
        }
      }
      const source = this.parseSourceCode(code);
      this.addSource(source);
      hilog.info(DOMAIN, TAG, 'Import OK: %s', source.name);
      return [source];
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'Import failed: %s', String(e));
      return [];
    }
  }

  /** 校验单个书源：10s超时搜索测试 */
  async checkSource(url: string): Promise<boolean> {
    const source = this.getSource(url);
    if (!source) return false;
    // Guard: reject metadata-as-code (JSON without @name/function = not executable JS)
    const code = source.code.trimStart();
    if (code.startsWith('{') && !code.includes('@name') && !code.includes('function')) {
      hilog.error(DOMAIN, TAG, 'Check %s: SKIP — source.code is metadata not JS', source.name);
      source.available = false;
      source.lastCheckTime = Date.now();
      this.save();
      return false;
    }
    try {
      const timeout = new Promise<boolean>((resolve) => setTimeout(() => resolve(false), CHECK_TIMEOUT));
      const test = this.engine.search(source.code, '测试', 1).then((results) => {
        return results.length > 0;
      });
      const available = await Promise.race([test, timeout]);
      source.available = available;
      source.lastCheckTime = Date.now();
      this.save();
      hilog.info(DOMAIN, TAG, 'Check %s: %s', source.name, available ? 'OK' : 'FAIL');
      return available;
    } catch (e) {
      source.available = false;
      source.lastCheckTime = Date.now();
      this.save();
      return false;
    }
  }

  /** 批量校验所有源 — 并行，每个3s超时 */
  async checkAllSources(): Promise<void> {
    const promises = this.sources.map(s => this.checkSource(s.url));
    await Promise.all(promises);
    hilog.info(DOMAIN, TAG, 'All sources checked: %d available', this.getEnabledCount());
  }

  private async fetchUrl(url: string): Promise<string> {
    const httpRequest = http.createHttp();
    try {
      const response = await httpRequest.request(url, {
        method: http.RequestMethod.GET,
        header: { 'User-Agent': DEFAULT_UA } as Record<string, string>,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 15000,
        readTimeout: 15000,
      });
      const result = response.result as string;
      hilog.info(DOMAIN, TAG, 'fetchUrl OK: %s, len=%d', url, result.length);
      return result;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'fetchUrl FAIL: %s err=%s', url, JSON.stringify(e).substring(0, 200));
      return '';
    } finally {
      httpRequest.destroy();
    }
  }
}
