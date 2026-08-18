import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';
import { BookSourceEngine, BookSource } from './BookSourceEngine';
import { parseSourceCode as parseSourceCodeImpl } from './SourceParser';

// Re-export BookSource so existing `import { BookSource } from './BookSourceManager'` still works
// (single source of truth now in BookSourceEngine — was duplicated here pre-refactor)
export { BookSource };
export type { ImportResult };

/** Result of importing sources from a URL. error is '' on success. */
interface ImportResult {
  sources: BookSource[];
  error: string;
}

/** Specific error when fetched content is not a valid book source format. */
const ERR_INVALID_FORMAT = '书源格式不对，请检查URL或内容';
/** Error when URL is not a valid http(s) URL. */
const ERR_INVALID_URL = '请输入有效的http(s)://URL';
const TAG = 'BookSourceManager';
const DOMAIN = 0x9901;
const CHECK_TIMEOUT = 10000;
const DEFAULT_UA = 'Mozilla/5.0 (Linux; Android 12; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

/** Result of URL validation. error is '' when valid. */
export interface UrlValidationResult {
  valid: boolean;
  error: string;
}

/**
 * Pure function: validate an import URL.
 * Returns { valid, error } — error is '' when valid.
 * BUG-005 guard: non-http(s) URLs, empty strings, and whitespace-only
 * strings are rejected with a clear error message.
 */
export function isValidImportUrl(url: string): UrlValidationResult {
  const trimmed = url.trim();
  if (trimmed.length === 0) {
    const fail: UrlValidationResult = { valid: false, error: ERR_INVALID_URL };
    return fail;
  }
  if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
    const fail: UrlValidationResult = { valid: false, error: ERR_INVALID_URL };
    return fail;
  }
  // Must have at least a domain after the scheme (e.g. "https://example.com").
  const afterScheme = trimmed.startsWith('https://') ? trimmed.slice(8) : trimmed.slice(7);
  if (afterScheme.length === 0 || afterScheme.startsWith('/')) {
    const fail: UrlValidationResult = { valid: false, error: ERR_INVALID_URL };
    return fail;
  }
  const result: UrlValidationResult = { valid: true, error: '' };
  return result;
}

/** BookSourceManager — 独立模块，管理书源生命周期。导入/删除/校验/查询。 */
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

  parseSourceCode(code: string): BookSource | null {
    return parseSourceCodeImpl(code);
  }

  private importProgressCallback: ((current: number, total: number) => void) | null = null;

  onImportProgress(cb: (current: number, total: number) => void): void {
    this.importProgressCallback = cb;
  }

  async importFromUrl(url: string): Promise<ImportResult> {
    const fail: ImportResult = { sources: [], error: ERR_INVALID_FORMAT };
    const ok = (s: BookSource[]): ImportResult => ({ sources: s, error: '' });
    // BUG-005: validate URL format before any network call.
    const urlCheck = isValidImportUrl(url);
    if (!urlCheck.valid) {
      return { sources: [], error: urlCheck.error };
    }
    try {
      const code = await this.fetchUrl(url);
      if (!code || code.trim().length < 10) {
        return { sources: [], error: '获取内容为空或内容过短，请检查URL' };
      }
      const trimmed = code.trimStart();
      const processItems = async (items: Object[]): Promise<BookSource[]> => {
        const imported: BookSource[] = [];
        const total = items.length;
        for (let i = 0; i < items.length; i++) {
          if (this.importProgressCallback) this.importProgressCallback(i, total);
          const obj = items[i] as Record<string, Object>;
          const dlUrl = obj['downloadUrl'] as string;
          if (dlUrl) {
            try {
              const sc = await this.fetchUrl(dlUrl);
              if (sc && sc.trim().length > 10) {
                const src = this.parseSourceCode(sc);
                if (src) { this.addSource(src); imported.push(src); continue; }
              }
            } catch (e) {
              hilog.error(DOMAIN, TAG, 'Fetch source fail %s: %s', dlUrl, String(e));
            }
          }
          const src = this.parseSourceCode(JSON.stringify(items[i]));
          if (src) { this.addSource(src); imported.push(src); }
        }
        if (this.importProgressCallback) this.importProgressCallback(total, total);
        return imported;
      };
      if (trimmed.startsWith('[')) {
        let arr: Object[];
        try { arr = JSON.parse(trimmed) as Object[]; } catch (e) { return fail; }
        if (arr.length === 0) return fail;
        const imp = await processItems(arr);
        return imp.length > 0 ? ok(imp) : fail;
      }
      if (trimmed.startsWith('{')) {
        let obj: Record<string, Object>;
        try { obj = JSON.parse(trimmed) as Record<string, Object>; } catch (e) { return fail; }
        if (obj['sources']) {
          const arr = obj['sources'] as Object[];
          if (arr.length === 0) return fail;
          const imp = await processItems(arr);
          return imp.length > 0 ? ok(imp) : fail;
        }
        const src = this.parseSourceCode(code);
        if (!src) return fail;
        this.addSource(src);
        return ok([src]);
      }
      const src = this.parseSourceCode(code);
      if (!src) return fail;
      this.addSource(src);
      return ok([src]);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'Import failed: %s', String(e));
      return { sources: [], error: '导入失败: ' + String(e) };
    }
  }

  /** 校验单个书源：10s超时搜索测试 */
  async checkSource(url: string): Promise<boolean> {
    const source = this.getSource(url);
    if (!source) return false;
    // BUG-002 rootA fix: removed false rejection of Legado JSON sources.
    // Previously, code that starts with '{' but lacks @name/function was
    // incorrectly treated as invalid — but Legado JSON is a legitimate
    // source format (uses bookSourceName/bookSourceUrl, not @name/@url).
    try {
      const timeout = new Promise<boolean>((resolve) => setTimeout(() => resolve(false), CHECK_TIMEOUT));
      const test = this.engine.search(source.code, '测试', 1).then((r) => r.length > 0);
      const available = await Promise.race([test, timeout]);
      source.available = available;
      source.lastCheckTime = Date.now();
      this.save();
      return available;
    } catch (e) {
      source.available = false;
      source.lastCheckTime = Date.now();
      this.save();
      return false;
    }
  }

  /** 批量校验所有源 — 串行 */
  async checkAllSources(): Promise<void> {
    for (const s of this.sources) await this.checkSource(s.url);
    hilog.info(DOMAIN, TAG, 'All checked: %d available', this.getEnabledCount());
  }

  private async fetchUrl(url: string): Promise<string> {
    if (!url.startsWith('http://') && !url.startsWith('https://')) return '';
    const httpRequest = http.createHttp();
    try {
      const response = await httpRequest.request(url, {
        method: http.RequestMethod.GET,
        header: { 'User-Agent': DEFAULT_UA } as Record<string, string>,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 15000, readTimeout: 15000,
      });
      const result = response.result as string;
      hilog.info(DOMAIN, TAG, 'fetchUrl OK: %s, len=%d', url, result.length);
      return result;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'fetchUrl FAIL: %s', url);
      return '';
    } finally {
      httpRequest.destroy();
    }
  }
}
