
import { BookSourceManager } from './BookSourceManager';
import { BookshelfManager, BookshelfItem } from './BookshelfManager';
import { BookSourceEngine, BookItem } from './BookSourceEngine';
import type { IBookSourceEngine } from './IBookSourceEngine';
import { Storage } from './Storage';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from './FileLogger';

const TAG = 'SwitchSourceManager';
const DOMAIN = 0x9901;
const CACHE_KEY_PREFIX = 'switch_source_cache_';
export const SEARCH_TIMEOUT_MS = 5000; // 单源搜索超时（与BookshelfActions对齐）
export const PROBE_TIMEOUT_MS = 8000; // 章节探测超时
const REFRESH_CONCURRENCY = 8; // 全量刷新搜索并发（worker池，串行WebView bridge下高并发只会排队超时）
const PROBE_CONCURRENCY = 8; // 章节探测并发（worker池）
export const REFRESH_CONCURRENCY_FOR_TEST = REFRESH_CONCURRENCY; // UT验证并发降档（生产代码不使用）
export const REFRESH_SEARCH_TIMEOUT_MS = 10000; // 换源全量刷新的单源搜索超时（与搜书侧对齐10秒）
export const REFRESH_PROBE_TIMEOUT_MS = 10000; // 换源全量刷新的章节探测超时（与搜书侧对齐10秒）

/** 全量刷新单源搜索判定结果 */
export interface RefreshSearchVerdict {
  verdict: string; // 'hit' | 'miss' | 'keep'
  bookUrl: string; // verdict==='hit' 时的命中bookUrl，否则空串
}

/**
 * 全量刷新单源搜索判定（纯函数，UT可测，白名单制核心逻辑）：
 * - 命中严格匹配 → hit（bookUrl=命中条目的bookUrl）
 * - 搜索有结果但无严格匹配 → miss（站点上真没有这本书，确认不合格）
 * - 搜索结果为空（超时/网络异常/无结果无法区分）→ keep（保留原状，不移除）
 */
export function judgeRefreshSearch(items: BookItem[], targetName: string): RefreshSearchVerdict {
  if (items.length === 0) {
    const keep: RefreshSearchVerdict = { verdict: 'keep', bookUrl: '' };
    return keep;
  }
  for (const b of items) {
    if (isStrictNameMatch(b.name, targetName)) {
      const hitV: RefreshSearchVerdict = { verdict: 'hit', bookUrl: b.bookUrl };
      return hitV;
    }
  }
  const miss: RefreshSearchVerdict = { verdict: 'miss', bookUrl: '' };
  return miss;
}

export interface SourceOption {
  url: string;
  name: string;
  isCurrent: boolean;
  isAssociated: boolean;
  status: string;
  chapterCount: number; // -1 = 未知/未探测
  lastChapter: string;
}

/** 探测结果（章节数+最新章名） */
export interface ProbeResult {
  chapterCount: number;
  lastChapter: string;
}

/** 缓存条目：单源在换源面板中的持久化快照 */
export interface CachedSourceEntry {
  url: string;
  name: string;
  isAssociated: boolean;
  chapterCount: number;
  lastChapter: string;
}

/** 全量刷新阶段2的探测目标（搜索严格命中后的中间产物） */
interface RefreshHit {
  url: string;
  bookUrl: string;
}

/** 排序稳定化包装（携带原下标） */
interface SortWrap {
  opt: SourceOption;
  idx: number;
}

/**
 * 严格书名匹配（换源场景专用）：结果书名与目标书名 trim 后完全相等才算命中。
 * 搜书阶段（BookshelfActions.doSearch）的模糊匹配不经过此函数，保持不动。
 */
export function isStrictNameMatch(resultName: string, targetName: string): boolean {
  return resultName.trim() === targetName.trim();
}

/** 纯函数：章节数降序固定排序；-1（未探测/未命中）沉底；当前源不置顶，完全参与排序；稳定排序 */
export function sortSourceOptions(options: SourceOption[]): SourceOption[] {
  const wraps: SortWrap[] = [];
  for (let i = 0; i < options.length; i++) {
    wraps.push({ opt: options[i], idx: i });
  }
  wraps.sort((a: SortWrap, b: SortWrap) => {
    const ac = a.opt.chapterCount;
    const bc = b.opt.chapterCount;
    // -1 沉底；其余章节数降序
    if (ac >= 0 && bc >= 0 && ac !== bc) return bc - ac;
    if (ac >= 0 && bc < 0) return -1;
    if (ac < 0 && bc >= 0) return 1;
    // 同级保持原序（稳定）
    return a.idx - b.idx;
  });
  const out: SourceOption[] = [];
  for (const w of wraps) { out.push(w.opt); }
  return out;
}

export class SwitchSourceManager {
  private engine: BookSourceEngine = BookSourceEngine.getInstance();

  /** 测试注入：替换底层引擎（仅UT使用，生产走单例） */
  setEngineForTest(engine: IBookSourceEngine): void {
    this.engine = engine as BookSourceEngine;
  }

  // ---------------- 缓存秒开 ----------------

  /** 读缓存：还原上次面板快照（含chapterCount/lastChapter/排序）；缓存中缺失的启用源补'搜索中...'行 */
  loadCachedOptions(bookKey: string): SourceOption[] {
    if (!bookKey) return [];
    const options: SourceOption[] = [];
    try {
      const json = Storage.getInstance().get(CACHE_KEY_PREFIX + bookKey, '');
      FileLogger.getInstance().log(TAG, `[loadCached] bookKey=${bookKey} hasJson=${!!json}`);
      if (json) {
        const entries = JSON.parse(json) as CachedSourceEntry[];
        const currentUrl = BookshelfManager.getInstance().getActiveSourceUrl(bookKey);
        for (const e of entries) {
          const isCurrent = e.url === currentUrl;
          const opt: SourceOption = {
            url: e.url, name: e.name, isCurrent: isCurrent,
            isAssociated: e.isAssociated || isCurrent,
            status: '',
            chapterCount: e.chapterCount, lastChapter: e.lastChapter,
          };
          options.push(opt);
        }
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'loadCachedOptions failed: %s', String(e));
    }
    FileLogger.getInstance().log(TAG, `[loadCached] parsed ${options.length} options`);
    // 缓存之外新增的启用源（新导入的书源等）补一行'搜索中...'，等全量刷新覆盖
    if (options.length > 0) {
      const item = BookshelfManager.getInstance().getItem(bookKey);
      const srcMgr = BookSourceManager.getInstance();
      if (item) {
        for (const s of srcMgr.getSources()) {
          const exists = options.some((o: SourceOption) => o.url === s.url);
          if (!exists) {
            const opt: SourceOption = { url: s.url, name: s.name, isCurrent: false, isAssociated: false, status: '搜索中...', chapterCount: -1, lastChapter: '' };
            options.push(opt);
          }
        }
      }
      return sortSourceOptions(options);
    }
    return [];
  }

  /** 写缓存：按 bookKey 持久化当前列表快照 */
  saveCachedOptions(bookKey: string, options: SourceOption[]): void {
    if (!bookKey) return;
    FileLogger.getInstance().log(TAG, `[saveCache] bookKey=${bookKey} count=${options.length}`);
    const entries: CachedSourceEntry[] = [];
    for (const o of options) {
      entries.push({ url: o.url, name: o.name, isAssociated: o.isAssociated, chapterCount: o.chapterCount, lastChapter: o.lastChapter });
    }
    Storage.getInstance().put(CACHE_KEY_PREFIX + bookKey, JSON.stringify(entries));
  }

  // ---------------- 面板构建（无缓存时的全量列表） ----------------

  buildOptions(bookKey: string): SourceOption[] {
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (!item) return [];

    const srcMgr = BookSourceManager.getInstance();
    const allSources = srcMgr.getSources();
    const options: SourceOption[] = [];
    const currentSrc = srcMgr.getSource(item.activeSourceUrl);
    if (currentSrc) {
      options.push({ url: item.activeSourceUrl, name: currentSrc.name, isCurrent: true, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' });
    }
    for (const url of item.sourceUrls) {
      if (url === item.activeSourceUrl) continue;
      const s = srcMgr.getSource(url);
      if (s) {
        options.push({ url: url, name: s.name, isCurrent: false, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' });
      }
    }
    for (const s of allSources) {
      if (!item.sourceUrls.includes(s.url)) {
        options.push({ url: s.url, name: s.name, isCurrent: false, isAssociated: false, status: '搜索中...', chapterCount: -1, lastChapter: '' });
      }
    }
    return sortSourceOptions(options);
  }

  // ---------------- 后台全量刷新 ----------------

  /**
   * 后台全量刷新（白名单制）：只有"确认不合格"才移除，失败/超时/不确定一律保留原状。
   * - 搜索超时/抛异常 → onTimeout（行内"搜索超时"状态），不移除
   * - 搜索成功但严格匹配失败（真搜到了别的书）→ onMiss 移除（这是真不合格）
   * - 搜索严格命中 → 探测（8并发，10秒超时）；探测成功 → addBook + onUpdate；
   *   探测失败/超时 → 保留原状不移除
   */
  async refreshAllSources(item: BookshelfItem,
    onUpdate: (url: string, chapterCount: number, lastChapter: string) => void,
    onMiss: (url: string) => void,
    onTimeout: (url: string) => void): Promise<void> {
    const srcMgr = BookSourceManager.getInstance();
    const sources = srcMgr.getSources();
    const total = sources.length;
    if (total === 0) return;

    // 阶段1：搜索，8并发worker池（数组+游标），单源10秒超时，严格书名匹配
    const hits: RefreshHit[] = [];
    let nextIndex = 0;
    const searchWorker = async (): Promise<void> => {
      while (true) {
        if (nextIndex >= total) return;
        const source = sources[nextIndex];
        nextIndex++;
        let hit = false;
        let hitBookUrl = '';
        let timedOut = false;
        try {
          const timed = Promise.race([
            this.engine.search(source.code, item.bookName, 1).catch((): BookItem[] => { return []; }),
            new Promise<BookItem[]>((resolve) => setTimeout(() => { timedOut = true; FileLogger.getInstance().log(TAG, `[refresh.search TIMEOUT] ${source.url} >${REFRESH_SEARCH_TIMEOUT_MS}ms`); resolve([]); }, REFRESH_SEARCH_TIMEOUT_MS)),
          ]);
          const items: BookItem[] = await timed;
          if (!timedOut) {
            const v = judgeRefreshSearch(items, item.bookName);
            FileLogger.getInstance().log(TAG, `[refresh.search] ${source.name} verdict=${v.verdict} items=${items.length}`);
            if (v.verdict === 'hit') { hit = true; hitBookUrl = v.bookUrl; }
            else if (v.verdict === 'miss') { onMiss(source.url); continue; }
            // v.verdict === 'keep'（无结果但未超时）：保留原状，不移除
          } else {
            // 搜索超时：行内"搜索超时"状态，不移除
            onTimeout(source.url);
          }
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'refresh search error %s: %s', source.url, String(e));
          // 异常（网络失败等）：行内"搜索超时"状态，不移除
          onTimeout(source.url);
        }
        if (hit) {
          const hitRecord: RefreshHit = { url: source.url, bookUrl: hitBookUrl };
          hits.push(hitRecord);
        }
      }
    };
    const workers: Promise<void>[] = [];
    const workerCount = Math.min(Math.max(REFRESH_CONCURRENCY, 1), total);
    for (let i = 0; i < workerCount; i++) { workers.push(searchWorker()); }
    await Promise.all(workers);
    FileLogger.getInstance().log(TAG, `[refresh.search done] hits=${hits.length}/${total}`);

    // 阶段2：探测章节数+末章名，8并发worker池，单源15秒超时；失败/超时保留原状
    let probeNext = 0;
    const probeWorker = async (): Promise<void> => {
      while (true) {
        if (probeNext >= hits.length) return;
        const hit = hits[probeNext];
        probeNext++;
        // 已关联源沿用书架存储的 bookUrl（避免与旧映射错位），未关联用搜索命中的
        const stored = BookshelfManager.getInstance().getBookUrl(item.bookKey, hit.url);
        const bookUrl = stored || hit.bookUrl;
        const timed = Promise.race([
          this.probeSourceChapterInfo(srcMgr, hit.url, bookUrl),
          new Promise<ProbeResult>((resolve) => setTimeout(() => { FileLogger.getInstance().log(TAG, `[refresh.probe TIMEOUT] ${hit.url} >${REFRESH_PROBE_TIMEOUT_MS}ms`); resolve({ chapterCount: -1, lastChapter: '' }); }, REFRESH_PROBE_TIMEOUT_MS)),
        ]);
        const probed = await timed;
        FileLogger.getInstance().log(TAG, `[refresh.probe] ${hit.url} count=${probed.chapterCount} last=${probed.lastChapter}`);
        if (probed.chapterCount < 0) {
          // 探测失败/超时：这次拿不到章节数不代表源坏了 → 保留原状，不移除
          continue;
        }
        BookshelfManager.getInstance().addBook(item.bookName, item.author, hit.url, bookUrl, '');
        FileLogger.getInstance().log(TAG, `[refresh.assoc] ${hit.url} bookUrl=${bookUrl}`);
        onUpdate(hit.url, probed.chapterCount, probed.lastChapter);
      }
    };
    if (hits.length > 0) {
      const probeWorkers: Promise<void>[] = [];
      const probeWorkerCount = Math.min(Math.max(PROBE_CONCURRENCY, 1), hits.length);
      for (let i = 0; i < probeWorkerCount; i++) { probeWorkers.push(probeWorker()); }
      await Promise.all(probeWorkers);
    }
  }

  // ---------------- 移除（纯函数，UT可测） ----------------

  /**
   * 从 options 移除一个源。白名单制下调用面已收窄：仅 refreshAllSources 的
   * "搜索成功但严格匹配失败"（确认不合格）触发；失败/超时/探测失败一律不移除。
   * isCurrent 的源永不移除。原地修改 options（面板 @State 数组复用），返回 true 表示有移除发生。
   */
  static removeSourceOption(options: SourceOption[], url: string): boolean {
    // [diag] 移除是唯一"源消失"路径，必打日志
    FileLogger.getInstance().log(TAG, `[removeSource] url=${url} count=${options.length}`);
    let removed = false;
    const kept: SourceOption[] = [];
    for (const o of options) {
      if (o.url === url && !o.isCurrent) { removed = true; continue; }
      kept.push(o);
    }
    if (removed) {
      options.length = 0;
      for (const k of kept) { options.push(k); }
    }
    return removed;
  }

  /**
   * 兜底清扫已删除（2026-09 v2.1.9）：换源刷新超时源改为行内"搜索超时"状态（onTimeout），
   * 不再需要10秒兜底清扫"搜索中..."。
   */

  // ---------------- 自动搜索未关联源（保留API，严格匹配同步收紧） ----------------

  async autoSearchUnassociated(item: BookshelfItem, options: SourceOption[], onUpdate: (idx: number, status: string, isAssociated?: boolean, chapterCount?: number, lastChapter?: string) => void): Promise<void> {
    const srcMgr = BookSourceManager.getInstance();
    const promises = options.map(async (opt: SourceOption, idx: number) => {
      if (opt.isAssociated || opt.isCurrent) return;
      const sourceCode = srcMgr.getSourceCode(opt.url);
      if (!sourceCode) { onUpdate(idx, '未找到'); return; }
      try {
        const results = await this.engine.search(sourceCode, item.bookName, 1);
        if (results.length === 0) { onUpdate(idx, '未找到'); return; }
        // 严格书名匹配：不一致直接丢弃（不搞相似度、不取results[0]兜底）
        const match = results.find((b: BookItem) => isStrictNameMatch(b.name, item.bookName));
        if (!match) { onUpdate(idx, '未找到'); return; }
        BookshelfManager.getInstance().addBook(item.bookName, item.author, opt.url, match.bookUrl, match.coverUrl);
        // 命中后追加探测章节数/最新章（静默降级，不影响面板）
        const probed = await this.probeSourceChapterInfo(srcMgr, opt.url, match.bookUrl);
        onUpdate(idx, '已找到', true, probed.chapterCount, probed.lastChapter);
      } catch (e) {
        onUpdate(idx, '未找到');
      }
    });
    await Promise.all(promises);
  }

  /** 探测单源章节数和最新章名（bookInfo→chapterList），失败静默降级为 -1/空串 */
  async probeSourceChapterInfo(srcMgr: BookSourceManager, url: string, bookUrl: string): Promise<ProbeResult> {
    const fallback: ProbeResult = { chapterCount: -1, lastChapter: '' };
    try {
      const sourceCode = srcMgr.getSourceCode(url);
      if (!sourceCode) return fallback;
      const info = await this.engine.bookInfo(sourceCode, bookUrl);
      const tocUrl = (info && info.tocUrl) ? info.tocUrl : bookUrl;
      const chapters = await this.engine.chapterList(sourceCode, tocUrl);
      if (!chapters || chapters.length === 0) return fallback;
      const ret: ProbeResult = { chapterCount: chapters.length, lastChapter: chapters[chapters.length - 1].name };
      return ret;
    } catch (e) {
      return fallback;
    }
  }

  /** 探测已关联源（含当前源）的章节数/最新章；探测失败（chapterCount<0）返回 false——调用方保留原状（白名单制：不移除） */
  async probeAssociatedSource(item: BookshelfItem, url: string, options: SourceOption[], onUpdate: (idx: number, status: string, isAssociated?: boolean, chapterCount?: number, lastChapter?: string) => void): Promise<boolean> {
    FileLogger.getInstance().log(TAG, `[probeAssoc] begin ${url}`);
    const srcMgr = BookSourceManager.getInstance();
    const bookUrl = BookshelfManager.getInstance().getBookUrl(item.bookKey, url);
    if (!bookUrl) { FileLogger.getInstance().log(TAG, `[probeAssoc] no bookUrl ${url}`); return false; }
    const timed = Promise.race([
      this.probeSourceChapterInfo(srcMgr, url, bookUrl),
      new Promise<ProbeResult>((resolve) => setTimeout(() => { FileLogger.getInstance().log(TAG, `[probeAssoc TIMEOUT] ${url} >${PROBE_TIMEOUT_MS}ms`); resolve({ chapterCount: -1, lastChapter: '' }); }, PROBE_TIMEOUT_MS)),
    ]);
    const probed = await timed;
    const idx = options.findIndex((o: SourceOption) => o.url === url);
    if (idx < 0) return false;
    if (probed.chapterCount < 0) {
      FileLogger.getInstance().log(TAG, `[probeAssoc FAIL] ${url} count=-1`);
      return false; // 探测失败：白名单制，调用方不移除，保留原状
    }
    FileLogger.getInstance().log(TAG, `[probeAssoc ok] ${url} count=${probed.chapterCount} last=${probed.lastChapter}`);
    onUpdate(idx, '', undefined, probed.chapterCount, probed.lastChapter);
    return true;
  }

  async selectSource(opt: SourceOption, idx: number, bookKey: string, onUpdate: (idx: number, status: string, isAssociated?: boolean) => void, onSwitch: (bookKey: string, url: string) => void, onClose: () => void): Promise<void> {
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (!item) return;
    FileLogger.getInstance().log(TAG, `[selectSource] ${opt.name} url=${opt.url} isAssociated=${opt.isAssociated} status=${opt.status}`);
    if (opt.isAssociated) {
      onSwitch(bookKey, opt.url); onClose(); return;
    }
    if (opt.status === '搜索中...' || opt.status === '未找到') return;
    onUpdate(idx, '搜索中...');
    const srcMgr = BookSourceManager.getInstance();
    const sourceCode = srcMgr.getSourceCode(opt.url);
    if (!sourceCode) { FileLogger.getInstance().log(TAG, `[selectSource] no sourceCode ${opt.url}`); onUpdate(idx, '未找到'); return; }
    try {
      const results = await this.engine.search(sourceCode, item.bookName, 1);
      FileLogger.getInstance().log(TAG, `[selectSource] search ${opt.name} results=${results.length}`);
      if (results.length === 0) { onUpdate(idx, '未找到'); return; }
      // 严格书名匹配：不一致直接丢弃
      const match = results.find((b: BookItem) => isStrictNameMatch(b.name, item.bookName));
      if (!match) { FileLogger.getInstance().log(TAG, `[selectSource] strict MISS ${opt.name} got=${results.map((b: BookItem): string => b.name).join('|')}`); onUpdate(idx, '未找到'); return; }
      BookshelfManager.getInstance().addBook(item.bookName, item.author, opt.url, match.bookUrl, match.coverUrl);
      FileLogger.getInstance().log(TAG, `[selectSource] assoc ok ${opt.name} bookUrl=${match.bookUrl}`);
      onUpdate(idx, '已找到', true);
      setTimeout(() => { onSwitch(bookKey, opt.url); onClose(); }, 800);
    } catch (e) {
      FileLogger.getInstance().log(TAG, `[selectSource] CATCH ${opt.name} err=${(e as Error).message}`);
      onUpdate(idx, '未找到');
    }
  }

  static updateSourceStatus(options: SourceOption[], idx: number, status: string, isAssociated?: boolean, chapterCount?: number, lastChapter?: string): SourceOption[] {
    return options.map((s: SourceOption, i: number) => {
      if (i === idx) {
        return {
          url: s.url, name: s.name, isCurrent: s.isCurrent,
          isAssociated: isAssociated !== undefined ? isAssociated : s.isAssociated,
          status: status,
          chapterCount: chapterCount !== undefined ? chapterCount : s.chapterCount,
          lastChapter: lastChapter !== undefined ? lastChapter : s.lastChapter,
        };
      }
      return s;
    });
  }
}
