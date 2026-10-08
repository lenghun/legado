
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
  probeStatus?: string; // '' | '探测失败'：仅 chapterCount<0 时由UI显示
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
  // 四级排序：matchType升序 → 无作者沉底(同级matchType内) → 章节数降序(-1沉底) → sourceCount降序兜底；
  // JS sort为稳定排序。无作者沉底只在同级matchType内生效，不跨级改变matchType优先序（spec"无作者条目沉底"场景）。
  arr.sort((a: SearchResult, b: SearchResult) => {
    const ta = getMatchType(a.name, keyword);
    const tb = getMatchType(b.name, keyword);
    if (ta !== tb) return ta - tb;
    // 同级matchType内，有作者条目排在无作者条目之前（沉底键先于章节数档位，否则无作者chapterCount=-1档位不同被提前return）
    const hasAuthorA = !!(a.author && a.author.trim());
    const hasAuthorB = !!(b.author && b.author.trim());
    if (hasAuthorA !== hasAuthorB) return hasAuthorA ? -1 : 1;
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

/**
 * 聚合搜索结果：先按清洗书名分组，组内按作者细分；
 * 同书名组内含空作者条目时并入第一个非空作者组（同名书大概率同书）。
 * 两个不同非空作者保持分开。
 */
export function aggregateResults(results: SearchResult[]): SearchResult[] {
  // 第一级：cleanName -> 组
  const byName = new Map<string, SearchResult[]>();
  for (const r of results) {
    const name = cleanNameOf(r.name);
    const arr = byName.get(name);
    if (arr) { arr.push(r); } else { byName.set(name, [r]); }
  }
  const out: SearchResult[] = [];
  byName.forEach((arr: SearchResult[]) => {
    const withAuthor: SearchResult[] = [];
    const noAuthor: SearchResult[] = [];
    for (const r of arr) { if (r.author && r.author.trim()) { withAuthor.push(r); } else { noAuthor.push(r); } }
    if (withAuthor.length === 0) {
      // 全部无作者：若多条则合并为一条（sourceCount累加）
      out.push(mergeSameBook(arr));
    } else {
      // 非空作者组内再按作者细分（不同作者不合并不误伤）
      const byAuthor = new Map<string, SearchResult[]>();
      for (const r of withAuthor) {
        const a = r.author.trim();
        const list = byAuthor.get(a);
        if (list) { list.push(r); } else { byAuthor.set(a, [r]); }
      }
      // 空作者条目并入第一个非空作者组（与该组一起mergeSameBook，sourceCount随之累加）
      if (noAuthor.length > 0) {
        const firstKey = withAuthor[0].author.trim();
        const firstGroup = byAuthor.get(firstKey);
        if (firstGroup) {
          for (const r of noAuthor) { firstGroup.push(r); }
        }
      }
      byAuthor.forEach((group: SearchResult[]) => { out.push(mergeSameBook(group)); });
    }
  });
  return out;
}

function cleanNameOf(name: string): string {
  // 复用makeSearchKey的清洗：trim + 去后缀。取分隔符'\u0001'前段即为清洗后书名
  return makeSearchKey(name, '').split('\u0001')[0].trim();
}

function mergeSameBook(group: SearchResult[]): SearchResult {
  if (group.length === 1) { return group[0]; }
  let count = 0;
  for (const r of group) { count += r.sourceCount; }
  const first = group[0];
  // lastChapter取章节信息最全的一条（chapterCount最大的）
  let best = first;
  for (const r of group) { if (r.chapterCount > best.chapterCount) { best = r; } }
  const merged: SearchResult = { name: best.name, author: best.author, bookUrl: best.bookUrl,
    coverUrl: best.coverUrl, lastChapter: best.lastChapter, sourceCount: count, isLocal: best.isLocal,
    chapterCount: best.chapterCount, matchType: best.matchType, probeStatus: best.probeStatus };
  return merged;
}
