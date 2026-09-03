import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';
import { BookSourceEngine, BookSource } from './BookSourceEngine';
import { parseSourceCode as parseSourceCodeImpl } from './SourceParser';
export { BookSource };
export type { ImportResult };

interface ImportResult {
  sources: BookSource[];
  error: string;
}

const ERR_INVALID_FORMAT = '书源格式不对，请检查URL或内容';
const ERR_INVALID_URL = '请输入有效的http(s)://URL';
const TAG = 'BookSourceManager';
const DOMAIN = 0x9901;
const CHECK_TIMEOUT = 10000;
const DEFAULT_UA = 'Mozilla/5.0 (Linux; Android 12; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

export interface UrlValidationResult {
  valid: boolean;
  error: string;
}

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
  const afterScheme = trimmed.startsWith('https://') ? trimmed.slice(8) : trimmed.slice(7);
  if (afterScheme.length === 0 || afterScheme.startsWith('/')) {
    const fail: UrlValidationResult = { valid: false, error: ERR_INVALID_URL };
    return fail;
  }
  const result: UrlValidationResult = { valid: true, error: '' };
  return result;
}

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

  // P0-4: 批量导入用 — 只入内存不落盘，导入完成后调 save() 一次性写入。
  // 1339 源合集逐个 addSource 是 O(n²) 落盘，批量模式把落盘压到 1 次。
  addSourceNoSave(source: BookSource): void {
    const idx = this.sources.findIndex(s => s.url === source.url && source.url !== '');
    if (idx >= 0) {
      this.sources[idx] = source;
    } else {
      this.sources.push(source);
    }
  }

  saveNow(): void {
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

  // P0-2: 章节校验失败时把源标记为不可用（供 fallback 决策与 UI 降权展示）
  markSourceUnavailable(url: string): void {
    if (!url) return;
    const s = this.sources.find(s => s.url === url);
    if (s && s.available) {
      s.available = false;
      s.lastCheckTime = Date.now();
      this.save();
      hilog.info(DOMAIN, TAG, 'Marked unavailable: %s', s.name);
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
        // P0-4: 批量模式 — 收集完一次性 save，替代逐源全量落盘（O(n²) → O(n)）
        for (let i = 0; i < items.length; i++) {
          if (this.importProgressCallback) this.importProgressCallback(i, total);
          const obj = items[i] as Record<string, Object>;
          const dlUrl = obj['downloadUrl'] as string;
          if (dlUrl) {
            try {
              const sc = await this.fetchUrl(dlUrl);
              if (sc && sc.trim().length > 10) {
                const src = this.parseSourceCode(sc);
                if (src) { this.addSourceNoSave(src); imported.push(src); continue; }
              }
            } catch (e) {
              hilog.error(DOMAIN, TAG, 'Fetch source fail %s: %s', dlUrl, String(e));
            }
          }
          const src = this.parseSourceCode(JSON.stringify(items[i]));
          if (src) { this.addSourceNoSave(src); imported.push(src); }
        }
        this.saveNow();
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

    async checkSource(url: string): Promise<boolean> {
    const source = this.getSource(url);
    if (!source) return false;
    try {
      // P0-2: 用源自带 checkKeyWord（165合集标准字段）替代固定"测试"；
      // 无该字段时回落"我的"。搜索结果非空且首条 name 非空才算 available。
      const keyword = this.extractCheckKeyWord(source.code) || '我的';
      const timeout = new Promise<boolean>((resolve) => setTimeout(() => resolve(false), CHECK_TIMEOUT));
      const test = this.engine.search(source.code, keyword, 1).then((r) => {
        if (!r || r.length === 0) return false;
        const first = r[0];
        return !!(first && first.name && first.name.trim().length > 0);
      });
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

  // P0-2: 从书源 JSON code 中提取 checkKeyWord 字段（legado 标准字段，非 legado 源返回空）
  private extractCheckKeyWord(code: string): string {
    const trimmed = code.trimStart();
    if (!trimmed.startsWith('{')) return '';
    try {
      const obj = JSON.parse(trimmed) as Record<string, Object>;
      const kw = obj['checkKeyWord'] as string;
      return (kw && kw.trim()) ? kw.trim() : '';
    } catch (e) {
      return '';
    }
  }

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
