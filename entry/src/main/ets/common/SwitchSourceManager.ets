
import { BookSourceManager } from './BookSourceManager';
import { ContentCache } from './ContentCache';
import { BookshelfManager, BookshelfItem } from './BookshelfManager';
import { BookSourceEngine, BookItem } from './BookSourceEngine';
import { BookSource } from './BookSourceTypes';
import type { IBookSourceEngine } from './IBookSourceEngine';
import { TimerRegistry } from './TimerRegistry';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from './FileLogger';
import { isContentRuleScripted } from './ContentRuleSupport';
import { SwitchTaskStore, SwitchTaskRecord } from './SwitchTaskStore';
import { buildSourceOptions, upsertTaskSource, appendTaskMiss, planTaskReplay,
  shouldPersistTaskHit, shouldPersistTaskMiss, sortSourceOptionsFlocked, isStrictNameMatch,
  pickSwitchChapterIndex, isNoticeChapter, SourceOption, SourceLookup, TaskSourceEntry,
  ReplayItem, ReplayPlan } from './SwitchSourceFlow';
import { runSwitchRefreshPipeline, ProbeResult, RefreshSource, RefreshItemInfo,
  RefreshPorts, RefreshSink, hostOf, groupByHost } from './SwitchRefreshFlow';

const TAG = 'SwitchSourceManager';
const DOMAIN = 0x9901;
// 阶段1搜索并发。L4 后引擎是纯 ArkTS + 独立 HTTP 请求，不再有 WebView 单线程瓶颈；
// 20 → 40：194 个源的最坏耗时从 ~150s 降到 ~75s（单源仍受 httpFetch 15s 超时约束）。
// 2026-11-19：40 → 16。真机日志有 `[freeze] loop block 3126ms`：40 个并发同时解析 HTML/JSON
// 会把 ArkTS 主线程堵成 3 秒长任务，界面点不动。降到 16 后单轮峰值解析量减半，总耗时靠流水线弥补。
const REFRESH_CONCURRENCY = 16;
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

/** `SourceOption` / `ProbeResult` 与几个纯函数（排序/书名匹配/章节定位/公告章）都定义在两个 Flow 文件，
 *  本模块在文件末尾具名重导出，调用方 import 路径与签名不变。 */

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
 * 面板排序 / 严格书名匹配 / 章节定位 / 公告章判定都是纯函数，定义已下沉到 SwitchSourceFlow，
 * 本模块继续具名导出（调用方 import 路径与签名不变）。
 */

/**
 * 主机分组（hostOf / groupByHost）定义在 SwitchRefreshFlow —— 分桶调度属于流水线职责，
 * 本模块继续具名导出（调用方与既有 UT import 路径不变）。
 */

/**
 * 给 Promise 套硬超时：到点返回 fallback（原 Promise 继续跑但结果被丢弃）。
 * 为什么需要：worker 池里若某个源卡住（DNS 挂起/解析超大页面），整个池会少一个 worker，
 * 进度条停在中途不再前进（真机看到过 100/194 长时间不动）。
 */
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
    const enabled: SourceLookup[] = [];
    for (const s of allSources) { enabled.push({ url: s.url, name: s.name }); }
    const lookup = (url: string): SourceLookup | null => {
      const s = srcMgr.getSource(url);
      return s ? { url: s.url, name: s.name } : null;
    };
    return sortSourceOptionsFlocked(buildSourceOptions(item.activeSourceUrl, item.sourceUrls, enabled, lookup));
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
      const src = BookSourceManager.getInstance().getSource(url);
      const entry: TaskSourceEntry = {
        url: url, name: src ? src.name : '', bookUrl: this.getRefreshBookUrl(item.bookKey, url),
        chapterCount: chapterCount, lastChapter: lastChapter,
      };
      record.sources = upsertTaskSource(record.sources, entry);
      if (shouldPersistTaskHit('auto', record.sources.length)) { this.taskStore.save(item.bookKey, record); }
      for (const l of live.listeners) { l.onUpdate(url, chapterCount, lastChapter, isAssociated, status); }
    };
    const wrappedMiss = (url: string): void => {
      record.missedUrls = appendTaskMiss(record.missedUrls, url);
      if (shouldPersistTaskMiss('auto')) { this.taskStore.save(item.bookKey, record); }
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
      const src = BookSourceManager.getInstance().getSource(url);
      const entry: TaskSourceEntry = {
        url: url, name: src ? src.name : '', bookUrl: this.getRefreshBookUrl(item.bookKey, url),
        chapterCount: chapterCount, lastChapter: lastChapter,
      };
      record.sources = upsertTaskSource(record.sources, entry);
      // 2026-11-19：每 10 条落一次盘。原来只在全部跑完才写文件，
      // 中途被杀/强退就一条缓存都不剩（用户实测"上次换源缓存没保留，重进又从头搜"）。
      if (shouldPersistTaskHit('refresh', record.sources.length)) { this.taskStore.save(item.bookKey, record); }
    };
    const shadowMiss = (url: string): void => {
      record.missedUrls = appendTaskMiss(record.missedUrls, url);
      if (shouldPersistTaskMiss('refresh')) { this.taskStore.save(item.bookKey, record); }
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

  /** 铺任务结果到面板（复用/attach共用）：plan 给出 updates + misses，本方法只写 fast-path 并回调 */
  private replayTaskRecord(item: BookshelfItem, record: SwitchTaskRecord,
    onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void,
    onMiss: (url: string) => void): void {
    const allSources = BookSourceManager.getInstance().getSources();
    const enabledUrls: string[] = [];
    for (const s of allSources) { enabledUrls.push(s.url); }
    const itemInfo: ReplayItem = {
      activeSourceUrl: item.activeSourceUrl, sourceUrls: item.sourceUrls, enabledUrls: enabledUrls,
    };
    const plan: ReplayPlan = planTaskReplay(
      { status: record.status, sources: record.sources, missedUrls: record.missedUrls }, itemInfo);
    for (const u of plan.updates) {
      // 恢复 selectSource fast-path 映射（重启/复用后点选未关联源仍免现场搜）
      this.refreshBookUrls.set(item.bookKey + '|' + u.url, u.bookUrl);
      onUpdate(u.url, u.chapterCount, u.lastChapter, u.isAssociated, '');
    }
    for (const url of plan.misses) { onMiss(url); }
  }

  /**
   * 全或无制刷新主体：只做端口接线（引擎搜索/探测、书架 bookUrl、fast-path、日志、yield），
   * 分桶 / 串并行 / 命中判定 / miss 与进度收束都在 SwitchRefreshFlow.runSwitchRefreshPipeline。
   * 语义与拆分前一致：搜到即探、同主机串行、单源超时兜底、每源恰好一次进度、末次 done===total。
   */
  private async runRefreshWorker(item: BookshelfItem,
    onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string) => void,
    onMiss: (url: string) => void,
    onProgress: ((done: number, removed: number, total: number) => void) | null,
    onHit: ((url: string, bookUrl: string) => void) | null = null): Promise<void> {
    const srcMgr = BookSourceManager.getInstance();
    const sources = srcMgr.getSources();
    if (sources.length === 0) return;
    const buckets: BookSource[][] = groupByHost<BookSource>(sources, (x: BookSource): string => x.url);
    const info: RefreshItemInfo = {
      bookKey: item.bookKey, bookName: item.bookName, author: item.author,
      activeSourceUrl: item.activeSourceUrl, sourceUrls: item.sourceUrls,
    };
    const fallbackProbe: ProbeResult = { chapterCount: -1, lastChapter: '', contentBlocked: false };
    const searchBook = async (source: RefreshSource): Promise<string> => {
      let hitBookUrl = '';
      try {
        const items: BookItem[] = await withTimeout<BookItem[]>(
          this.engine.search(source.code, item.bookName, 1), SOURCE_TIMEOUT_MS, []);
        const v = judgeRefreshSearch(items, item.bookName, item.author);
        FileLogger.getInstance().log(TAG, `[refresh.search] ${source.name} verdict=${v.verdict} items=${items.length}`);
        if (v.verdict === 'hit') { hitBookUrl = v.bookUrl; }
      } catch (e) {
        hilog.error(DOMAIN, TAG, 'refresh search error %s: %s', source.url, String(e));
      }
      return hitBookUrl;
    };
    const probeSource = async (source: RefreshSource, bookUrl: string): Promise<ProbeResult> => {
      const probed = await withTimeout<ProbeResult>(
        this.probeSourceChapterInfo(srcMgr, source.url, bookUrl, item.bookKey), SOURCE_TIMEOUT_MS, fallbackProbe);
      FileLogger.getInstance().log(TAG, `[refresh.probe] ${source.url} count=${probed.chapterCount} last=${probed.lastChapter}`);
      return probed;
    };
    const storedBookUrl = (source: RefreshSource): string => BookshelfManager.getInstance().getBookUrl(item.bookKey, source.url);
    const writeHitBookUrl = (sourceUrl: string, bookUrl: string): void => {
      this.refreshBookUrls.set(item.bookKey + '|' + sourceUrl, bookUrl);
      if (onHit) { onHit(sourceUrl, bookUrl); }
    };
    const logLine = (message: string): void => { FileLogger.getInstance().log(TAG, message); };
    const ports: RefreshPorts = {
      searchBook: searchBook, probeSource: probeSource, storedBookUrl: storedBookUrl,
      onHitBookUrl: writeHitBookUrl, yieldToUi: yieldToUi, log: logLine,
    };
    const progressSink = (done: number, removed: number, total: number): void => {
      if (onProgress) { onProgress(done, removed, total); }
    };
    const sink: RefreshSink = { update: onUpdate, miss: onMiss, progress: progressSink };
    await runSwitchRefreshPipeline(info, buckets, REFRESH_CONCURRENCY, ports, sink);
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

/** 定义已搬到两个 Flow（纯逻辑层），调用方 import 路径与签名保持不变 */
export { SourceOption, ProbeResult, sortSourceOptionsFlocked, isStrictNameMatch, pickSwitchChapterIndex, isNoticeChapter, hostOf, groupByHost };
