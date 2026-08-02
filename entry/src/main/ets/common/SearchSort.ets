/**
 * SearchSort — 搜索结果四级排序纯函数。
 * 参考 Legado 排序规则：equal > tags > contains > other。
 *
 * matchType:
 *   0 = equal    书名完全等于关键词
 *   1 = tags     关键词作为独立词出现（按分隔符切分后命中）
 *   2 = contains 书名包含关键词（非独立词）
 *   3 = other    不含关键词
 *
 * 排序：matchType 升序，再按 sourceCount 降序。纯函数，不修改入参数组。
 */

export interface SearchResult {
  name: string;
  author: string;
  bookUrl: string;
  coverUrl: string;
  lastChapter: string;
  sourceCount: number;
  isLocal: boolean;
  matchType?: number; // 由 sortResults 填充（0-3），仅供调试观察
}

export enum MatchType {
  EQUAL = 0,
  TAGS = 1,
  CONTAINS = 2,
  OTHER = 3,
}

/** 判断书名与关键词的匹配等级（0=equal, 1=tags, 2=contains, 3=other） */
export function getMatchType(name: string, keyword: string): MatchType {
  const k = keyword.trim();
  if (k.length === 0) return MatchType.OTHER;
  const n = name.trim();
  if (n === k) return MatchType.EQUAL;
  // 独立词：按常见分隔符切分后命中。
  // ponytail: 正则 \w 边界对中文无效（CJK 全是非 \w），用 split 才能区分"斗破苍穹 全集"与"斗破苍穹全集"
  const tokens = n.split(/[\s,，、·\-_：:]+/).filter((t: string) => t.length > 0);
  if (tokens.includes(k)) return MatchType.TAGS;
  if (n.toLowerCase().includes(k.toLowerCase())) return MatchType.CONTAINS;
  return MatchType.OTHER;
}

/** 对搜索结果按四级规则排序，返回新数组（不修改入参） */
export function sortResults(results: SearchResult[], keyword: string): SearchResult[] {
  const arr = [...results];
  arr.sort((a: SearchResult, b: SearchResult) => {
    const ta = getMatchType(a.name, keyword);
    const tb = getMatchType(b.name, keyword);
    if (ta !== tb) return ta - tb;
    return b.sourceCount - a.sourceCount;
  });
  return arr;
}

/** 搜索去重后缀 — 同书不同源可能带"全集"/"完结版"等后缀 */
const DEDUP_SUFFIXES: string[] = ['全集', '完结版', '完整版', '精校版', '无删减', '无错字'];

/** 搜索去重 key：去掉常见后缀后再比较，合并"斗破苍穹全集"与"斗破苍穹" */
export function makeSearchKey(name: string, author: string): string {
  let cleanName = name.trim();
  // 循环剥除后缀，直到无后缀可剥（修复多后缀只剥一个的 bug）
  let changed = true;
  while (changed) {
    changed = false;
    for (const suffix of DEDUP_SUFFIXES) {
      if (cleanName.endsWith(suffix)) {
        cleanName = cleanName.slice(0, cleanName.length - suffix.length).trim();
        changed = true;
        break;
      }
    }
  }
  return (cleanName + '\u0001' + author.trim()).toLowerCase();
}
