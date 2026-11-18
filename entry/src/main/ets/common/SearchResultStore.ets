/**
 * SearchResultStore.ets — 搜书结果的持久化缓存（按关键词）
 *
 * 为什么需要（2026-11-19 用户要求）：
 * 搜书每次都要把 200+ 个源全跑一遍（几十秒）。用户希望：
 *   · **首次没有缓存** → 边搜边显示（每 5 秒刷一次结果，渐进出现）
 *   · **已有完整缓存** → 直接显示上次结果，不再重复刷新
 * 和换源面板的策略保持一致。
 *
 * 存储形态：filesDir/search_cache.json
 *   { "<keyword>": { "ts": 1795xxxxxxxx, "results": [SearchResult...] } }
 * 只保留最近 MAX_KEYWORDS 个关键词（按时间淘汰），避免无限增长。
 */
import { Storage } from './Storage';
import { SearchResult } from './SearchSort';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'SearchResultStore';
const DOMAIN = 0x9907;
const FILE = 'search_cache.json';
export const MAX_KEYWORDS = 5;
export const MAX_RESULTS_PER_KEYWORD = 200;

interface StoredEntry {
  ts: number;
  results: SearchResult[];
}

export class SearchResultStore {
  private static instance: SearchResultStore | null = null;
  private data: Map<string, StoredEntry> = new Map<string, StoredEntry>();
  private loaded: boolean = false;

  static getInstance(): SearchResultStore {
    if (!SearchResultStore.instance) { SearchResultStore.instance = new SearchResultStore(); }
    return SearchResultStore.instance;
  }

  private load(): void {
    if (this.loaded) { return; }
    this.loaded = true;
    try {
      const raw: string = Storage.getInstance().getFile(FILE, '{}');
      const obj = JSON.parse(raw) as Record<string, Object>;
      const keys = Object.keys(obj);
      for (const k of keys) {
        const entry = obj[k] as StoredEntry;
        if (entry && entry.results && entry.results.length > 0) { this.data.set(k, entry); }
      }
      hilog.info(DOMAIN, TAG, 'loaded %d keyword(s)', this.data.size);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'load failed: %s', String(e));
      this.data = new Map<string, StoredEntry>();
    }
  }

  /** 读取某关键词的完整缓存；没有则 null（调用方据此决定"渐进搜索"还是"直接显示"） */
  get(keyword: string): SearchResult[] | null {
    this.load();
    const entry = this.data.get(keyword.trim());
    if (!entry || entry.results.length === 0) { return null; }
    return entry.results;
  }

  /** 缓存年龄（毫秒），用于在进度行提示"几分钟前的结果" */
  ageMs(keyword: string): number {
    this.load();
    const entry = this.data.get(keyword.trim());
    return entry ? Date.now() - entry.ts : -1;
  }

  put(keyword: string, results: SearchResult[]): void {
    this.load();
    const k = keyword.trim();
    if (k.length === 0 || results.length === 0) { return; }
    this.data.set(k, { ts: Date.now(), results: results.slice(0, MAX_RESULTS_PER_KEYWORD) });
    this.evict();
    this.save();
  }

  clear(): void {
    this.data = new Map<string, StoredEntry>();
    this.save();
  }

  private evict(): void {
    if (this.data.size <= MAX_KEYWORDS) { return; }
    const entries: Array<[string, number]> = [];
    this.data.forEach((v: StoredEntry, k: string): void => { entries.push([k, v.ts]); });
    entries.sort((a: [string, number], b: [string, number]): number => a[1] - b[1]);
    const drop = entries.length - MAX_KEYWORDS;
    for (let i = 0; i < drop; i++) { this.data.delete(entries[i][0]); }
  }

  private save(): void {
    try {
      const obj: Record<string, Object> = {};
      this.data.forEach((v: StoredEntry, k: string): void => { obj[k] = v; });
      Storage.getInstance().putFile(FILE, JSON.stringify(obj));
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'save failed: %s', String(e));
    }
  }
}
