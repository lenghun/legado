import { Storage } from '@audiobook/shared-infra';

/**
 * 换源任务缓存存储（设计: docs/design/换源当日任务缓存机制-2026-10-24.md，9号简报修正：永不过期+手动刷新）：
 * - 任务粒度按书：每本书一份任务文件，键 switch_task_{bookKey哈希}（无日期段——结果永不过期）
 * - 复用条件（硬校验）：文件完整（JSON可解析+必备字段类型齐全）→ 复用，无论多旧
 * - 不满足复用条件（文件不在/不完整）→ 调用方起新任务
 * - 边算边存仅限首跑任务；手动"缓存刷新"任务全程内存累积，全部跑完才一次落盘（原子替换旧文件）
 */

/** 换源任务单源结果条目（探测成功才记录：章节数+末章都有数据） */
export class SwitchTaskSourceEntry {
  url: string = '';
  name: string = '';
  bookUrl: string = '';
  chapterCount: number = -1;
  lastChapter: string = '';
}

/** 换源任务记录：status='running'（任务进行中）| 'done'（终态，直接复用不重算——永不过期，无日期字段） */
export class SwitchTaskRecord {
  status: string = 'running';
  sources: SwitchTaskSourceEntry[] = [];
  missedUrls: string[] = [];
}

/** bookKey 稳定哈希（djb2变体，模大素数避免位运算；书名作者已含在bookKey内） */
export function switchTaskBookHash(bookKey: string): string {
  let h = 5381;
  for (let i = 0; i < bookKey.length; i++) {
    h = (h * 33 + bookKey.charCodeAt(i)) % 2147483647;
  }
  return h.toString(16);
}

/** 任务存储键：switch_task_{哈希}（书标识在键内；无日期段=结果永不过期，重算由手动"缓存刷新"触发） */
export function makeSwitchTaskKey(bookKey: string): string {
  return `switch_task_${switchTaskBookHash(bookKey)}`;
}

/**
 * 解析并校验任务记录（复用条件的硬校验，任一不符返回 null = 不完整，调用方起新任务）：
 * - JSON 解析失败 / 非对象 / status 非 running|done
 * - sources 非数组 / 条目字段缺失或类型不符（chapterCount 须为 ≥0 的 number）
 * - missedUrls 缺省视为 []，有则须为 string[]（元素类型不符→null）
 */
export function parseSwitchTaskRecord(raw: string): SwitchTaskRecord | null {
  const trimmed = raw.trim();
  if (!trimmed || !trimmed.startsWith('{')) return null;
  let obj: Record<string, Object>;
  try { obj = JSON.parse(trimmed) as Record<string, Object>; } catch (e) { return null; }
  if (!obj) return null;
  const status = obj['status'];
  if (status !== 'running' && status !== 'done') return null;
  const rawSources = obj['sources'];
  if (!Array.isArray(rawSources)) return null;
  const sources: SwitchTaskSourceEntry[] = [];
  const sourceArr = rawSources as Object[];
  for (const it of sourceArr) {
    const e = it as Record<string, Object>;
    if (!e) return null;
    const url = e['url'];
    const name = e['name'];
    const bookUrl = e['bookUrl'];
    const chapterCount = e['chapterCount'];
    const lastChapter = e['lastChapter'];
    if (typeof url !== 'string' || typeof name !== 'string' || typeof bookUrl !== 'string'
      || typeof chapterCount !== 'number' || typeof lastChapter !== 'string') return null;
    if (chapterCount < 0) return null;
    const entry = new SwitchTaskSourceEntry();
    entry.url = url as string;
    entry.name = name as string;
    entry.bookUrl = bookUrl as string;
    entry.chapterCount = chapterCount as number;
    entry.lastChapter = lastChapter as string;
    sources.push(entry);
  }
  let missedUrls: string[] = [];
  const rawMissed = obj['missedUrls'];
  if (rawMissed !== undefined && rawMissed !== null) {
    if (!Array.isArray(rawMissed)) return null;
    const missedArr = rawMissed as Object[];
    for (const it of missedArr) {
      if (typeof it !== 'string') return null;
    }
    const missed: string[] = [];
    for (const it of missedArr) { missed.push(it as string); }
    missedUrls = missed;
  }
  const rec = new SwitchTaskRecord();
  rec.status = status as string;
  rec.sources = sources;
  rec.missedUrls = missedUrls;
  return rec;
}

/** 任务文件IO抽象（UT注入内存实现，生产走 Storage 文件） */
export interface SwitchTaskIo {
  read(key: string): string;
  write(key: string, data: string): void;
}

/** 生产实现：filesDir/{key}.json（沿用现有 JSON 文件模式，openSync try/finally closeSync 在 Storage 内） */
class StorageSwitchTaskIo implements SwitchTaskIo {
  read(key: string): string {
    return Storage.getInstance().getFile(key + '.json', '');
  }

  write(key: string, data: string): void {
    Storage.getInstance().putFile(key + '.json', data);
  }
}

/** 换源任务缓存存取入口：load=复用判定（永不过期），save=落盘（首跑边算边存/手动刷新跑完一次替换） */
export class SwitchTaskStore {
  private io: SwitchTaskIo;

  constructor(io: SwitchTaskIo) {
    this.io = io;
  }

  static createDefault(): SwitchTaskStore {
    return new SwitchTaskStore(new StorageSwitchTaskIo());
  }

  /** 读任务记录：无文件/不完整 → null（=起新任务）；running 也返回（调用方区分处理） */
  load(bookKey: string): SwitchTaskRecord | null {
    const key = makeSwitchTaskKey(bookKey);
    return parseSwitchTaskRecord(this.io.read(key));
  }

  /** 落盘任务记录（首跑任务每次 update/miss/done 全量写；手动刷新任务仅全部跑完调用一次=原子替换旧文件） */
  save(bookKey: string, record: SwitchTaskRecord): void {
    const key = makeSwitchTaskKey(bookKey);
    this.io.write(key, JSON.stringify(record));
  }
}
