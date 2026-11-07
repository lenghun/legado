
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from './FileLogger';

const TAG = 'SearchSort';
const DIAG_DOMAIN = 0x9901;

/**
 * 搜书管线诊断日志双通道：hilog + FileLogger 一次调用同时写。
 * FileLogger.log 为内存队列缓冲（1s去抖/5s周期批量flush），非逐条同步IO，热路径安全。
 */
export function logDiag(tag: string, msg: string): void {
  hilog.info(DIAG_DOMAIN, tag, msg);
  FileLogger.getInstance().log(tag, msg);
}

export interface SearchResult {
  name: string;
  author: string;
  bookUrl: string;
  coverUrl: string;
  lastChapter: string;
  sourceCount: number;
  isLocal: boolean;
  chapterCount: number; // 接口字段保留：搜索侧恒 -1（章节数探测已删，仅换源侧有真实章节数）
  matchType?: number; // 由 sortResults 填充（0-3），仅供调试观察
  probeStatus?: string; // 接口字段保留：搜索侧不再写入（探测已删）
}

export enum MatchType {
  EQUAL = 0,
  TAGS = 1,
  CONTAINS = 2,
  OTHER = 3,
}

export function getMatchType(name: string, keyword: string): MatchType {
  const k = keyword.trim();
  if (k.length === 0) return MatchType.OTHER;
  const n = name.trim();
  if (n === k) return MatchType.EQUAL;
  const tokens = n.split(/[\s,，、·\-_：:]+/).filter((t: string) => t.length > 0);
  if (tokens.includes(k)) return MatchType.TAGS;
  if (n.toLowerCase().includes(k.toLowerCase())) return MatchType.CONTAINS;
  return MatchType.OTHER;
}

/**
 * 去重键：书名trim + '\u0001' + 作者trim，整体小写。
 * v2.3.1 精简：不再剥"全集/完结版"等后缀、不再归一author变体——键=原始书名+作者（trim+小写）。
 */
export function makeSearchKey(name: string, author: string): string {
  return (name.trim() + '\u0001' + author.trim()).toLowerCase();
}

export function sortResults(results: SearchResult[], keyword: string): SearchResult[] {
  logDiag(TAG, `[sort] keyword=${JSON.stringify(keyword)} in=${results.length}`);
  const arr = [...results];
  const k: string = keyword.trim();
  // 两级排序（2026-11-08 用户拍板）：
  //   1) 书名 trim 后与搜索词**完全一致**的置顶（唯一的特权档）
  //   2) 其余一律按 sourceCount 降序 —— TAGS/CONTAINS 不再享有中间优先级
  //   3) 本地书不参与排名（恒后置且保序）：本地书只在书架，不进网络搜书结果
  // JS sort 稳定：同档同源数保持入参顺序。
  arr.sort((a: SearchResult, b: SearchResult) => {
    if (a.isLocal !== b.isLocal) {
      return a.isLocal ? 1 : -1;
    }
    if (a.isLocal && b.isLocal) {
      return 0; // 两条本地书之间不比较（保序）
    }
    const ea: boolean = k.length > 0 && a.name.trim() === k;
    const eb: boolean = k.length > 0 && b.name.trim() === k;
    if (ea !== eb) {
      return ea ? -1 : 1;
    }
    return b.sourceCount - a.sourceCount;
  });
  // 诊断日志：排序出口前3条快照（ArkTS禁无类型字面量，逐条拼接）
  const top3: string = arr.slice(0, 3).map((r: SearchResult): string => {
    const mt: MatchType = getMatchType(r.name, keyword);
    return `{n:${JSON.stringify(r.name)},a:${JSON.stringify(r.author)},mt:${mt}}`;
  }).join(',');
  logDiag(TAG, `[sort.top] ${top3}`);
  return arr;
}
