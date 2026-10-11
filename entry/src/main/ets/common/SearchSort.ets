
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

// 书源把分类词拼进author（"米高二\n奇幻"）时，换行后的段若为已知分类词则丢弃
const AUTHOR_CATEGORY_WORDS: string[] = ['玄幻', '奇幻', '都市', '同人', '历史', '军事', '游戏', '其他'];

const AUTHOR_INVISIBLE_WS: RegExp = /[\u0000-\u0009\u000B\u000C\u000E-\u001F\u00A0\u2007\u202F\uFEFF\u3000\uE000-\uF8FF]/g;

/**
 * author规范化清洗（聚合入口统一归一，修复同书author变体裂组）：
 * 1. 去Unicode空白（\u000B\f\u00A0\u2007\u202F\uFEFF等）+控制字符（\t等，
\n留给拆段）+私用区字符（\uE000-\uF8FF图标字体隐形前缀）+首尾trim
 * 2. 中间换行：换行后的段若整体为已知分类词则整段丢弃，否则压缩换行拼接
 * 3. 去"作者：/作者:"前缀（全角/半角冒号）
 * 返回空字符串表示无作者。
 */
export function normalizeAuthor(raw: string): string {
  let s = raw.replace(AUTHOR_INVISIBLE_WS, '').trim();
  if (s.length === 0) { return ''; }
  // 按换行拆段：首段保留，后续段为分类词则丢弃，否则拼回（不再裂组但不完美）
  const segments = s.split(/\u000D\u000A|\u000A|\u000D/);
  let kept = segments[0];
  for (let i = 1; i < segments.length; i++) {
    const seg = segments[i].replace(AUTHOR_INVISIBLE_WS, '').trim();
    if (seg.length === 0) { continue; }
    let isCategory = false;
    for (const w of AUTHOR_CATEGORY_WORDS) {
      if (seg === w) { isCategory = true; break; }
    }
    if (!isCategory) { kept += seg; }
  }
  s = kept.trim();
  // 去"作者：/作者:"前缀（两种冒号均3字符），去前缀后再trim（如"\u3000作者： 我吃西红柿"已被上方trim处理）
  if (s.startsWith('作者：') || s.startsWith('作者:')) {
    s = s.substring(3).trim();
  }
  return s;
}

export function sortResults(results: SearchResult[], keyword: string): SearchResult[] {
  logDiag(TAG, `[sort] keyword=${JSON.stringify(keyword)} in=${results.length}`);
  // 入口就地归一author：排序/展示全部受益（"无作者沉底"键在归一后判定才准确）
  for (const r of results) { r.author = normalizeAuthor(r.author); }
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
  // 诊断日志：排序出口前3条快照（ArkTS禁无类型字面量，逐条拼接）
  const top3: string = arr.slice(0, 3).map((r: SearchResult): string => {
    const mt: MatchType = getMatchType(r.name, keyword);
    return `{n:${JSON.stringify(r.name)},a:${JSON.stringify(r.author)},mt:${mt}}`;
  }).join(',');
  logDiag(TAG, `[sort.top] ${top3}`);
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
  // author段走normalizeAuthor归一：书架键与网络键对齐（空author归一后仍''，书架空author键不受影响）
  return (cleanName + '\u0001' + normalizeAuthor(author)).toLowerCase();
}

/**
 * 聚合搜索结果：先按清洗书名分组，组内按作者细分；
 * 同书名组内含空作者条目时并入第一个非空作者组（同名书大概率同书）。
 * 两个不同非空作者保持分开。
 */
export function aggregateResults(results: SearchResult[]): SearchResult[] {
  // 诊断日志：聚合入口条目数
  logDiag(TAG, `[agg] in=${results.length}`);
  // 入口就地归一author：去换行/作者:前缀/分类段，修复同书author变体裂组
  let normalizedCount = 0;
  for (const r of results) {
    const na = normalizeAuthor(r.author);
    if (na !== r.author) { normalizedCount++; }
    r.author = na;
    // 入口就地归一name（与normalizeAuthor同位置）：书单坨取首段/[object Object]置空
    r.name = normalizeName(r.name);
  }
  logDiag(TAG, `[agg] normalize changed=${normalizedCount}/${results.length}`);
  // 第一级：cleanName -> 组（name已入口归一，书单坨/[object Object]在归一后分组）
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
    // 诊断日志：每组处理完的快照（JSON.stringify暴露不可见字符）
    logDiag(TAG, `[agg.group] clean=${JSON.stringify(cleanNameOf(arr[0].name))} withAuthor=${withAuthor.length} noAuthor=${noAuthor.length} out=${out.length}`);
  });
  // 诊断日志：聚合出口全量快照
  logDiag(TAG, `[agg] in=${results.length} totalOut=${out.length}`);
  for (const o of out) {
    logDiag(TAG, `[agg.out] name=${JSON.stringify(o.name)} author=${JSON.stringify(o.author)} src=${o.sourceCount} chap=${o.chapterCount}`);
  }
  return out;
}

function cleanNameOf(name: string): string {
  // 复用makeSearchKey的清洗：trim + 去后缀。取分隔符'\u0001'前段即为清洗后书名
  return makeSearchKey(name, '').split('\u0001')[0].trim();
}

/**
 * name规范化清洗（聚合入口统一归一，与normalizeAuthor同模式，修复日志实锤两类脏name）：
 * 1. 去Unicode空白（\u00A0\u2007\u202F\uFEFF\u3000等，\n留给拆段）+控制字符+私用区字符
 * 2. 含'[object Object]'子串（JS对象数组直接toString的序列化事故）→ 真实书名不可恢复 → 返回''
 * 3. 内部换行≥2段（书单坨：源站搜索结果页解析错误把整个列表页文本塞进name）→ 取第一个非空段；
 *    该段为纯符号/空 → 返回''让聚合降级。仅1个换行不判书单坨（author曾有"米高二\n奇幻"类
 *    单换行变体，name单换行可能只是软换行，不动）。
 * 返回空字符串表示无有效书名（分组键降级，不与正常书名误合并）。
 */
const NAME_INVISIBLE_WS: RegExp = /[\u0000-\u0009\u000B\u000C\u000E-\u001F\u00A0\u2007\u202F\uFEFF\u3000\uE000-\uF8FF]/g;
// 纯符号判定（替代\p{P}/\p{S} unicode属性类，规避ArkTS正则兼容性）：ASCII标点/符号 + CJK标点
const NAME_SYMBOL_CHARS: string = '!"#$%&\'()*+,-./:;<=>?@[\\]^_`{|}~·、，。：；！？…—~“”‘’（）《》〈〉【】〔〕';
const NAME_PURE_SYMBOL: RegExp = new RegExp('^[' + NAME_SYMBOL_CHARS.replace(/[\\\]\^\-]/g, '\\$&') + '\\s\\uE000-\\uF8FF]*$');

export function normalizeName(raw: string): string {
  let s = raw.replace(NAME_INVISIBLE_WS, '');
  if (s.length === 0) { return ''; }
  if (s.includes('[object Object]')) { return ''; }
  const segments = s.split(/\u000D\u000A|\u000A|\u000D/);
  // 单段（无内部换行）：trim后原样保留（已有makeSearchKey链负责去后缀，这里不重复）
  if (segments.length < 2) { return segments[0].trim(); }
  // 书单坨（≥2段）：取第一个非空段；该段纯符号 → 整体置空
  for (const seg0 of segments) {
    const seg = seg0.replace(NAME_INVISIBLE_WS, '').trim();
    if (seg.length === 0) { continue; }
    if (NAME_PURE_SYMBOL.test(seg)) { return ''; }
    return seg;
  }
  return '';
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
