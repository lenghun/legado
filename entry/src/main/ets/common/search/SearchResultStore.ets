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
 * 只保留最近 MAX_KEYWORDS 个关键词；关键词与结果同寿，超过 SEARCH_CACHE_TTL_MS 自动老化。
 */
import { Storage } from '@audiobook/shared-infra';
import { SearchResult } from '@audiobook/source-core';
import { TimerRegistry } from '@audiobook/shared-infra';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'SearchResultStore';
const DOMAIN = 0x9907;
const FILE = 'search_cache.json';
export const MAX_KEYWORDS = 5;
export const MAX_RESULTS_PER_KEYWORD = 200;
/** 搜索历史与结果缓存的统一老化时间：1 天 */
export const SEARCH_CACHE_TTL_MS = 24 * 60 * 60 * 1000;

interface StoredEntry {
  ts: number;
  /** 最近一次使用时间；旧缓存无此字段，回退到 ts */
  usedAt?: number;
  results: SearchResult[];
  /** 结果 URL → 书源；缓存命中时用它恢复多源自动关联 */
  sources?: CachedSource[];
}

export interface CachedSource {
  bookUrl: string;
  sourceUrl: string;
  sourceCode: string;
  sourceName: string;
}

/**
 * 旧版搜索缓存没有 sourceUrl，打开时无法定位书源；加载时整条丢弃，让用户重搜。
 * 本地书走 sourceCode='local'，不需要 sourceUrl。
 */
export function cacheEntryUsable(results: SearchResult[]): boolean {
  for (const r of results) {
    if (!r.isLocal && (r.sourceUrl === undefined || r.sourceUrl.length === 0)) { return false; }
  }
  return true;
}

/** 统一老化判定：到点即过期（边界按 >= 处理，避免差 1ms 的灰区）。 */
export function isSearchCacheExpired(ts: number, now: number, ttlMs: number = SEARCH_CACHE_TTL_MS): boolean {
  return now - ts >= ttlMs;
}

/**
 * 是否把本轮结果写入缓存：
 * - 全失败不写（避免网络故障被缓存 1 天）
 * - 非空结果：只要至少一个源成功就写（部分源失败仍可能召回大量书）
 * - 空结果：只有全部源都成功才写；部分失败的空结果不可信，不缓存
 */
export function shouldCacheSearch(total: number, failCount: number, resultCount: number): boolean {
  if (total <= 0 || failCount >= total) { return false; }
  if (resultCount === 0) { return failCount === 0; }
  return true;
}

/** 条目的最近使用时间；旧缓存没有 usedAt 时用缓存时间兜底。 */
export function entryUsedAt(ts: number, usedAt: number | undefined): number {
  return usedAt === undefined ? ts : usedAt;
}

/** 按最近搜索时间倒序取前 limit 个关键词；纯函数，便于离线单测。 */
export function selectSearchHistory(entries: Array<[string, number]>, limit: number): string[] {
  const copy: Array<[string, number]> = entries.slice();
  copy.sort((a: [string, number], b: [string, number]): number => b[1] - a[1]);
  const out: string[] = [];
  for (let i = 0; i < copy.length && out.length < limit; i++) { out.push(copy[i][0]); }
  return out;
}

/** 过滤掉已删除/禁用书源的历史结果；本地书结果不绑定书源，始终保留。 */
export function filterResultsBySources(results: SearchResult[], validSourceUrls: string[]): SearchResult[] {
  const out: SearchResult[] = [];
  for (const r of results) {
    if (r.isLocal) { out.push(r); continue; }
    if (r.sourceUrl !== undefined && r.sourceUrl.length > 0 && validSourceUrls.includes(r.sourceUrl)) {
      out.push(r);
    }
  }
  return out;
}

export class SearchResultStore {
  private static instance: SearchResultStore | null = null;
  private data: Map<string, StoredEntry> = new Map<string, StoredEntry>();
  private loaded: boolean = false;
  private timers: TimerRegistry = new TimerRegistry();

  static getInstance(): SearchResultStore {
    if (!SearchResultStore.instance) { SearchResultStore.instance = new SearchResultStore(); }
    return SearchResultStore.instance;
  }

  private load(): void {
    if (this.loaded) { return; }
    this.loaded = true;
    const now: number = Date.now();
    try {
      const raw: string = Storage.getInstance().getFile(FILE, '{}');
      const obj = JSON.parse(raw) as Record<string, Object>;
      const keys = Object.keys(obj);
      let changed: boolean = false;
      for (const k of keys) {
        const entry = obj[k] as StoredEntry;
        if (entry && entry.results && entry.ts > 0 &&
          !isSearchCacheExpired(entry.ts, now) && cacheEntryUsable(entry.results)) {
          this.data.set(k, entry);
        } else {
          changed = true;
        }
      }
      const before: number = this.data.size;
      this.evict();
      if (this.data.size !== before) { changed = true; }
      if (changed) { this.save(); }
      hilog.info(DOMAIN, TAG, 'loaded %d keyword(s)', this.data.size);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'load failed: %s', String(e));
      this.data = new Map<string, StoredEntry>();
    }
  }

  /** 读取某关键词的完整缓存；没有/已过期则 null（空数组表示上次搜索无结果，仍算命中） */
  get(keyword: string, now: number = Date.now()): SearchResult[] | null {
    this.load();
    const k: string = keyword.trim();
    const entry = this.data.get(k);
    if (!entry) { return null; }
    if (isSearchCacheExpired(entry.ts, now)) {
      this.data.delete(k);
      this.save();
      return null;
    }
    return entry.results;
  }

  /** 缓存年龄（毫秒），用于在进度行提示"几分钟前的结果"；过期返回 -1 */
  ageMs(keyword: string, now: number = Date.now()): number {
    this.load();
    const entry = this.data.get(keyword.trim());
    if (!entry || isSearchCacheExpired(entry.ts, now)) { return -1; }
    return now - entry.ts;
  }

  /** 最近使用过的关键词（新→旧）；读取时顺带清理过期项，保证 UI 与缓存同一份老化。 */
  history(limit: number = MAX_KEYWORDS, now: number = Date.now()): string[] {
    this.load();
    const entries: Array<[string, number]> = [];
    const expired: string[] = [];
    this.data.forEach((v: StoredEntry, k: string): void => {
      if (isSearchCacheExpired(v.ts, now)) { expired.push(k); } else { entries.push([k, entryUsedAt(v.ts, v.usedAt)]); }
    });
    if (expired.length > 0) {
      for (const k of expired) { this.data.delete(k); }
      this.save();
    }
    return selectSearchHistory(entries, limit);
  }

  /** 命中缓存也代表用户“用了一次”，只更新历史排序，不延长 TTL。 */
  touch(keyword: string, now: number = Date.now()): void {
    this.load();
    const k = keyword.trim();
    const entry = this.data.get(k);
    if (!entry || isSearchCacheExpired(entry.ts, now)) { return; }
    entry.usedAt = now;
    this.saveSoon();
  }

  /**
   * 书源增删/启停后调用：清掉不再可用书源的结果，避免缓存点开报“书源不存在”。
   * 返回被移除的结果条数。
   */
  pruneSources(validSourceUrls: string[]): number {
    this.load();
    let removed: number = 0;
    const emptyKeys: string[] = [];
    this.data.forEach((entry: StoredEntry, key: string): void => {
      const kept: SearchResult[] = filterResultsBySources(entry.results, validSourceUrls);
      if (kept.length === entry.results.length) { return; }
      removed += entry.results.length - kept.length;
      if (kept.length === 0) {
        emptyKeys.push(key);
        return;
      }
      entry.results = kept;
      if (entry.sources !== undefined) {
        entry.sources = entry.sources.filter((s: CachedSource): boolean => validSourceUrls.includes(s.sourceUrl));
      }
    });
    if (removed === 0 && emptyKeys.length === 0) { return 0; }
    for (const key of emptyKeys) { this.data.delete(key); }
    this.save();
    hilog.info(DOMAIN, TAG, 'pruned %d stale result(s), %d keyword(s) dropped', removed, emptyKeys.length);
    return removed;
  }

  /** 缓存的书源映射；过期/旧缓存返回空数组。 */
  getSources(keyword: string, now: number = Date.now()): CachedSource[] {
    this.load();
    const entry = this.data.get(keyword.trim());
    if (!entry || isSearchCacheExpired(entry.ts, now) || entry.sources === undefined) { return []; }
    return entry.sources;
  }

  put(keyword: string, results: SearchResult[], ts: number = Date.now(), sources: CachedSource[] = []): void {
    this.load();
    const k = keyword.trim();
    if (k.length === 0) { return; }
    const entry: StoredEntry = { ts: ts, usedAt: ts, results: results.slice(0, MAX_RESULTS_PER_KEYWORD) };
    if (sources.length > 0) { entry.sources = sources.slice(); }
    this.data.set(k, entry);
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
    this.data.forEach((v: StoredEntry, k: string): void => { entries.push([k, entryUsedAt(v.ts, v.usedAt)]); });
    entries.sort((a: [string, number], b: [string, number]): number => a[1] - b[1]);
    const drop = entries.length - MAX_KEYWORDS;
    for (let i = 0; i < drop; i++) { this.data.delete(entries[i][0]); }
  }

  private save(): void {
    this.timers.cancel('save');
    this.writeNow();
  }

  private saveSoon(): void {
    this.timers.after('save', 200, (): void => { this.writeNow(); });
  }

  private writeNow(): void {
    try {
      const obj: Record<string, Object> = {};
      this.data.forEach((v: StoredEntry, k: string): void => { obj[k] = v; });
      Storage.getInstance().putFile(FILE, JSON.stringify(obj));
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'save failed: %s', String(e));
    }
  }
}
