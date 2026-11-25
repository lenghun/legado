
import { BookSourceManager } from './BookSourceManager';
import { ContentCache } from './ContentCache';
import { BookshelfManager, BookshelfItem } from './BookshelfManager';
import { BookSourceEngine, BookItem } from './BookSourceEngine';
import { BookSource, ChapterItem } from './BookSourceTypes';
import type { IBookSourceEngine } from './IBookSourceEngine';
import { TimerRegistry } from './TimerRegistry';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from './FileLogger';
import { isContentRuleScripted } from './ContentRuleSupport';
import { findChapterByName } from './ChapterMatch';
import { SwitchTaskStore, SwitchTaskRecord, SwitchTaskSourceEntry } from './SwitchTaskStore';

const TAG = 'SwitchSourceManager';
const DOMAIN = 0x9901;
// 阶段1搜索并发。L4 后引擎是纯 ArkTS + 独立 HTTP 请求，不再有 WebView 单线程瓶颈；
// 20 → 40：194 个源的最坏耗时从 ~150s 降到 ~75s（单源仍受 httpFetch 15s 超时约束）。
// 2026-11-19：40 → 16。真机日志有 `[freeze] loop block 3126ms`：40 个并发同时解析 HTML/JSON
// 会把 ArkTS 主线程堵成 3 秒长任务，界面点不动。降到 16 后单轮峰值解析量减半，总耗时靠流水线弥补。
const REFRESH_CONCURRENCY = 16;
// 阶段2探测并发（同上，无 WebView 串行瓶颈）
const PROBE_CONCURRENCY = 40;
/** 单源整体上限：搜索/探测任一挂起都不能长期占住 worker（httpFetch 自身 15s 超时之外的第二道保险） */
export const SOURCE_TIMEOUT_MS = 12000;
/** 超过这个章节数就不缓存目录：stringify + 同步写盘会把主线程堵住（真机 29237 章源实测 3.1s 卡顿） */
const MAX_CACHEABLE_TOC = 5000;

/** 把控制权交还 UI 线程（ArkTS 单线程：解析型工作必须主动让出，否则点击全卡） */
function yieldToUi(): Promise<void> {
  return new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 0); });
}
export const REFRESH_CONCURRENCY_FOR_TEST = REFRESH_CONCURRENCY; // UT验证并发档位（生产代码不使用）
// 历史：超时兜底曾在 bridge WebView 内（L4 已移除），
// app 侧不再有 Promise.race+setTimeout 超时。

/** 全量刷新单源搜索判定结果（二值：hit/miss） */
export interface RefreshSearchVerdict {
  verdict: string; // 'hit' | 'miss'
  bookUrl: string; // verdict==='hit' 时的命中bookUrl，否则空串
}

/**
 * 全量刷新单源搜索判定（纯函数，UT可测，全或无制核心逻辑）：
 * - 命中=书名【和】作者都严格一致（trim全等）→ hit（bookUrl=命中条目的bookUrl）
 * - 其余一律 miss：空结果/全部不匹配/条目无作者
 * - 结果条目无作者=异常数据，与请求失败同处理：跳过不进统计
 */
export function judgeRefreshSearch(items: BookItem[], targetName: string, targetAuthor: string): RefreshSearchVerdict {
  for (const b of items) {
    const author = (b.author || '').trim();
    if (!author) { continue; } // 无作者=异常数据：丢弃，不进统计
    if (isStrictNameMatch(b.name, targetName) && author === targetAuthor.trim()) {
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
  /** 正文规则注定取不到（脚本/空规则）——面板提前标记，避免用户点进去才发现白屏 */
  contentBlocked: boolean;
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

/** 任务的面板监听者（attach：面板重开挂到进行中任务上等广播，不重跑） */
interface SwitchTaskListener {
  onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void;
  onMiss: (url: string) => void;
  onProgress: ((done: number, removed: number, total: number) => void) | null;
}

/** 进行中的任务（内存态）：跑完为止，退出面板不清除；isRefresh=手动刷新影子任务（旧文件不动，跑完原子替换） */
interface SwitchTaskLive {
  record: SwitchTaskRecord;
  listeners: SwitchTaskListener[];
  isRefresh: boolean;
  total: number; // 起跑时启用源总数（attach 面板回放当前进度用）
  doneCallbacks: (() => void)[]; // 任务跑完（落盘后）回调：非首次换源用于"整表替换"
}

/**
 * 批量监听器：把逐源结果按固定间隔合并上报（首开换源 5s 刷一次），
 * 避免 194 个源逐个 setState 造成面板狂刷。
 */
export class BatchTaskListener implements SwitchTaskListener {
  private updates: string[][] = [];
  private misses: string[] = [];
  private timers: TimerRegistry = new TimerRegistry();
  private readonly batchMs: number;
  private readonly inner: SwitchTaskListener;

  constructor(inner: SwitchTaskListener, batchMs: number) {
    this.inner = inner;
    this.batchMs = batchMs;
    this.timers.every('batch', batchMs, (): void => { this.flush(); });
  }

  onUpdate(url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string): void {
    this.updates.push([url, String(chapterCount), lastChapter, isAssociated ? '1' : '0', status]);
  }

  onMiss(url: string): void {
    this.misses.push(url);
  }

  onProgress(done: number, removed: number, total: number): void {
    if (this.inner.onProgress) { this.inner.onProgress(done, removed, total); }
  }

  flush(): void {
    if (this.updates.length > 0) {
      for (const u of this.updates) {
        this.inner.onUpdate(u[0], Number(u[1]), u[2], u[3] === '1', u[4]);
      }
      this.updates = [];
    }
    if (this.misses.length > 0) {
      for (const m of this.misses) { this.inner.onMiss(m); }
      this.misses = [];
    }
  }

  dispose(): void {
    this.timers.cancel('batch');
    this.flush();
  }
}

/**
 * 固定三级分组排序（换源面板全或无制，数据层）：
 * ①isCurrent源置顶（UI高亮）→ ②isAssociated=true组内按chapterCount降序、-1（未探测）沉底
 * → ③isAssociated=false组沉底（组内同样按chapterCount降序——未关联源已通过搜索+探测过滤，
 * 章节数是可比的可靠性信号），-1沉底。
 * 稳定排序（携带原下标），同一份数据排序两次结果一致（幂等），数据更新不会闪跳重排。
 */
export function sortSourceOptionsFlocked(options: SourceOption[]): SourceOption[] {
  const wraps: SortWrap[] = [];
  for (let i = 0; i < options.length; i++) {
    wraps.push({ opt: options[i], idx: i });
  }
  wraps.sort((a: SortWrap, b: SortWrap): number => {
    // 组0：当前源置顶；组1：已关联；组2：未关联沉底
    const ag = a.opt.isCurrent ? 0 : (a.opt.isAssociated ? 1 : 2);
    const bg = b.opt.isCurrent ? 0 : (b.opt.isAssociated ? 1 : 2);
    if (ag !== bg) { return ag - bg; }
    if (ag >= 1) {
      // 已关联/未关联组内统一：章节数降序，-1（未探测）沉底
      const ac = a.opt.chapterCount;
      const bc = b.opt.chapterCount;
      if (ac >= 0 && bc >= 0 && ac !== bc) { return bc - ac; }
      if (ac >= 0 && bc < 0) { return -1; }
      if (ac < 0 && bc >= 0) { return 1; }
    }
    // 同组同级保持原序（稳定）
    return a.idx - b.idx;
  });
  const out: SourceOption[] = [];
  for (const w of wraps) { out.push(w.opt); }
  return out;
}

/**
 * 严格书名匹配（换源场景专用）：结果书名与目标书名 trim 后完全相等才算命中。
 * 搜书阶段（BookshelfActions.doSearch）的模糊匹配不经过此函数，保持不动。
 */
export function isStrictNameMatch(resultName: string, targetName: string): boolean {
  return resultName.trim() === targetName.trim();
}

/**
 * 换源后定位章节：优先按原章节名精确匹配；匹配不到则夹取原下标。
 * 旧实现直接用旧 currentIdx 写位置，新源章节更少时会越界，且会把位置回退到旧章号。
 */
export function pickSwitchChapterIndex(chapters: ChapterItem[], savedName: string, oldIdx: number): number {
  if (chapters.length === 0) { return 0; }
  const matched = findChapterByName(chapters, savedName);
  if (matched >= 0) { return matched; }
  return Math.max(0, Math.min(oldIdx, chapters.length - 1));
}

/**
 * 给 Promise 套硬超时：到点返回 fallback（原 Promise 继续跑但结果被丢弃）。
 * 为什么需要：worker 池里若某个源卡住（DNS 挂起/解析超大页面），整个池会少一个 worker，
 * 进度条停在中途不再前进（真机看到过 100/194 长时间不动）。
 */
/**
 * 取 URL 的主机名（去掉 #分组标签）。同主机并发会触发站点限流——
 * 实测 82 个源分布在 48 个主机上（77dushu 一家占 9 个），并发打过去容易回空被判 miss。
 */
export function hostOf(url: string): string {
  const noHash: string = url.split('#')[0];
  const m = noHash.match(/^https?:\/\/([^\/]+)/i);
  return m ? m[1].toLowerCase() : noHash.toLowerCase();
}

/** 按主机分组：同主机的源放同一组（组内串行），组间并行 */
export function groupByHost<T>(items: T[], urlOf: (x: T) => string): T[][] {
  const order: string[] = [];
  const map: Record<string, T[]> = {};
  for (const it of items) {
    const h: string = hostOf(urlOf(it));
    if (!map[h]) { map[h] = []; order.push(h); }
    map[h].push(it);
  }
  const out: T[][] = [];
  for (const h of order) { out.push(map[h]); }
  return out;
}

export function withTimeout<T>(p: Promise<T>, ms: number, fallback: T): Promise<T> {
  return new Promise<T>((resolve: (v: T) => void): void => {
    let done = false;
    const timer = setTimeout((): void => {
      if (done) { return; }
      done = true;
      resolve(fallback);
    }, ms);
    p.then((v: T): void => {
      if (done) { return; }
      done = true;
      clearTimeout(timer);
      resolve(v);
    }).catch((): void => {
      if (done) { return; }
      done = true;
      clearTimeout(timer);
      resolve(fallback);
    });
  });
}

export class SwitchSourceManager {
  private engine: BookSourceEngine = BookSourceEngine.getInstance();
  /** 刷新命中bookUrl暂存（bookKey|url → bookUrl）：点选未关联源时免现场搜直接关联+切换 */
  private refreshBookUrls: Map<string, string> = new Map();
  /** 换源任务缓存存储（文件持久化，永不过期复用，首跑边算边存） */
  private taskStore: SwitchTaskStore = SwitchTaskStore.createDefault();
  /** 进行中的任务表（bookKey → live任务）：跑完为止，退出面板不清除 */
  private liveTasks: Map<string, SwitchTaskLive> = new Map();

  /** 测试注入：替换底层引擎（仅UT使用，生产走单例） */
  setEngineForTest(engine: IBookSourceEngine): void {
    this.engine = engine as BookSourceEngine;
  }

  /** 测试注入：替换任务存储（仅UT使用，生产走默认文件存储） */
  setTaskStoreForTest(store: SwitchTaskStore): void {
    this.taskStore = store;
  }

  // ---------------- 面板构建（每次打开现构建，无缓存） ----------------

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
      if (!item.sourceUrls.includes(s.url) && s.url !== item.activeSourceUrl) {
        // 其余启用源：刷新中（UI在刷新完成前不显示，探测成功后逐个出现）
        options.push({ url: s.url, name: s.name, isCurrent: false, isAssociated: false, status: '刷新中', chapterCount: -1, lastChapter: '' });
      }
    }
    return sortSourceOptionsFlocked(options);
  }

  // ---------------- 后台全量刷新（全或无） ----------------

  /**
   * 后台全量刷新（全或无制 + 任务缓存，设计: docs/design/换源当日任务缓存机制-2026-10-24.md，9号简报修正）：
   * 入口三分支（缓存永不过期，手动"缓存刷新"才重算）：
   * ① 内存有进行中任务（非手动刷新）→ 面板重开 attach：replay 已算部分 + 挂监听等广播，不重跑网络
   *    （手动刷新任务进行中 → 不 attach：界面继续显示旧文件结果，刷新跑完由 refreshTaskCache 回调整表重铺）
   * ② 任务文件完整且 done → 直接铺缓存结果，零网络检索（无论多旧，永不过期）
   * ③ 无有效任务（无文件/不完整/重启残留running）→ 起新任务跑完为止，边算边存
   * 原全或无制逻辑（搜索命中 AND 探测成功→onUpdate；任一步失败→onMiss）原样在 runRefreshWorker。
   * 任务生命周期与面板无关：退出面板任务继续跑，跑完标 done 落盘。
   * onProgress(done, removed, total)：每源判定完成回调（探测进度显示；null=不关心，attach 时先回放当前进度）。
   */
  async refreshAllSources(item: BookshelfItem,
    onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void,
    onMiss: (url: string) => void,
    onProgress: ((done: number, removed: number, total: number) => void) | null,
    onHit: ((url: string, bookUrl: string) => void) | null = null,
    batchMs: number = 0,
    onRebuilt: (() => void) | null = null): Promise<void> {
    // ① 进行中任务 attach（不重跑；手动刷新影子任务除外——面板重开显示旧文件结果）
    const live = this.liveTasks.get(item.bookKey);
    if (live && live.record.status === 'running' && !live.isRefresh) {
      FileLogger.getInstance().log(TAG, `[task.attach] ${item.bookKey} sources=${live.record.sources.length}`);
      this.replayTaskRecord(item, live.record, onUpdate, onMiss);
      if (onRebuilt !== null) {
        // 非首次换源：面板保持旧结果不逐条刷；任务跑完后由 onRebuilt 整表替换
        live.doneCallbacks.push(onRebuilt);
        FileLogger.getInstance().log(TAG, `[task.attach.silent] ${item.bookKey}`);
        return;
      }
      const listener: SwitchTaskListener = new BatchTaskListener(
        { onUpdate: onUpdate, onMiss: onMiss, onProgress: onProgress }, batchMs);
      live.listeners.push(listener);
      // 回放当前进度（已判定/已移除/起跑总数），后续由 worker 逐源广播
      if (onProgress) {
        onProgress(live.record.sources.length + live.record.missedUrls.length, live.record.missedUrls.length, live.total);
      }
      return;
    }
    // ② done 任务文件复用（零网络，无论多旧——永不过期）
    const cached = this.taskStore.load(item.bookKey);
    if (cached && cached.status === 'done') {
      FileLogger.getInstance().log(TAG, `[task.reuse-done] ${item.bookKey} sources=${cached.sources.length} missed=${cached.missedUrls.length}`);
      this.replayTaskRecord(item, cached, onUpdate, onMiss);
      return;
    }
    // ③ 起新任务（含重启残留running文件：无内存任务在跑，无旧结果可保，行为同无文件）
    const baseListener: SwitchTaskListener = { onUpdate: onUpdate, onMiss: onMiss, onProgress: onProgress };
    const listener: SwitchTaskListener = batchMs > 0
      ? new BatchTaskListener(baseListener, batchMs) : baseListener;
    await this.startTaskAndPersist(item, listener);
  }

  /** 是否已有 done 任务缓存（决定面板"首次/非首次"行为） */
  hasTaskCache(bookKey: string): boolean {
    const rec = this.taskStore.load(bookKey);
    if (rec === null) { return false; }
    // 2026-11-19：不再只认 'done'。被杀/中途退出时记录停在 'running'，
    // 但里面已有部分结果——用户重进面板应该看到上次结果，而不是从零再搜一遍。
    return rec.status === 'done' || rec.sources.length > 0;
  }

  /** 只回放已缓存结果（非首次打开面板：显示上期结果，不发起网络刷新） */
  replayCached(item: BookshelfItem,
    onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void,
    onMiss: (url: string) => void): void {
    const rec = this.taskStore.load(item.bookKey);
    if (rec !== null && (rec.status === 'done' || rec.sources.length > 0)) {
      this.replayTaskRecord(item, rec, onUpdate, onMiss);
    }
  }

  /** 起新任务并全程落盘：初始running文件→每源结果即写→跑完（含异常）标done+清内存任务 */
  private async startTaskAndPersist(item: BookshelfItem, listener: SwitchTaskListener): Promise<void> {
    const record = new SwitchTaskRecord();
    record.status = 'running';
    record.sources = [];
    record.missedUrls = [];
    const live: SwitchTaskLive = { record: record, listeners: [listener], isRefresh: false,
      total: BookSourceManager.getInstance().getSources().length, doneCallbacks: [] };
    this.liveTasks.set(item.bookKey, live);
    this.taskStore.save(item.bookKey, record);
    FileLogger.getInstance().log(TAG, `[task.start] ${item.bookKey}`);
    // 边算边存：worker 回调内即写盘（UI退出不影响任务与落盘），再广播给所有面板监听者
    const wrappedUpdate = (url: string, chapterCount: number, lastChapter: string,
      isAssociated: boolean, status: string): void => {
      const entry = new SwitchTaskSourceEntry();
      entry.url = url;
      const src = BookSourceManager.getInstance().getSource(url);
      entry.name = src ? src.name : '';
      entry.bookUrl = this.getRefreshBookUrl(item.bookKey, url);
      entry.chapterCount = chapterCount;
      entry.lastChapter = lastChapter;
      const kept: SwitchTaskSourceEntry[] = record.sources.filter((s: SwitchTaskSourceEntry): boolean => s.url !== url);
      kept.push(entry);
      record.sources = kept;
      this.taskStore.save(item.bookKey, record);
      for (const l of live.listeners) { l.onUpdate(url, chapterCount, lastChapter, isAssociated, status); }
    };
    const wrappedMiss = (url: string): void => {
      if (!record.missedUrls.includes(url)) { record.missedUrls.push(url); }
      this.taskStore.save(item.bookKey, record);
      for (const l of live.listeners) { l.onMiss(url); }
    };
    // 进度广播给所有面板监听者（attach 的面板同样收到）
    const wrappedProgress = (done: number, removed: number, total: number): void => {
      for (const l of live.listeners) { if (l.onProgress) { l.onProgress(done, removed, total); } }
    };
    try {
      await this.runRefreshWorker(item, wrappedUpdate, wrappedMiss, wrappedProgress, null);
    } finally {
      // finally：异常也标 done 落盘+清内存任务（防下次attach挂死在running）
      record.status = 'done';
      this.taskStore.save(item.bookKey, record);
      this.liveTasks.delete(item.bookKey);
      for (const l of live.listeners) {
        const b = l as BatchTaskListener;
        if (b.dispose) { b.dispose(); }
      }
      for (const cb of live.doneCallbacks) { cb(); }
      FileLogger.getInstance().log(TAG, `[task.done] ${item.bookKey} sources=${record.sources.length} missed=${record.missedUrls.length}`);
    }
  }

  /**
   * 面板"缓存刷新"（手动重算，区别于首开自动任务）：
   * - 已有任务/刷新在跑 → 忽略返回 false（同书单任务实例；按钮置灰之外的双保险）
   * - 旧文件保持不动：影子任务纯内存累积（不落盘不广播），刷新期间界面继续显示旧结果
   * - 全部源跑完才一次落盘 = 原子替换旧文件 → onRebuilt（UI整表重置）→ replay 逐源重铺新结果
   * - 退出面板任务继续跑完（任务生命周期与面板无关，沿用首跑任务拍板）
   */
  async refreshTaskCache(item: BookshelfItem, onRebuilt: () => void,
    onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void,
    onMiss: (url: string) => void,
    onProgress: ((done: number, removed: number, total: number) => void) | null,
    onHit: ((url: string, bookUrl: string) => void) | null = null): Promise<boolean> {
    const live = this.liveTasks.get(item.bookKey);
    if (live && live.record.status === 'running') {
      FileLogger.getInstance().log(TAG, `[refresh.ignore] ${item.bookKey} task in flight`);
      return false;
    }
    const record = new SwitchTaskRecord();
    record.status = 'running';
    record.sources = [];
    record.missedUrls = [];
    const liveEntry: SwitchTaskLive = { record: record, listeners: [], isRefresh: true,
      total: BookSourceManager.getInstance().getSources().length, doneCallbacks: [] };
    this.liveTasks.set(item.bookKey, liveEntry);
    FileLogger.getInstance().log(TAG, `[refresh.start] ${item.bookKey}`);
    // 影子累积：不落盘（旧文件不动）、不广播（界面保持旧结果），只进内存 record
    const shadowUpdate = (url: string, chapterCount: number, lastChapter: string,
      isAssociated: boolean, status: string): void => {
      const entry = new SwitchTaskSourceEntry();
      entry.url = url;
      const src = BookSourceManager.getInstance().getSource(url);
      entry.name = src ? src.name : '';
      entry.bookUrl = this.getRefreshBookUrl(item.bookKey, url);
      entry.chapterCount = chapterCount;
      entry.lastChapter = lastChapter;
      const kept: SwitchTaskSourceEntry[] = record.sources.filter((s: SwitchTaskSourceEntry): boolean => s.url !== url);
      kept.push(entry);
      record.sources = kept;
      // 2026-11-19：每 10 条落一次盘。原来只在全部跑完才写文件，
      // 中途被杀/强退就一条缓存都不剩（用户实测"上次换源缓存没保留，重进又从头搜"）。
      if (record.sources.length % 10 === 0) { this.taskStore.save(item.bookKey, record); }
    };
    const shadowMiss = (url: string): void => {
      if (!record.missedUrls.includes(url)) { record.missedUrls.push(url); }
    };
    try {
      await this.runRefreshWorker(item, shadowUpdate, shadowMiss, onProgress, onHit);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'refresh worker error %s: %s', item.bookKey, String(e));
    } finally {
      // 全部跑完（含异常路径）：唯一一次落盘=原子替换旧文件，清内存任务
      record.status = 'done';
      this.taskStore.save(item.bookKey, record);
      this.liveTasks.delete(item.bookKey);
      FileLogger.getInstance().log(TAG, `[refresh.done] ${item.bookKey} sources=${record.sources.length} missed=${record.missedUrls.length}`);
    }
    // 文件已替换：UI 整表重置（onRebuilt）+ 逐源重铺新结果
    onRebuilt();
    this.replayTaskRecord(item, record, onUpdate, onMiss);
    return true;
  }

  /** 铺任务结果到面板（复用/attach共用）：entry→onUpdate（关联态现场重算），miss 按终态/进行中分别处理 */
  private replayTaskRecord(item: BookshelfItem, record: SwitchTaskRecord,
    onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void,
    onMiss: (url: string) => void): void {
    const hitUrls: string[] = [];
    for (const e of record.sources) {
      hitUrls.push(e.url);
      // 恢复 selectSource fast-path 映射（重启/复用后点选未关联源仍免现场搜）
      this.refreshBookUrls.set(item.bookKey + '|' + e.url, e.bookUrl);
      const associated = item.sourceUrls.includes(e.url) || item.activeSourceUrl === e.url;
      onUpdate(e.url, e.chapterCount, e.lastChapter, associated, '');
    }
    if (record.status === 'done') {
      // 终态：所有启用源不在结果里=miss（含任务跑完后才启用的源，缓存固定结果）
      const allSources = BookSourceManager.getInstance().getSources();
      for (const s of allSources) {
        if (!hitUrls.includes(s.url)) { onMiss(s.url); }
      }
    } else {
      // 进行中：只补已确认miss的源，pending源留"刷新中"等 listener 广播
      for (const url of record.missedUrls) { onMiss(url); }
    }
  }

  /**
   * 全或无制刷新主体（自 refreshAllSources 原样搬移，逻辑不变）：
   * - 阶段1：搜索（书名+作者双trim全等），20并发worker池
   * - 阶段2：探测章节数+末章名，20并发worker池
   * 超时兜底在 webview 内（bridge.html _withExecTimeout 30s 从实际执行起算，排队不计时）。
   * onProgress(done, removed, total)：每源判定完成（搜索miss或探测出结果）回调一次，末次必为 done===total。
   */
  private async runRefreshWorker(item: BookshelfItem,
    onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void,
    onMiss: (url: string) => void,
    onProgress: ((done: number, removed: number, total: number) => void) | null,
    onHit: ((url: string, bookUrl: string) => void) | null = null): Promise<void> {
    const srcMgr = BookSourceManager.getInstance();
    const sources = srcMgr.getSources();
    const total = sources.length;
    if (total === 0) return;
    let judged = 0; // 已判定源数（搜索miss即时判，搜索hit等探测出结果判）
    let removedCnt = 0; // 已移除源数

    // 2026-11-19：搜索 + 探测合并成**单条流水线**（原来两阶段串行：先全部搜完再全部探测，
    // 总耗时 = 搜索 + 探测；现在每个源在自己的 worker 里搜到即探，总耗时 ≈ 最慢那条链）。
    // 同主机仍串行（防单站并发被限流导致误判 miss），异主机并行。
    const buckets: BookSource[][] = groupByHost<BookSource>(sources, (x: BookSource): string => x.url);
    let bucketIdx = 0;
    const srcMgrLocal = srcMgr;
    const searchWorker = async (): Promise<void> => {
      while (true) {
        if (bucketIdx >= buckets.length) return;
        const bucket = buckets[bucketIdx];
        bucketIdx++;
        for (const source of bucket) {
          let hitBookUrl = '';
          let verdict = 'miss';
          try {
            const items: BookItem[] = await withTimeout<BookItem[]>(
              this.engine.search(source.code, item.bookName, 1), SOURCE_TIMEOUT_MS, []);
            const v = judgeRefreshSearch(items, item.bookName, item.author);
            FileLogger.getInstance().log(TAG, `[refresh.search] ${source.name} verdict=${v.verdict} items=${items.length}`);
            if (v.verdict === 'hit') { verdict = 'hit'; hitBookUrl = v.bookUrl; }
          } catch (e) {
            hilog.error(DOMAIN, TAG, 'refresh search error %s: %s', source.url, String(e));
          }
          if (verdict !== 'hit') {
            judged++; removedCnt++;
            onMiss(source.url);
            if (onProgress) { onProgress(judged, removedCnt, total); }
            await yieldToUi();
            continue;
          }
          // 搜到就立刻探（同一 worker 内，不排队等全量搜完）
          const stored = BookshelfManager.getInstance().getBookUrl(item.bookKey, source.url);
          const bookUrl = stored || hitBookUrl;
          const probed = await withTimeout<ProbeResult>(
            this.probeSourceChapterInfo(srcMgrLocal, source.url, bookUrl, item.bookKey), SOURCE_TIMEOUT_MS,
            { chapterCount: -1, lastChapter: '', contentBlocked: false });
          FileLogger.getInstance().log(TAG, `[refresh.probe] ${source.url} count=${probed.chapterCount} last=${probed.lastChapter}`);
          if (probed.chapterCount >= 0 && probed.lastChapter.trim() !== '') {
            this.refreshBookUrls.set(item.bookKey + '|' + source.url, bookUrl);
            const associated = item.sourceUrls.includes(source.url) || item.activeSourceUrl === source.url;
            if (onHit) { onHit(source.url, bookUrl); }
            judged++;
            const rowStatus = probed.contentBlocked ? '正文不可用' : '';
            onUpdate(source.url, probed.chapterCount, probed.lastChapter, associated, rowStatus);
            if (onProgress) { onProgress(judged, removedCnt, total); }
          } else {
            judged++; removedCnt++;
            onMiss(source.url);
            if (onProgress) { onProgress(judged, removedCnt, total); }
          }
          await yieldToUi();
        }
      }
    };
    const workers: Promise<void>[] = [];
    const workerCount = Math.min(Math.max(REFRESH_CONCURRENCY, 1), total);
    for (let i = 0; i < workerCount; i++) { workers.push(searchWorker()); }
    await Promise.all(workers);
    FileLogger.getInstance().log(TAG, `[refresh done] judged=${judged}/${total} removed=${removedCnt}`);
  }

  // ---------------- 移除（纯函数，UT可测） ----------------

  /**
   * 从 options 过滤掉一个源（全或无制：搜索miss/探测失败/超时/异常的统一出口）。
   * isCurrent 的源永不移除。纯函数：不改入参，返回过滤后的新数组——
   * 调用方必须用返回值重新赋值面板 @State 数组，否则 UI 不重渲染（哑弹根因，简报10-A）。
   */
  static removeSourceOption(options: SourceOption[], url: string): SourceOption[] {
    // [diag] 移除是唯一"源消失"路径，必打日志
    FileLogger.getInstance().log(TAG, `[removeSource] url=${url} count=${options.length}`);
    const kept: SourceOption[] = [];
    for (const o of options) {
      if (o.url === url && !o.isCurrent) { continue; }
      kept.push(o);
    }
    return kept;
  }

  /** 探测单源章节数和最新章名（bookInfo→chapterList），失败静默降级为 -1/空串 */
  async probeSourceChapterInfo(srcMgr: BookSourceManager, url: string, bookUrl: string, bookKey: string = ''): Promise<ProbeResult> {
    const fallback: ProbeResult = { chapterCount: -1, lastChapter: '', contentBlocked: false };
    try {
      const sourceCode = srcMgr.getSourceCode(url);
      if (!sourceCode) return fallback;
      const info = await this.engine.bookInfo(sourceCode, bookUrl);
      const tocUrl = (info && info.tocUrl) ? info.tocUrl : bookUrl;
      const chapters = await this.engine.chapterList(sourceCode, tocUrl);
      if (!chapters || chapters.length === 0) return fallback;
      // 2026-11-19：探测拿到的目录顺手缓存（键 bookKey@sourceUrl）——
      // 用户点这个源换源时直接复用，不必再花 10~40 秒重新拉一遍完整目录
      if (bookKey && chapters.length <= MAX_CACHEABLE_TOC) {
        try {
          ContentCache.getInstance().putChapterList(bookKey + '@' + url, JSON.stringify(chapters));
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'cache probed TOC failed: %s', String(e));
        }
      } else if (bookKey) {
        FileLogger.getInstance().log(TAG, `[probe.cache.skip] ${url} chapters=${chapters.length} (> ${MAX_CACHEABLE_TOC})`);
      }
      const ret: ProbeResult = {
        chapterCount: chapters.length,
        lastChapter: chapters[chapters.length - 1].name,
        contentBlocked: isContentRuleScripted(sourceCode)
      };
      return ret;
    } catch (e) {
      return fallback;
    }
  }

  /** 取刷新命中暂存的bookUrl（探测成功时写入），未命中返回空串 */
  private getRefreshBookUrl(bookKey: string, url: string): string {
    const v = this.refreshBookUrls.get(bookKey + '|' + url);
    return v || '';
  }

  /**
   * 点源切换（直接切换不检验——保存该源为当前源，后续初始化与默认打开书流程完全一致）：
   * - 已关联：直接 onSwitch；
   * - 未关联（面板可见=已通过搜索+探测过滤）：点击=关联+切换一气呵成——此刻才addBook。
   *   该源有刷新命中的bookUrl→直接addBook+onSwitch；无bookUrl例外：现场搜一次只为拿bookUrl
   *   （不校验书名作者），拿到即addBook+onSwitch，拿不到提示"未找到"不切换。
   */
  async selectSource(opt: SourceOption, bookKey: string,
    onUpdate: (url: string, status: string, isAssociated?: boolean) => void,
    onSwitch: (bookKey: string, url: string) => void, onClose: () => void): Promise<void> {
    const item = BookshelfManager.getInstance().getItem(bookKey);
    if (!item) return;
    FileLogger.getInstance().log(TAG, `[selectSource] ${opt.name} url=${opt.url} isAssociated=${opt.isAssociated} status=${opt.status}`);
    if (opt.isCurrent) return;
    if (opt.isAssociated) {
      onSwitch(bookKey, opt.url); onClose(); return;
    }
    let bookUrl = this.getRefreshBookUrl(bookKey, opt.url);
    if (!bookUrl) {
      // 例外：该源无bookUrl（还没刷新完/未命中）→ 现场搜一次只为拿bookUrl
      onUpdate(opt.url, '切换中...');
      const srcMgr = BookSourceManager.getInstance();
      const sourceCode = srcMgr.getSourceCode(opt.url);
      if (!sourceCode) { FileLogger.getInstance().log(TAG, `[selectSource] no sourceCode ${opt.url}`); onUpdate(opt.url, '未找到'); return; }
      try {
        const results = await this.engine.search(sourceCode, item.bookName, 1);
        FileLogger.getInstance().log(TAG, `[selectSource] on-demand ${opt.name} results=${results.length}`);
        if (results.length === 0) { onUpdate(opt.url, '未找到'); return; }
        bookUrl = results[0].bookUrl;
      } catch (e) {
        FileLogger.getInstance().log(TAG, `[selectSource] on-demand CATCH ${opt.name} err=${(e as Error).message}`);
        onUpdate(opt.url, '未找到');
        return;
      }
    }
    BookshelfManager.getInstance().addBook(item.bookName, item.author, opt.url, bookUrl, '');
    FileLogger.getInstance().log(TAG, `[selectSource] assoc ok ${opt.name} bookUrl=${bookUrl}`);
    onSwitch(bookKey, opt.url);
    onClose();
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

/** 具名重导出（UT按具名符号import；本体是SwitchSourceManager静态方法，语义不变） */
export const removeSourceOption: (options: SourceOption[], url: string) => SourceOption[] = SwitchSourceManager.removeSourceOption;

/**
 * 公告类"末章"不展示：镜像站把VIP上架公告挂在目录尾当最新章节（纯显示层判断，数据不动）
 */
export function isNoticeChapter(name: string): boolean {
  const n = name.trim();
  if (!n) return false;
  const KW = ['上架', '公告', '订阅', 'vip', 'VIP', '活动', '限免', '通知', '鸣谢'];
  return KW.some((k: string): boolean => n.includes(k));
}
