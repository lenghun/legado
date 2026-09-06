
export interface SearchResult {
  name: string;
  author: string;
  bookUrl: string;
  coverUrl: string;
  lastChapter: string;
  sourceCount: number;
  isLocal: boolean;
  chapterCount: number; // -1 = 未探测/探测失败，探测成功后随节流刷新更新
  matchType?: number; // 由 sortResults 填充（0-3），仅供调试观察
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

export function sortResults(results: SearchResult[], keyword: string): SearchResult[] {
  const arr = [...results];
  // 三级排序：matchType升序 → 章节数降序(-1沉底) → sourceCount降序兜底；JS sort为稳定排序
  arr.sort((a: SearchResult, b: SearchResult) => {
    const ta = getMatchType(a.name, keyword);
    const tb = getMatchType(b.name, keyword);
    if (ta !== tb) return ta - tb;
    const ca = a.chapterCount;
    const cb = b.chapterCount;
    if (ca >= 0 && cb >= 0 && ca !== cb) return cb - ca;
    if (ca >= 0 && cb < 0) return -1;
    if (ca < 0 && cb >= 0) return 1;
    return b.sourceCount - a.sourceCount;
  });
  return arr;
}

const DEDUP_SUFFIXES: string[] = ['全集', '完结版', '完整版', '精校版', '无删减', '无错字'];

export function makeSearchKey(name: string, author: string): string {
  let cleanName = name.trim();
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
