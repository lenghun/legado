import { BookItem, BookInfo, ChapterItem } from '@audiobook/source-core';
import {
  DomNode, RuleRoot, applyRule, parseHtml, queryAll, fullUrl, parseSearchUrl, applyItemTemplate, textContent, innerHtml, docTitle,
} from '@audiobook/source-core';
import { httpFetch } from '../platform/HttpHelper';
import { FileLogger } from '@audiobook/shared-infra';
import { util } from '@kit.ArkTS';
import { primeAjaxCache, clearAjaxCache } from '@audiobook/source-core';

const TAG = 'ArkBookSourceEngine';

/** HTTP 注入点：生产用 httpFetch，UT 用假实现（可编程返回，便于离线验证） */
export type SourceFetch = (url: string, method: string, body: string, headersJson: string) => Promise<string>;

const MAX_TOC_PAGES = 50;
const MAX_CONTENT_PAGES = 50;
const MAX_SNIFF_DEPTH = 3;
const MAX_SNIFF_FETCH = 2;
/** 正文抢救：常见正文容器（规则取空时才用） */
const FALLBACK_CONTAINERS: string[] = ['#content', '.content', '#partContent', '.article-content',
  '#chaptercontent', '#booktxt', '#nr1', '#nr', '#TextContent', 'article'];

interface RuleContentObj {
  content?: string;
  nextContentUrl?: string;
  replaceRegex?: string;
}

interface RuleSearch {
  bookList?: string;
  name?: string;
  author?: string;
  bookUrl?: string;
  coverUrl?: string;
  intro?: string;
  lastChapter?: string;
  kind?: string;
}

interface RuleToc {
  chapterList?: string;
  chapterName?: string;
  chapterUrl?: string;
  nextTocUrl?: string;
}

interface RuleBookInfo {
  name?: string;
  author?: string;
  coverUrl?: string;
  intro?: string;
  kind?: string;
  lastChapter?: string;
  tocUrl?: string;
}

interface LegadoSource {
  bookSourceUrl?: string;
  searchUrl?: string;
  header?: string;
  ruleSearch?: RuleSearch;
  ruleToc?: RuleToc;
  ruleBookInfo?: RuleBookInfo;
  ruleContent?: RuleContentObj | string;
}

/** 从规则里取"内容规则串"（ruleContent 可能是字符串或 {content:...}） */
function contentRuleOf(src: LegadoSource): RuleContentObj {
  const rc = src.ruleContent;
  if (rc === undefined || rc === null) { return {}; }
  if (typeof rc === 'string') { return { content: rc }; }
  return rc as RuleContentObj;
}

/**
 * A 类源特例（与 bridge 同语义）：规则体字面量就是 baseUrl → 正文就是章节链接本身。
 * 只做字面量匹配，不执行脚本。
 */
export function detectLiteralLinkRule(rule: string): boolean {
  let body = '';
  const t = (rule === undefined || rule === null ? '' : rule).trim();
  if (t.indexOf('@js:') === 0) { body = t.substring(4); }
  else if (/^<js>/i.test(t)) { body = t.replace(/^<js>/i, '').replace(/<\/js>\s*$/i, ''); }
  else { return false; }
  body = body.trim().replace(/;\s*$/, '').trim();
  return body === 'baseUrl' || /^(['"])[^'"]*\1\s*\+\s*baseUrl$/.test(body)
    || /^baseUrl\s*\+\s*(['"])[^'"]*\1$/.test(body);
}

/** 在 JSON 里挑「最长且最像正文」的字符串（与 bridge 的 sniffer 同思路，但不做语速/导航词启发式） */
export function pickLongestText(obj: Object, depth: number = 0): string {
  if (obj === null || obj === undefined || depth > 6) { return ''; }
  if (typeof obj === 'string') { return obj as string; }
  let best = '';
  if (Array.isArray(obj)) {
    for (const v of obj as Object[]) {
      const s = pickLongestText(v, depth + 1);
      if (s.length > best.length) { best = s; }
    }
    return best;
  }
  if (typeof obj !== 'object') { return ''; }
  const rec = obj as Record<string, Object>;
  for (const k of Object.keys(rec)) {
    const s = pickLongestText(rec[k], depth + 1);
    if (s.length > best.length) { best = s; }
  }
  return best;
}


/** 纯实现 base64 → UTF-8 文本（不依赖 util，单测与 PC 侧也能跑） */
export function decodeBase64ToUtf8(b64: string): string {
  const table = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  const clean = b64.replace(/[\r\n\s]/g, '');
  const bytes: number[] = [];
  let buffer = 0;
  let bits = 0;
  for (let i = 0; i < clean.length; i++) {
    const ch = clean.charAt(i);
    if (ch === '=') { break; }
    const v = table.indexOf(ch);
    if (v < 0) { continue; }
    buffer = (buffer << 6) | v;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      bytes.push((buffer >> bits) & 0xff);
    }
  }
  // UTF-8 解码
  let out = '';
  let i = 0;
  while (i < bytes.length) {
    const b0 = bytes[i];
    if (b0 < 0x80) { out += String.fromCharCode(b0); i += 1; continue; }
    if (b0 < 0xE0 && i + 1 < bytes.length) {
      out += String.fromCharCode(((b0 & 0x1f) << 6) | (bytes[i + 1] & 0x3f)); i += 2; continue;
    }
    if (b0 < 0xF0 && i + 2 < bytes.length) {
      out += String.fromCharCode(((b0 & 0x0f) << 12) | ((bytes[i + 1] & 0x3f) << 6) | (bytes[i + 2] & 0x3f));
      i += 3; continue;
    }
    if (i + 3 < bytes.length) {
      const cp = ((b0 & 0x07) << 18) | ((bytes[i + 1] & 0x3f) << 12) | ((bytes[i + 2] & 0x3f) << 6) | (bytes[i + 3] & 0x3f);
      out += String.fromCharCode(0xD800 + ((cp - 0x10000) >> 10), 0xDC00 + ((cp - 0x10000) & 0x3ff));
      i += 4; continue;
    }
    i += 1;
  }
  return out;
}



/**
 * 提取源里字面量 java.ajax('...') / java.ajax("...") 的 URL（最多 maxCount 个）。
 * 纯函数：单双引号都必须识别；非 http 开头的忽略。
 */
export function extractAjaxUrls(sourceCode: string, maxCount: number = 2): string[] {
  const marker = 'java.ajax(';
  const urls: string[] = [];
  let from = 0;
  while (urls.length < maxCount) {
    const at = sourceCode.indexOf(marker, from);
    if (at < 0) { break; }
    from = at + marker.length;
    let i = from;
    while (i < sourceCode.length && (sourceCode.charAt(i) === ' ' || sourceCode.charAt(i) === '\t')) { i++; }
    const quote = sourceCode.charAt(i);
    if (quote !== '\'' && quote !== '"') { continue; }
    const close = sourceCode.indexOf(quote, i + 1);
    if (close < 0) { continue; }
    const u = sourceCode.substring(i + 1, close);
    if (u.indexOf('http') === 0) { urls.push(u); }
  }
  return urls;
}

export class ArkBookSourceEngine {
  private fetchFn: SourceFetch;

  constructor(fetchFn: SourceFetch = httpFetch) {
    this.fetchFn = fetchFn;
  }

  private parseSource(sourceCode: string): LegadoSource {
    try {
      return JSON.parse(sourceCode) as LegadoSource;
    } catch (e) {
      FileLogger.getInstance().logCritical(TAG, `parseSource failed: ${String(e)}`);
      return {} as LegadoSource;
    }
  }

  private headersOf(src: LegadoSource): string {
    const h = src.header;
    return (h === undefined || h === null || h.length === 0) ? '{}' : h;
  }

  private isJsonText(s: string): boolean {
    const t = s.trimStart();
    return t.startsWith('{') || t.startsWith('[');
  }


  /** 响应是 base64(JSON) 时解出明文（P6，2026-11-08；实测有 API 源这么返回） */
  private tryDecodeBase64(raw: string): string {
    const t = raw.trim();
    if (t.length < 40) { return ''; }
    if (!/^[A-Za-z0-9+/=\r\n]+$/.test(t)) { return ''; }
    let text = '';
    try {
      const helper = new util.Base64Helper();
      const bytes = helper.decodeSync(t);
      const dec = new util.TextDecoder('utf-8').decodeToString(bytes);
      // 单测 stub 环境下 decodeToString 会返回非字符串对象，必须校验类型
      text = typeof dec === 'string' ? dec as string : '';
    } catch (e) {
      text = '';
    }
    if (text.length === 0) {
      text = decodeBase64ToUtf8(t); // 无 util（Node/单测）或宿主异常：纯实现兜底
    }
    if (text.length === 0) { return ''; }
    const head = text.trimStart();
    return (head.charAt(0) === '{' || head.charAt(0) === '[') ? text : '';
  }

  private parseRoot(raw: string): RuleRoot {
    const decoded = this.tryDecodeBase64(raw);
    if (decoded.length > 0) { raw = decoded; }
    if (this.isJsonText(raw)) {
      try {
        return JSON.parse(raw) as Object;
      } catch (e) {
        return parseHtml(raw);
      }
    }
    return parseHtml(raw);
  }

  /** 按 bookList 规则选出条目（DOM 返回节点数组；JSON 返回对象数组） */
  private selectItems(root: RuleRoot, listRuleRaw: string): RuleRoot[] {
    if (listRuleRaw === undefined || listRuleRaw.length === 0) { return []; }
    // 列表规则可能有多候选（`a||b`）与 @css:/@json: 前缀：逐个试，取第一个非空
    const alternatives: string[] = listRuleRaw.split('||');
    for (const altRaw of alternatives) {
      let listRule: string = altRaw.trim();
      if (listRule.startsWith('@css:')) { listRule = listRule.substring(5).trim(); }
      else if (listRule.startsWith('@json:')) { listRule = listRule.substring(6).trim(); }
      if (listRule.length === 0) { continue; }
      const got = root instanceof DomNode
        ? this.selectNodes(root as DomNode, listRule) as RuleRoot[]
        : this.jsonSelect(root as Object, listRule);
      if (got.length > 0) { return got; }
    }
    return [];
  }

  /**
   * 列表类规则选节点：按 `@` 分步，支持 class./id./tag. 简写与 !n 跳过 / .n 取下标。
   * 与 applyCssRule 的区别：这里返回节点数组（列表规则要的是"一行一个条目"），
   * 而 applyCssRule 最终把结果拼成字符串。
   */
  selectNodes(root: DomNode, rule: string): DomNode[] {
    const ATTR_STEPS = ['text', 'textNodes', 'html', 'href', 'src', 'content', 'title', 'alt', 'value', 'data-original', 'data-src'];
    const steps = rule.split('@');
    let current: DomNode[] = [root];
    for (let s = 0; s < steps.length; s++) {
      const step = steps[s].trim();
      if (step.length === 0) { continue; }
      if (s === steps.length - 1 && ATTR_STEPS.indexOf(step) >= 0) { break; }
      let css = step;
      if (css.startsWith('class.')) { css = '.' + css.substring(6); }
      else if (css.startsWith('id.')) { css = '#' + css.substring(3); }
      else if (css.startsWith('tag.')) { css = css.substring(4); }
      const next: DomNode[] = [];
      const skipMatch = css.match(/^(.+?)!(\d+)$/);
      const idxMatch = css.match(/^(.+?)\.(\d+)$/);
      if (skipMatch !== null) {
        const skipN = parseInt(skipMatch[2], 10);
        for (const n of current) { next.push(...queryAll(n, skipMatch[1]).slice(skipN)); }
      } else if (idxMatch !== null) {
        const ix = parseInt(idxMatch[2], 10);
        for (const n of current) {
          const els = queryAll(n, idxMatch[1]);
          if (ix < els.length) { next.push(els[ix]); }
        }
      } else {
        for (const n of current) { next.push(...queryAll(n, css)); }
      }
      if (next.length === 0 && current.length > 0) {
        // 与 bridge 一致：某一步选择器不合法/选不到（如 Legado 的 `!0:1:2` 多下标语法）时，
        // 保留上一步的节点继续走，而不是整体归零。
        break;
      }
      current = next;
    }
    return current;
  }

  /** JSON 版 list 选择：返回匹配到的一批对象（数组元素或单对象） */
  jsonSelect(obj: Object, path: string): Object[] {
    const p = path.trim();
    const deep = p.indexOf('$..') === 0;
    const rest = deep ? p.substring(3) : p.replace(/^\$\.?/, '');
    const tokens: string[] = [];
    let buf = '';
    for (let i = 0; i < rest.length; i++) {
      const ch = rest.charAt(i);
      if (ch === '.') { if (buf.length > 0) { tokens.push(buf); buf = ''; } continue; }
      if (ch === '[') {
        if (buf.length > 0) { tokens.push(buf); buf = ''; }
        const close = rest.indexOf(']', i);
        if (close < 0) { buf += ch; continue; }
        tokens.push(rest.substring(i, close + 1));
        i = close;
        continue;
      }
      buf += ch;
    }
    if (buf.length > 0) { tokens.push(buf); }

    const walk = (node: Object, idx: number): Object[] => {
      if (node === null || node === undefined) { return []; }
      if (idx >= tokens.length) { return [node]; }
      const t = tokens[idx];
      if (t === '[*]') {
        const arr = Array.isArray(node) ? node as Object[] : [];
        let acc: Object[] = [];
        for (const v of arr) { acc = acc.concat(walk(v, idx + 1)); }
        return acc;
      }
      const m = t.match(/^\[(\d+)\]$/);
      if (m !== null) {
        const arr = Array.isArray(node) ? node as Object[] : [];
        const ix = parseInt(m[1], 10);
        return ix < arr.length ? walk(arr[ix], idx + 1) : [];
      }
      const rec = node as Record<string, Object>;
      return walk(rec[t], idx + 1);
    };
    if (deep) {
      // 递归下降：$..list[*] —— 在整棵 JSON 里搜索任意层级的同名键，再按剩余 token 继续
      const key: string = tokens.length > 0 ? tokens[0] : '';
      const found: Object[] = [];
      const scan = (node: Object): void => {
        if (node === null || node === undefined) { return; }
        if (Array.isArray(node)) {
          for (const v of node as Object[]) { scan(v); }
          return;
        }
        const rec = node as Record<string, Object>;
        for (const k of Object.keys(rec)) {
          const v = rec[k];
          if (k === key) {
            // 命中后把剩余 token 走完
            let acc: Object[] = walk(v, 1);
            for (const r of acc) {
              if (Array.isArray(r)) { for (const x of r as Object[]) { found.push(x); } } else { found.push(r); }
            }
          }
          scan(v);
        }
      };
      scan(obj);
      return found;
    }
    // 命中的若是数组，展开成一批条目（bookList/chapterList 的常见形态）
    const res = walk(obj, 0);
    let out: Object[] = [];
    for (const r of res) {
      if (Array.isArray(r)) { out = out.concat(r as Object[]); } else { out.push(r); }
    }
    return out;
  }


  /** 字段兜底：规则取不到时用 <a> 文本/href/title 或 JSON 常见键（P3，2026-11-08） */
  private fallbackField(item: RuleRoot, wantHref: boolean): string {
    if (item instanceof DomNode) {
      const dom = item as DomNode;
      const anchors = queryAll(dom, 'a');
      if (anchors.length > 0) {
        if (wantHref) { const h = anchors[0].attr('href'); return h === null ? '' : h; }
        const tx = textContent(anchors[0]).trim();
        if (tx.length > 0) { return tx; }
      }
      if (!wantHref) {
        const t = dom.attr('title');
        if (t !== null && t.trim().length > 0) { return t.trim(); }
      }
      return '';
    }
    const obj = item as Record<string, Object>;
    const keys: string[] = wantHref
      ? ['bookUrl', 'url', 'link', 'href', 'bookurl', 'novelUrl']
      : ['name', 'bookName', 'title', 'bookname', 'articlename', 'novelName'];
    for (const k of keys) {
      const v = obj[k];
      if (v !== null && v !== undefined && String(v).trim().length > 0) { return String(v); }
    }
    return '';
  }


  /** 扫描源里的字面量 java.ajax(...) 并预取（最多 2 个，失败忽略） */
  private async prefetchAjax(sourceCode: string): Promise<void> {
    clearAjaxCache();
    const urls: string[] = extractAjaxUrls(sourceCode, 2);
    for (const u of urls) {
      try {
        const body = await this.fetchFn(u, 'GET', '', '{}');
        if (body.length > 0) { primeAjaxCache(u, body); }
      } catch (e) { /* 缓存缺失时求值器回落空串 */ }
    }
  }

  async search(sourceCode: string, keyword: string, page: number = 1): Promise<BookItem[]> {
    const src = this.parseSource(sourceCode);
    const searchUrl = src.searchUrl === undefined ? '' : src.searchUrl;
    if (searchUrl.length === 0) { return []; }
    // P5：求值前预取 `java.ajax('字面量URL')` 的响应（求值器只读缓存，不发网络）
    await this.prefetchAjax(sourceCode);
    const parsed = parseSearchUrl(searchUrl, keyword, page, src.bookSourceUrl === undefined ? '' : src.bookSourceUrl);
    const method = parsed.options['method'] === 'POST' ? 'POST' : 'GET';
    const body = parsed.options['body'] === undefined ? '' : parsed.options['body'];
    const raw = await this.fetchFn(parsed.url, method, body, this.headersOf(src));
    if (raw.length === 0) { return []; }
    const root = this.parseRoot(raw);
    const rs = src.ruleSearch;
    if (rs === undefined) { return []; }
    const items = this.selectItems(root, rs.bookList === undefined ? '' : rs.bookList);
    const base = src.bookSourceUrl === undefined ? '' : src.bookSourceUrl;
    const books: BookItem[] = [];
    for (const item of items) {
      let name = applyRule(item, rs.name === undefined ? '' : rs.name);
      // {{$.field}}：JSON 源常见写法（bookUrl="/api-info-{{$.tid}}-{{$.siteid}}"）
      let href = applyItemTemplate(applyRule(item, rs.bookUrl === undefined ? '' : rs.bookUrl), item as Object);
      // 兜底：规则空时从 <a>/title/JSON 常见键取（避免整条被丢弃）
      if (name.trim().length === 0) { name = this.fallbackField(item, false); }
      if (href.trim().length === 0) { href = this.fallbackField(item, true); }
      if (name.length === 0 || href.length === 0) { continue; }
      books.push({
        name: name,
        author: applyRule(item, rs.author === undefined ? '' : rs.author),
        bookUrl: fullUrl(base, href),
        coverUrl: fullUrl(base, applyItemTemplate(applyRule(item, rs.coverUrl === undefined ? '' : rs.coverUrl), item as Object)),
        intro: applyRule(item, rs.intro === undefined ? '' : rs.intro),
        lastChapter: applyRule(item, rs.lastChapter === undefined ? '' : rs.lastChapter),
        kind: applyRule(item, rs.kind === undefined ? '' : rs.kind),
      });
    }
    return books;
  }

  async bookInfo(sourceCode: string, bookUrl: string): Promise<BookInfo> {
    const src = this.parseSource(sourceCode);
    const raw = await this.fetchFn(bookUrl, 'GET', '', this.headersOf(src));
    const root = raw.length === 0 ? parseHtml('') : this.parseRoot(raw);
    const rb = src.ruleBookInfo;
    const base = src.bookSourceUrl === undefined ? '' : src.bookSourceUrl;
    const pick = (rule: string | undefined): string => applyRule(root, rule === undefined ? '' : rule);
    const tocRaw = rb === undefined ? '' : pick(rb.tocUrl);
    return {
      name: rb === undefined ? '' : pick(rb.name),
      author: rb === undefined ? '' : pick(rb.author),
      bookUrl: bookUrl,
      coverUrl: rb === undefined ? '' : fullUrl(base, pick(rb.coverUrl)),
      intro: rb === undefined ? '' : pick(rb.intro),
      lastChapter: rb === undefined ? '' : pick(rb.lastChapter),
      kind: rb === undefined ? '' : pick(rb.kind),
      tocUrl: tocRaw.length > 0 ? fullUrl(base, tocRaw) : bookUrl,
    };
  }

  async chapterList(sourceCode: string, tocUrl: string): Promise<ChapterItem[]> {
    const src = this.parseSource(sourceCode);
    const rt = src.ruleToc;
    if (rt === undefined) { return []; }
    const base = src.bookSourceUrl === undefined ? '' : src.bookSourceUrl;
    const chapters: ChapterItem[] = [];
    const seen: Record<string, boolean> = {}; // 去重表（用普通对象而非 Set：项目 slop 扫描禁止 Set 去重）
    let cur = tocUrl;
    let pages = 0;
    while (cur.length > 0 && pages < MAX_TOC_PAGES) {
      pages++;
      const raw = await this.fetchFn(cur, 'GET', '', this.headersOf(src));
      if (raw.length === 0) { break; }
      const root = this.parseRoot(raw);
      const items = this.selectItems(root, rt.chapterList === undefined ? '' : rt.chapterList);
      for (const item of items) {
        const name = applyRule(item, rt.chapterName === undefined ? '' : rt.chapterName);
        const href = applyRule(item, rt.chapterUrl === undefined ? '' : rt.chapterUrl);
        if (name.length === 0 || href.length === 0) { continue; }
        const url = fullUrl(base, href);
        if (seen[url]) { continue; }
        seen[url] = true;
        chapters.push({ name: name, url: url });
        // 2026-11-19：真机日志证明 29237 章的目录会把主线程堵 3.1s（[freeze] loop block 3125ms）。
        // 每 400 条让出一次事件循环，把一次长任务切成可响应的片段。
        if (chapters.length % 400 === 0) {
          await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 0); });
        }
      }
      let next = '';
      if (rt.nextTocUrl !== undefined && rt.nextTocUrl.length > 0) {
        const n = applyRule(root, rt.nextTocUrl);
        if (n.length > 0) { next = fullUrl(cur, n); }
      }
      if (next.length === 0 || next === cur) { break; }
      cur = next;
    }
    return chapters;
  }

  async chapterContent(sourceCode: string, chapterUrl: string): Promise<string> {
    const src = this.parseSource(sourceCode);
    const rc = contentRuleOf(src);
    const rule = rc.content === undefined ? '' : rc.content;
    // A 类：规则体字面量就是 baseUrl → 正文是链接本身（不发请求）
    if (detectLiteralLinkRule(rule)) { return chapterUrl; }
    const headers = this.headersOf(src);
    const parts: string[] = [];
    let cur = chapterUrl;
    let pages = 0;
    while (cur.length > 0 && pages < MAX_CONTENT_PAGES) {
      pages++;
      const raw = await this.fetchFn(cur, 'GET', '', headers);
      if (raw.length === 0) { break; }
      const root = this.parseRoot(raw);
      let page = applyRule(root, rule);
      if (rc.replaceRegex !== undefined && rc.replaceRegex.length > 0) {
        try { page = page.replace(new RegExp(rc.replaceRegex, 'g'), ''); } catch (e) { /* 坏正则忽略 */ }
      }
      if (page.trim().length === 0) {
        // 规则取空 → 抢救：常见正文容器 / 页面里的链接线索
        page = await this.rescueContent(root, cur, headers);
      }
      if (page.trim().length > 0) { parts.push(page); }
      let next = '';
      if (rc.nextContentUrl !== undefined && rc.nextContentUrl.length > 0) {
        const n = applyRule(root, rc.nextContentUrl);
        if (n.length > 0) { next = fullUrl(cur, n); }
      }
      if (next.length === 0 || next === cur) { break; }
      cur = next;
    }
    return parts.join('\n');
  }

  /** 正文抢救：只在规则取空时用。先找常见容器，再找页面里的链接线索（都不读源脚本） */
  private async rescueContent(root: RuleRoot, chapUrl: string, headers: string): Promise<string> {
    if (root instanceof DomNode) {
      const doc = root as DomNode;
      for (const sel of FALLBACK_CONTAINERS) {
        const nodes = queryAll(doc, sel);
        if (nodes.length === 0) { continue; }
        const html = innerHtml(nodes[0]);
        if (textContent(nodes[0]).trim().length >= 20) { return html; }
      }
      // 链接线索：隐藏域 value / iframe src
      const cands: string[] = [];
      for (const el of queryAll(doc, 'input')) {
        const v = el.attr('value');
        if (v.indexOf('http') === 0 || (v.startsWith('/') && v.length > 1)) { cands.push(v); }
      }
      for (const el of queryAll(doc, 'iframe')) {
        const s = el.attr('src');
        if (s.length > 0) { cands.push(s); }
      }
      for (let i = 0; i < cands.length && i < MAX_SNIFF_FETCH; i++) {
        const url = fullUrl(chapUrl, cands[i]);
        const fetched = await this.fetchFn(url, 'GET', '', headers);
        if (fetched.length === 0) { continue; }
        if (this.isJsonText(fetched)) {
          try {
            const obj = JSON.parse(fetched) as Object;
            const best = pickLongestText(obj, 0);
            if (best.trim().length > 0) { return best; }
          } catch (e) { /* 非 JSON，忽略 */ }
        }
        if (fetched.trim().length > 0) { return fetched; }
      }
      return '';
    }
    // JSON 页面：挑最长字符串
    const best = pickLongestText(root as Object, 0);
    return best.trim().length > 0 ? best : '';
  }
}
