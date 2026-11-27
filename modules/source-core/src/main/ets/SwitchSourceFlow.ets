/**
 * 换源面板数据与任务记录的纯变换（从 SwitchSourceManager 拆出的纯逻辑层）。
 *
 * 边界：本文件不 import 任何 *Manager / SwitchTaskStore / Storage / 引擎实现 / @kit.*，
 * 只做数据变换；IO、持久化、广播与 UI 回调全部留在 SwitchSourceManager（依赖方向 UI → Manager → Flow）。
 * 分层口径见 `AGENTS.md`「新增纯函数放 `*Flow/*Parser` 层，Manager 只做编排」。
 */

import { ChapterItem } from './BookSourceTypes';
import { findChapterByName } from './ChapterMatch';

/** 换源面板一行（原 SwitchSourceManager.SourceOption，搬定义不搬语义；原模块具名重导出） */
export interface SourceOption {
  url: string;
  name: string;
  isCurrent: boolean;
  isAssociated: boolean;
  status: string;
  chapterCount: number;
  lastChapter: string;
}

/** 更新一行源状态（纯函数）：与旧 SwitchSourceManager.updateSourceStatus 同语义 */
export function updateSourceOptionStatus(options: SourceOption[], idx: number, status: string,
  isAssociated?: boolean, chapterCount?: number, lastChapter?: string): SourceOption[] {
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

/** 引擎侧能提供的最小信息（名称按 url 查） */
export interface SourceLookup {
  url: string;
  name: string;
}

/** 任务记录单源结果的最小快照（与 SwitchTaskStore.SwitchTaskSourceEntry 同形，不用其类型以免反向依赖） */
export interface TaskSourceEntry {
  url: string;
  name: string;
  bookUrl: string;
  chapterCount: number;
  lastChapter: string;
}

/** 回放用的任务记录快照 */
export interface TaskReplayRecord {
  status: string;
  sources: TaskSourceEntry[];
  missedUrls: string[];
}

/** 回放时所需的书架现场信息（关联态按当前书架重算） */
export interface ReplayItem {
  activeSourceUrl: string;
  sourceUrls: string[];
  enabledUrls: string[];
}

/** 一条回放更新：Manager 负责写 fast-path 映射并回调 onUpdate */
export interface ReplayUpdate {
  url: string;
  bookUrl: string;
  chapterCount: number;
  lastChapter: string;
  isAssociated: boolean;
}

export interface ReplayPlan {
  updates: ReplayUpdate[];
  misses: string[];
}

/** 落盘节奏：auto=首跑任务（边算边存），refresh=手动缓存刷新（每 10 条 hit 才落盘） */
export type TaskScope = 'auto' | 'refresh';

/**
 * 面板选项：当前源 → 已关联源（按书架顺序、跳过查不到的）→ 其余启用源（状态"刷新中"）。
 * 纯函数：排序由调用方执行（sortSourceOptionsFlocked），这里只保证内容与标记。
 */
export function buildSourceOptions(activeSourceUrl: string, sourceUrls: string[], enabled: SourceLookup[],
  lookup: (url: string) => SourceLookup | null): SourceOption[] {
  const options: SourceOption[] = [];
  const current = lookup(activeSourceUrl);
  if (current) {
    options.push({
      url: activeSourceUrl, name: current.name, isCurrent: true, isAssociated: true,
      status: '', chapterCount: -1, lastChapter: '',
    });
  }
  for (const url of sourceUrls) {
    if (url === activeSourceUrl) continue;
    const s = lookup(url);
    if (s) {
      options.push({
        url: url, name: s.name, isCurrent: false, isAssociated: true,
        status: '', chapterCount: -1, lastChapter: '',
      });
    }
  }
  for (const s of enabled) {
    if (sourceUrls.indexOf(s.url) < 0 && s.url !== activeSourceUrl) {
      options.push({
        url: s.url, name: s.name, isCurrent: false, isAssociated: false,
        status: '刷新中', chapterCount: -1, lastChapter: '',
      });
    }
  }
  return options;
}

/** 同 url 先过滤再 push（与拆分前一致：被更新的条目移到末尾，其余保序，不产生重复） */
export function upsertTaskSource(entries: TaskSourceEntry[], entry: TaskSourceEntry): TaskSourceEntry[] {
  const kept: TaskSourceEntry[] = entries.filter((s: TaskSourceEntry): boolean => s.url !== entry.url);
  kept.push(entry);
  return kept;
}

/** miss 去重追加（只加没记过的 url） */
export function appendTaskMiss(missed: string[], url: string): string[] {
  if (missed.indexOf(url) >= 0) return missed;
  const next: string[] = [];
  for (const u of missed) { next.push(u); }
  next.push(url);
  return next;
}

/** 命中后是否立即落盘：首跑每源都落；手动刷新每累计 10 条落一次（防被杀丢全部缓存） */
export function shouldPersistTaskHit(scope: TaskScope, keptCount: number): boolean {
  if (scope === 'auto') return true;
  return keptCount % 10 === 0;
}

/** miss 后是否立即落盘：首跑落；手动刷新只进内存，全部跑完才一次原子替换 */
export function shouldPersistTaskMiss(scope: TaskScope): boolean {
  return scope === 'auto';
}

/**
 * 回放计划：done 终态把"启用源里没命中的"全部算 miss（含任务跑完后才启用的源）；
 * running 只回放已确认 miss（pending 源留给广播）。关联态按当前书架重算。
 */
export function planTaskReplay(record: TaskReplayRecord, item: ReplayItem): ReplayPlan {
  const updates: ReplayUpdate[] = [];
  const hitUrls: string[] = [];
  for (const e of record.sources) {
    hitUrls.push(e.url);
    const associated = item.sourceUrls.indexOf(e.url) >= 0 || item.activeSourceUrl === e.url;
    updates.push({
      url: e.url, bookUrl: e.bookUrl, chapterCount: e.chapterCount,
      lastChapter: e.lastChapter, isAssociated: associated,
    });
  }
  const misses: string[] = [];
  if (record.status === 'done') {
    for (const url of item.enabledUrls) {
      if (hitUrls.indexOf(url) < 0) { misses.push(url); }
    }
  } else {
    for (const url of record.missedUrls) { misses.push(url); }
  }
  return { updates: updates, misses: misses };
}

// ---------------------------------------------------------------------------
// 面板排序与章节定位（同为纯函数；从 SwitchSourceManager 下沉，原模块具名重导出，签名不变）
// ---------------------------------------------------------------------------

/** 排序稳定化包装（携带原下标） */
export interface SortWrap {
  opt: SourceOption;
  idx: number;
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

/** 公告类"末章"不展示：镜像站把VIP上架公告挂在目录尾当最新章节（纯显示层判断，数据不动） */
export function isNoticeChapter(name: string): boolean {
  const n = name.trim();
  if (!n) return false;
  const KW = ['上架', '公告', '订阅', 'vip', 'VIP', '活动', '限免', '通知', '鸣谢'];
  return KW.some((k: string): boolean => n.includes(k));
}

