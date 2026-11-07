import { evalJs, JsCtx } from './JsExprFlow';
/**
 * RuleEngineCore.ets — 书源规则引擎的 ArkTS 实现（L4：去掉 ArkWeb 依赖）
 *
 * 为什么要有这套：按架构铁律「不执行源脚本」，我们的引擎实际只做四件事——
 *   HTML 解析 + CSS 选择器 + 正则链 + JSONPath/模板。
 *   用 Chromium 干这四件事，白白常驻一个 render 进程（实测口径 48~56MB + arkweb 13MB）。
 *
 * 本文件是纯函数集合（无 HTTP、无 UI、无单例），可被 tests/node 用 TypeScript 转译后直接跑，
 * 便于与 bridge.html 的旧引擎做「逐字节 parity 对比」。
 *
 * 语义与 bridge.html 保持一致的地方（不要"顺手改进"，否则 golden 回归会炸）：
 *   - `a.b@c` 用 `@` 切步骤；最后一步若是 text/textNodes/html/href/src/content/title/alt/value/
 *     data-original/data-src 则当属性提取
 *   - 步骤支持 `xxx!n`（跳过前 n 个）与 `xxx.n`（取第 n 个）
 *   - `class.xxx` / `id.xxx` / `tag.xxx` 简写
 *   - 无属性提取时返回选中节点的 textContent，用 \n 连接
 *   - `##regex##replacement` 正则链、`||` / `&&`、`@put:` / `@get:`、`{{模板}}`
 *   - JSONPath：`$.a.b`、`$..a`、`a[n]`、`a[*]`，多值 `\n` 连接、对象转 JSON 串
 */

/** HTML 解析出的节点；tag='#text' 表示文本节点 */
export class DomNode {
  tag: string = '';
  attrs: Map<string, string> = new Map<string, string>();
  children: DomNode[] = [];
  text: string = '';
  parent: DomNode | null = null;

  constructor(tag: string) {
    this.tag = tag;
  }

  attr(name: string): string {
    const v = this.attrs.get(name.toLowerCase());
    return v === undefined ? '' : v;
  }

  get classList(): string[] {
    const c = this.attr('class');
    if (!c) { return []; }
    return c.split(/\s+/).filter((s: string) => s.length > 0);
  }
}

const VOID_TAGS: string[] = ['br', 'hr', 'img', 'input', 'meta', 'link', 'area', 'base', 'col',
  'embed', 'param', 'source', 'track', 'wbr'];
const RAW_TEXT_TAGS: string[] = ['script', 'style', 'textarea', 'title'];

/** 最小实体解码（够用即可，避免引入额外依赖） */
function decodeEntities(s: string): string {
  if (s.indexOf('&') < 0) { return s; }
  return s
    .replace(/&nbsp;/g, ' ')
    .replace(/&ensp;/g, ' ')
    .replace(/&emsp;/g, ' ')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&#x([0-9a-fA-F]+);/g, (_m: string, h: string) => String.fromCharCode(parseInt(h, 16)))
    .replace(/&#(\d+);/g, (_m: string, d: string) => String.fromCharCode(parseInt(d, 10)))
    .replace(/&apos;/g, "'")
    .replace(/&amp;/g, '&');
}

/** 找标签结束位置：要考虑引号内的 `>` */
function findTagEnd(html: string, from: number): number {
  let i = from;
  let quote = '';
  while (i < html.length) {
    const ch = html.charAt(i);
    if (quote) {
      if (ch === quote) { quote = ''; }
    } else if (ch === '"' || ch === "'") {
      quote = ch;
    } else if (ch === '>') {
      return i;
    }
    i++;
  }
  return -1;
}


/** 隐式闭合表：开标签 T 出现时，若当前打开元素在其中则先弹出（与浏览器解析一致） */
const AUTO_CLOSE: Map<string, string[]> = new Map<string, string[]>([
  ['li', ['li']],
  ['p', ['p']],
  ['tr', ['tr', 'td', 'th']],
  ['td', ['td', 'th']],
  ['th', ['td', 'th']],
  ['option', ['option']],
  ['dt', ['dt', 'dd']],
  ['dd', ['dt', 'dd']],
  ['thead', ['tbody', 'tfoot', 'tr', 'td', 'th']],
  ['tbody', ['tbody', 'tfoot', 'tr', 'td', 'th']],
  ['tfoot', ['tbody', 'tr', 'td', 'th']],
  ['div', ['p']],
  ['section', ['p']],
  ['article', ['p']],
  ['ul', ['p']],
  ['ol', ['p']],
  ['table', ['p']],
  ['h1', ['p']], ['h2', ['p']], ['h3', ['p']], ['h4', ['p']], ['h5', ['p']], ['h6', ['p']],
]);

/** 解析标签属性串 */
function parseAttrs(node: DomNode, raw: string): void {
  let i = 0;
  const n = raw.length;
  while (i < n) {
    while (i < n && /\s/.test(raw.charAt(i))) { i++; }
    if (i >= n) { return; }
    let name = '';
    while (i < n) {
      const ch = raw.charAt(i);
      if (ch === '=' || ch === '/' || /\s/.test(ch)) { break; }
      name += ch;
      i++;
    }
    if (name.length === 0) { i++; continue; }
    while (i < n && /\s/.test(raw.charAt(i))) { i++; }
    let value = '';
    if (raw.charAt(i) === '=') {
      i++;
      while (i < n && /\s/.test(raw.charAt(i))) { i++; }
      const q = raw.charAt(i);
      if (q === '"' || q === "'") {
        i++;
        while (i < n && raw.charAt(i) !== q) { value += raw.charAt(i); i++; }
        i++;
      } else {
        while (i < n && !/\s/.test(raw.charAt(i)) && raw.charAt(i) !== '/') { value += raw.charAt(i); i++; }
      }
    }
    node.attrs.set(name.toLowerCase(), decodeEntities(value));
  }
}

/**
 * 宽容的 HTML 解析：不要求闭合、不要求良构（书源站点的 HTML 大多不规范）。
 * 返回文档根节点（tag='#document'）。
 */
export function parseHtml(html: string): DomNode {
  const doc = new DomNode('#document');
  let cur: DomNode = doc;
  let i = 0;
  const n = html.length;
  let textBuf = '';

  const flushText = (): void => {
    if (textBuf.length === 0) { return; }
    const t = new DomNode('#text');
    t.text = decodeEntities(textBuf);
    t.parent = cur;
    cur.children.push(t);
    textBuf = '';
  };

  while (i < n) {
    const ch = html.charAt(i);
    if (ch !== '<') { textBuf += ch; i++; continue; }

    // 注释 / doctype / CDATA 等：整段跳过
    if (html.startsWith('<!--', i)) {
      const end = html.indexOf('-->', i + 4);
      i = end < 0 ? n : end + 3;
      continue;
    }
    if (html.startsWith('<!', i) || html.startsWith('<?', i)) {
      const end = findTagEnd(html, i);
      i = end < 0 ? n : end + 1;
      continue;
    }
    // 结束标签
    if (html.charAt(i + 1) === '/') {
      const end = findTagEnd(html, i);
      if (end < 0) { textBuf += html.substring(i); break; }
      const name = html.substring(i + 2, end).trim().toLowerCase();
      flushText();
      // 向上找同名节点；找不到就当它是孤立的闭合标签，忽略
      let p: DomNode | null = cur;
      while (p !== null && p !== doc) {
        if (p.tag === name) { cur = p.parent === null ? doc : p.parent; break; }
        p = p.parent;
      }
      i = end + 1;
      continue;
    }
    // 开始标签
    const end = findTagEnd(html, i);
    if (end < 0) { textBuf += html.substring(i); break; }
    let inner = html.substring(i + 1, end);
    const selfClose = inner.endsWith('/');
    if (selfClose) { inner = inner.substring(0, inner.length - 1); }
    const sp = inner.search(/\s/);
    const tagName = (sp < 0 ? inner : inner.substring(0, sp)).toLowerCase();
    const attrStr = sp < 0 ? '' : inner.substring(sp + 1);

    flushText();
    // 隐式闭合：<li> 开新项要先关掉上一个 <li>（浏览器行为），否则会解析成嵌套，选择器与文本顺序全变
    const closers = AUTO_CLOSE.get(tagName);
    if (closers !== undefined) {
      while (cur !== doc && closers.indexOf(cur.tag) >= 0) {
        cur = cur.parent === null ? doc : cur.parent;
      }
    }
    const node = new DomNode(tagName);
    parseAttrs(node, attrStr);
    node.parent = cur;
    cur.children.push(node);
    i = end + 1;

    if (RAW_TEXT_TAGS.indexOf(tagName) >= 0) {
      // script/style/textarea/title：内容原样吃到对应闭合标签
      const close = html.toLowerCase().indexOf('</' + tagName, i);
      if (close < 0) { node.text = html.substring(i); i = n; }
      else {
        node.text = html.substring(i, close);
        const gt = html.indexOf('>', close);
        i = gt < 0 ? n : gt + 1;
      }
      continue;
    }
    if (selfClose || VOID_TAGS.indexOf(tagName) >= 0) { continue; }
    cur = node;
  }
  flushText();
  return doc;
}

/** 取节点的文本（含后代），与 DOM textContent 一致 */
export function textContent(node: DomNode): string {
  if (node.tag === '#text') { return node.text; }
  if (RAW_TEXT_TAGS.indexOf(node.tag) >= 0) { return node.text; }
  let out = '';
  for (const c of node.children) { out += textContent(c); }
  return out;
}

/** 全部后代文本节点（非空、trim 后），用 \n 连接 —— 对应旧引擎的 @textNodes */
export function textNodes(node: DomNode): string {
  const out: string[] = [];
  const walk = (n: DomNode): void => {
    if (n.tag === '#text' || RAW_TEXT_TAGS.indexOf(n.tag) >= 0) {
      const t = n.text.trim();
      if (t.length > 0) { out.push(t); }
      return;
    }
    for (const c of n.children) { walk(c); }
  };
  walk(node);
  return out.join('\n');
}

function escapeAttr(v: string): string {
  return v.replace(/&/g, '&amp;').replace(/"/g, '&quot;');
}

/** 序列化 innerHTML（@html 用；属性顺序按解析顺序，够清洗用） */
export function innerHtml(node: DomNode): string {
  let out = '';
  for (const c of node.children) {
    if (c.tag === '#text') { out += c.text; continue; }
    out += '<' + c.tag;
    c.attrs.forEach((v: string, k: string) => { out += ' ' + k + '="' + escapeAttr(v) + '"'; });
    out += '>';
    if (VOID_TAGS.indexOf(c.tag) < 0) { out += innerHtml(c) + '</' + c.tag + '>'; }
  }
  return out;
}

// ---------------------------------------------------------------------------
// CSS 选择器：支持 tag / .class / #id / [attr] / [attr=v] / [attr~=v] /
// [attr^=v] / [attr$=v] / [attr*=v]，组合符为后代（空格）与子代（>），逗号并列
// ---------------------------------------------------------------------------

class Compound {
  tag: string = '';
  id: string = '';
  classes: string[] = [];
  attrs: string[][] = []; // [op, name, value]
  pseudos: string[] = []; // :nth-of-type(...) / :not(...) / :contains(...)
}

const SUPPORTED_PSEUDOS: string[] = ['nth-of-type', 'nth-child', 'not', 'contains', 'first-child', 'last-child', 'first-of-type', 'last-of-type', 'has'];

function isSupportedSelector(sel: string): boolean {
  // 选择器不能以 '-' / 数字开头（旧引擎 querySelectorAll 会抛错 → 0 个匹配）
  if (/^[\s>]*-/.test(sel)) { return false; }
  // 伪类只放行白名单；XPath(//)、兄弟(~ +)、范围([0:2])、路径(/) 一律视为不支持
  const pseudoRe = /:([a-zA-Z-]+)/g;
  let pm = pseudoRe.exec(sel);
  while (pm !== null) {
    if (SUPPORTED_PSEUDOS.indexOf(pm[1].toLowerCase()) < 0) { return false; }
    pm = pseudoRe.exec(sel);
  }
  let parenDepth = 0;
  for (let i = 0; i < sel.length; i++) {
    const ch = sel.charAt(i);
    if (ch === '(') { parenDepth++; }
    if (ch === ')') { parenDepth = Math.max(0, parenDepth - 1); }
    // 括号内（伪类参数，如 nth-of-type(n+2)）允许 + 等符号；括号外一律视为不支持
    if (parenDepth === 0 && (ch === '~' || ch === '+' || ch === '/' || ch === '|')) { return false; }
    if (ch === '[') {
      const close = sel.indexOf(']', i);
      if (close < 0) { return false; }
      const body = sel.substring(i + 1, close);
      if (!/^\s*[\w-]+\s*([~^$*]?=\s*("[^"]*"|'[^']*'|[\w-]+)\s*)?$/.test(body)) { return false; }
      i = close;
    }
    if (parenDepth === 0 && !/[\w\-#.\[\]="'~^$*\s>:+()]/.test(ch)) { return false; }
  }
  return true;
}

function parseCompound(part: string): Compound {
  const c = new Compound();
  let i = 0;
  const n = part.length;
  while (i < n) {
    const ch = part.charAt(i);
    if (ch === '.') {
      i++;
      let v = '';
      while (i < n && /[\w-]/.test(part.charAt(i))) { v += part.charAt(i); i++; }
      if (v.length > 0) { c.classes.push(v); }
      continue;
    }
    if (ch === '#') {
      i++;
      let v = '';
      while (i < n && /[\w-]/.test(part.charAt(i))) { v += part.charAt(i); i++; }
      c.id = v;
      continue;
    }
    if (ch === ':') {
      i++;
      let name = '';
      while (i < n && /[\w-]/.test(part.charAt(i))) { name += part.charAt(i); i++; }
      let arg = '';
      if (part.charAt(i) === '(') {
        let depth = 1; i++;
        while (i < n && depth > 0) {
          const c2 = part.charAt(i);
          if (c2 === '(') { depth++; }
          if (c2 === ')') { depth--; if (depth === 0) { i++; break; } }
          arg += c2; i++;
        }
      }
      c.pseudos.push(name.toLowerCase() + '(' + arg + ')');
      continue;
    }
    if (ch === '[') {
      const close = part.indexOf(']', i);
      const body = close < 0 ? part.substring(i + 1) : part.substring(i + 1, close);
      i = close < 0 ? n : close + 1;
      const m = body.match(/^\s*([\w-]+)\s*(?:([~^$*]?=)\s*["']?(.*?)["']?\s*)?$/);
      if (m !== null) {
        const op = m[2] === undefined ? '' : m[2];
        const val = m[3] === undefined ? '' : m[3];
        c.attrs.push([op, m[1].toLowerCase(), val]);
      }
      continue;
    }
    if (/[\w*]/.test(ch)) {
      let v = '';
      while (i < n && /[\w*-]/.test(part.charAt(i))) { v += part.charAt(i); i++; }
      c.tag = v.toLowerCase();
      continue;
    }
    i++; // 不认识的字符跳过
  }
  return c;
}

/** 同标签兄弟中的序号（1 基） */
function typeIndex(node: DomNode): number {
  const p = node.parent;
  if (p === null) { return 1; }
  let idx = 0;
  for (const sib of p.children) {
    if (sib.tag === node.tag) { idx++; if (sib === node) { return idx; } }
  }
  return idx;
}


/** an+b 形式匹配（n / 2n / 2n+1 / odd / even / 纯数字） */
function matchAnPlusB(idx: number, arg: string): boolean {
  const a0 = arg.replace(/\s+/g, '').toLowerCase();
  if (a0 === 'odd') { return idx % 2 === 1; }
  if (a0 === 'even') { return idx % 2 === 0; }
  if (/^\d+$/.test(a0)) { return idx === parseInt(a0, 10); }
  const m = a0.match(/^(-?\d*)n([+-]\d+)?$/);
  if (m === null) { return false; }
  const a = m[1] === '' || m[1] === '+' ? 1 : (m[1] === '-' ? -1 : parseInt(m[1], 10));
  const b = m[2] === undefined ? 0 : parseInt(m[2], 10);
  if (a === 0) { return idx === b; }
  return idx >= b && (idx - b) % a === 0;
}

function matchPseudo(node: DomNode, pseudo: string): boolean {
  const open = pseudo.indexOf('(');
  const name = open < 0 ? pseudo : pseudo.substring(0, open);
  const arg = open < 0 ? '' : pseudo.substring(open + 1, pseudo.length - 1).trim();
  if (name === 'nth-of-type') {
    return matchAnPlusB(typeIndex(node), arg);
  }
  if (name === 'not') {
    const inner = parseCompound(arg);
    return !matchCompound(node, inner);
  }
  if (name === 'has') {
    // :has(x)：后代里存在匹配 x 的元素
    return queryAll(node, arg).length > 0;
  }
  if (name === 'contains') {
    return textContent(node).indexOf(arg) >= 0;
  }
  if (name === 'first-child' || name === 'last-child') {
    const p = node.parent;
    if (p === null || p.children.length === 0) { return false; }
    return name === 'first-child' ? p.children[0] === node : p.children[p.children.length - 1] === node;
  }
  if (name === 'first-of-type' || name === 'last-of-type') {
    const p = node.parent;
    if (p === null) { return false; }
    const same = p.children.filter((c: DomNode): boolean => c.tag === node.tag);
    if (same.length === 0) { return false; }
    return name === 'first-of-type' ? same[0] === node : same[same.length - 1] === node;
  }
  if (name === 'nth-child') {
    // 2026-11-08：Legado 3.x 源大量使用 :nth-child(n)，旧实现直接判 0 命中 → 整条规则失败
    const p = node.parent;
    if (p === null) { return false; }
    const idx = p.children.indexOf(node) + 1; // 1 基
    return matchAnPlusB(idx, arg);
  }
  return false; // 未支持的伪类：与 querySelectorAll 抛错同效（匹配 0 个）
}

function isEmptyCompound(c: Compound): boolean {
  return c.tag.length === 0 && c.id.length === 0 && c.classes.length === 0
    && c.attrs.length === 0 && c.pseudos.length === 0;
}

function matchCompound(node: DomNode, c: Compound): boolean {
  if (node.tag === '#text' || node.tag === '#document') { return false; }
  if (isEmptyCompound(c)) { return false; } // 无效选择器：与旧引擎一致，匹配 0 个
  if (c.tag.length > 0 && c.tag !== '*' && node.tag !== c.tag) { return false; }
  if (c.id.length > 0 && node.attr('id') !== c.id) { return false; }
  for (const cls of c.classes) {
    if (node.classList.indexOf(cls) < 0) { return false; }
  }
  for (const ps of c.pseudos) {
    if (!matchPseudo(node, ps)) { return false; }
  }
  for (const a of c.attrs) {
    const op = a[0];
    const name = a[1];
    const want = a[2];
    if (!node.attrs.has(name)) { return false; }
    const have = node.attr(name);
    if (op === '') { continue; }
    if (op === '=') { if (have !== want) { return false; } }
    else if (op === '~=') { if (have.split(/\s+/).indexOf(want) < 0) { return false; } }
    else if (op === '^=') { if (have.indexOf(want) !== 0) { return false; } }
    else if (op === '$=') { if (want.length > have.length || have.lastIndexOf(want) !== have.length - want.length) { return false; } }
    else if (op === '*=') { if (have.indexOf(want) < 0) { return false; } }
  }
  return true;
}

/** 选择器 → 从右到左的 [compound, combinator] 序列 */
class SelStep {
  comb: string = ' ';
  c: Compound = new Compound();
}

function parseSelector(sel: string): SelStep[] {
  const steps: SelStep[] = [];
  let buf = '';
  let depth = 0;
  let pendingComb = ' ';
  const flush = (comb: string): void => {
    if (buf.trim().length === 0) { return; }
    const st = new SelStep();
    st.comb = steps.length === 0 ? ' ' : comb;
    st.c = parseCompound(buf.trim());
    steps.push(st);
    buf = '';
  };
  for (let i = 0; i < sel.length; i++) {
    const ch = sel.charAt(i);
    if (ch === '[') { depth++; }
    if (ch === ']') { depth--; }
    if (depth === 0 && (ch === '>' || /\s/.test(ch))) {
      flush(pendingComb);
      if (ch === '>') { pendingComb = '>'; }
      else if (pendingComb !== '>') { pendingComb = ' '; }
      continue;
    }
    buf += ch;
  }
  flush(pendingComb);
  return steps;
}

function matchesAt(node: DomNode, steps: SelStep[], idx: number): boolean {
  if (!matchCompound(node, steps[idx].c)) { return false; }
  if (idx === 0) { return true; }
  if (steps[idx].comb === '>') {
    const p = node.parent;
    return p !== null && p.tag !== '#document' && matchesAt(p, steps, idx - 1);
  }
  let p = node.parent;
  while (p !== null && p.tag !== '#document') {
    if (matchesAt(p, steps, idx - 1)) { return true; }
    p = p.parent;
  }
  return false;
}

/** 查询所有匹配节点（后代轴） */
export function queryAll(root: DomNode, selector: string): DomNode[] {
  const sel = selector.trim();
  if (sel.length === 0) { return []; }
  if (!isSupportedSelector(sel)) { return []; } // 无效选择器（XPath/伪类/范围）：旧引擎同样取不到
  // 逗号并列：一次遍历、任意一组命中即收 —— 与 querySelectorAll 一样保持文档顺序
  const chains: SelStep[][] = [];
  for (const one of sel.split(',')) {
    const chain = parseSelector(one.trim());
    if (chain.length > 0) { chains.push(chain); }
  }
  if (chains.length === 0) { return []; }
  const out: DomNode[] = [];
  const walk = (n: DomNode): void => {
    if (n !== root) {
      for (const chain of chains) {
        if (matchesAt(n, chain, chain.length - 1)) { out.push(n); break; }
      }
    }
    for (const c of n.children) { walk(c); }
  };
  walk(root);
  return out;
}

// ---------------------------------------------------------------------------
// 规则执行（与 bridge.html 同名同语义）
// ---------------------------------------------------------------------------

export type RuleRoot = DomNode | Object | string;

const ATTR_STEPS: string[] = ['href', 'src', 'content', 'title', 'alt', 'value', 'data-original', 'data-src'];

export function splitRegex(rule: string): string[] {
  const out: string[] = [rule];
  let idx = 0;
  while (out[idx].indexOf('##') >= 0) {
    const s = out[idx];
    const pos = s.indexOf('##');
    out[idx] = s.substring(0, pos);
    const rest = s.substring(pos + 2);
    const nextPos = rest.indexOf('##');
    if (nextPos >= 0) {
      out.push(rest.substring(0, nextPos));
      out.push(rest.substring(nextPos + 2));
    } else {
      out.push(rest);
      out.push('');
      break;
    }
    idx += 2;
  }
  return out;
}

function selectEls(root: DomNode, cssRaw: string): DomNode[] {
  let css = cssRaw;
  if (css.startsWith('class.')) { css = '.' + css.substring(6); }
  else if (css.startsWith('id.')) { css = '#' + css.substring(3); }
  else if (css.startsWith('tag.')) { css = css.substring(4); }
  return queryAll(root, css);
}

/** Legado 方言归一：class.a b → .a.b；tag.x → x；id.x → #x */
export function normalizeSelector(sel: string): string {
  let s = sel.trim();
  if (s.startsWith('class.')) {
    const rest = s.substring(6).trim();
    const parts = rest.split(/\s+/).filter((x: string) => x.length > 0);
    s = parts.map((x: string): string => '.' + x).join('');
  } else if (s.startsWith('id.')) {
    s = '#' + s.substring(3).trim();
  } else if (s.startsWith('tag.')) {
    s = s.substring(4).trim();
  }
  return s;
}

function applyCssRule(root: DomNode, rule: string): string {
  rule = normalizeSelector(rule);

  const steps = rule.split('@');
  let current: DomNode[] = [root];
  for (let s = 0; s < steps.length; s++) {
    let step = steps[s].trim();
    if (step.length === 0) { continue; }
    let attr = '';
    if (s === steps.length - 1) {
      if (step === 'text' || step === 'textNodes') { attr = step; step = ''; }
      else if (step === 'html') { attr = 'html'; step = ''; }
      else if (ATTR_STEPS.indexOf(step) >= 0) { attr = step; step = ''; }
    }
    if (step.length > 0) {
      const next: DomNode[] = [];
      const filterMatch = step.match(/^(.+?)\.(\d+)$/);
      const skipMatch = step.match(/^(.+?)!(\d+)$/);
      if (skipMatch !== null) {
        const css = skipMatch[1];
        const skipN = parseInt(skipMatch[2], 10);
        for (const n of current) { next.push(...selectEls(n, css).slice(skipN)); }
      } else if (filterMatch !== null) {
        const css = filterMatch[1];
        const idx = parseInt(filterMatch[2], 10);
        for (const n of current) {
          const els = selectEls(n, css);
          if (idx < els.length) { next.push(els[idx]); }
        }
      } else {
        for (const n of current) { next.push(...selectEls(n, step)); }
      }
      current = next;
    }
    if (attr.length > 0) {
      return current.map((el: DomNode) => {
        // DOM 语义：Document 自身没有 textContent/innerHTML（都返回空串），但 @textNodes 能走树
        if (el.tag === '#document' && attr !== 'textNodes') { return ''; }
        if (attr === 'text') { return textContent(el).trim(); }
        if (attr === 'textNodes') { return textNodes(el); }
        if (attr === 'html') { return innerHtml(el); }
        return el.attr(attr);
      }).join('\n');
    }
  }
  return current.map((el: DomNode) => el.tag === '#document' ? '' : textContent(el).trim()).join(String.fromCharCode(10));
}

/** 取文档 <title> 文本（模拟 DOM Document.title） */
export function docTitle(root: DomNode): string {
  const t = queryAll(root, 'title');
  return t.length > 0 ? textContent(t[0]) : '';
}

export function applyJsonPath(obj: Object, path: string): string {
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
  if (tokens.length === 0) { return JSON.stringify(obj); }

  const walk = (node: Object | null, idx: number): Object[] => {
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

  let found: Object[] = [];
  if (deep) {
    const key = tokens[0];
    const visit = (node: Object): void => {
      if (node === null || typeof node !== 'object') { return; }
      if (Array.isArray(node)) { for (const v of node as Object[]) { visit(v); } return; }
      const rec = node as Record<string, Object>;
      for (const k of Object.keys(rec)) {
        if (k === key) { found = found.concat(walk(rec[k], 1)); }
        visit(rec[k]);
      }
    };
    visit(obj);
  } else {
    found = walk(obj, 0);
  }
  const out: string[] = [];
  for (const v of found) {
    if (v === null || v === undefined) { continue; }
    out.push(typeof v === 'object' ? JSON.stringify(v) : String(v));
  }
  return out.join('\n');
}

function applyTemplate(root: RuleRoot, tpl: string): string {
  return tpl.replace(/\{\{(.+?)\}\}/g, (_m: string, expr: string) => applyRule(root, expr.trim()));
}

export function applyRule(root: RuleRoot, ruleRaw: string): string {
  const rule = ruleRaw === null || ruleRaw === undefined ? '' : ruleRaw;
  if (rule.length === 0) { return ''; }
  if (Array.isArray(root) && (root as Object[]).length === 0) { return ''; }

  if (rule.indexOf('||') >= 0) {
    for (const part of rule.split('||')) {
      const r = applyRule(root, part.trim());
      if (r !== null && String(r).trim().length > 0) { return r; }
    }
    return '';
  }
  if (rule.indexOf('&&') >= 0) {
    const parts = rule.split('&&').map((p: string) => applyRule(root, p.trim()));
    return parts.join('\n');
  }

  const segs = splitRegex(rule);
  let selector = segs[0];
  // Legado 3.x 显式选择器前缀：@css: / @json: / @XPath: —— 我们只支持 css 与 json，剥掉前缀即可
  if (/^@xpath:/i.test(selector)) {
    // 最小 XPath 子集：//tag[@attr='v'] / //tag[@class='a b'] / /html/body/div  → 近似 CSS
    let xp = selector.substring(7).trim();
    xp = xp.replace(/^\/html\/body/, '');
    xp = xp.replace(/\/\//g, ' ');
    xp = xp.replace(/\[@class=['"]([^'"]+)['"]\]/g, (_m: string, cls: string): string =>
      cls.trim().split(/\s+/).map((c: string): string => '.' + c).join(''));
    xp = xp.replace(/\[@([\w-]+)=['"]([^'"]+)['"]\]/g, '[$1="$2"]');
    xp = xp.replace(/\/+/g, ' ');
    selector = xp.trim();
  } else if (selector.startsWith('@css:')) { selector = selector.substring(5).trim(); }
  else if (selector.startsWith('@json:')) { selector = selector.substring(6).trim(); }
  let result = '';

  if (selector.indexOf('@css:') === 0) { selector = selector.substring(5).trim(); }
  if (/^@json:/i.test(selector)) {
    let jp = selector.substring(6).trim();
    if (jp.charAt(0) !== '$') { jp = '$.' + jp.replace(/^\./, ''); }
    selector = jp;
  }

  if (selector.startsWith('@js:')) {
    // 2026-11-08：改为"受限表达式求值"——只走 JsExprFlow 的白名单解释器（无 eval/网络/文件），
    // 仍坚持铁律 R1：不执行任意源脚本；解释器不支持的写法（函数定义/循环/JavaImporter 等）抛错后回落空串。
    const code = selector.substring(4);
    const resVal: string = (root as Object) instanceof DomNode ? textContent(root as DomNode) : '';
    const jsCtx: JsCtx = { result: resVal, baseUrl: '', key: '', page: 0,
      book: {}, source: {}, vars: new Map<string, string>() };
    try {
      return evalJs(code, jsCtx);
    } catch (e) {
      return ''; // 不支持的写法（函数定义/循环/eval 等）一律回落空串，等价旧行为
    }
  } else if (selector.startsWith('<js>')) {
    const end = selector.lastIndexOf('</js>');
    const code = end > 4 ? selector.substring(4, end) : selector.substring(4);
    const resVal2: string = (root as Object) instanceof DomNode ? textContent(root as DomNode) : '';
    const jsCtx2: JsCtx = { result: resVal2, baseUrl: '', key: '', page: 0,
      book: {}, source: {}, vars: new Map<string, string>() };
    try {
      return evalJs(code, jsCtx2);
    } catch (e2) {
      return '';
    }
  } else if (selector.startsWith('{{') && selector.endsWith('}}')) {
    result = applyTemplate(root, selector);
  } else if (selector.startsWith('$')) {
    // DOM 根上跑 JSONPath：旧引擎实际取的是 document 的属性，只有 title 有值，其余为空
    if (root instanceof DomNode) {
      const dom = root as DomNode;
      const m = selector.match(/^\$\.?(title)$/);
      result = m === null ? '' : docTitle(dom);
    } else {
      result = applyJsonPath(root as Object, selector);
    }
  } else if (typeof root === 'string') {
    result = root as string;
  } else if (root instanceof DomNode) {
    result = applyCssRule(root, selector);
  } else {
    // JSON 根：裸键 / 点路径（内置 data.datas.list、title）也当 JSONPath 处理（P1，2026-11-08）
    const jp = selector.charAt(0) === '$' ? selector : ('$.' + selector.replace(/^\./, ''));
    result = applyJsonPath(root as Object, jp);
  }

  for (let i = 1; i < segs.length; i += 2) {
    const pat = segs[i];
    const rep = i + 1 < segs.length ? segs[i + 1] : '';
    if (result.length > 0 && pat.length > 0) {
      try { result = result.replace(new RegExp(pat, 'g'), rep); } catch (e) { /* 与旧引擎一致：坏正则忽略 */ }
    }
  }
  return result;
}

/** 相对 URL 转绝对（与 bridge.html 同语义） */
export function fullUrl(base: string, relative: string): string {
  if (relative.length === 0) { return ''; }
  if (relative.startsWith('http')) { return relative; }
  // Legado 书源常用 `bookSourceUrl#分组标签` 这种写法（# 不是 URL fragment，是源的分组注释）。
  // 旧引擎走 new URL(base).origin，天然丢掉 path/query/fragment；这里先切掉 # 与 ? 再取 origin。
  let cleanBase = base;
  const hashIdx = cleanBase.indexOf('#');
  if (hashIdx >= 0) { cleanBase = cleanBase.substring(0, hashIdx); }
  const qIdx = cleanBase.indexOf('?');
  if (qIdx >= 0) { cleanBase = cleanBase.substring(0, qIdx); }
  const m = cleanBase.match(/^(https?:)\/\/([^\/]+)/);
  if (m === null) { return relative; }
  const origin = m[1] + '//' + m[2];
  if (relative.startsWith('//')) { return m[1] + relative; }
  if (relative.startsWith('/')) { return origin + relative; }
  return origin + '/' + relative;
}


/**
 * 解析 searchUrl 的请求选项（Legado 里这一段经常不是严格 JSON）：
 *   实测样例：`{"method":"POST","body":'keyword={{key}}&page={{page}}&size=10'}`
 *   ——body 用单引号包裹，JSON.parse 直接抛错，旧实现回退成 GET+空 body，请求必然拿不到结果。
 * 处理顺序：严格 JSON → 单引号/尾逗号归一后再试 → 正则兜底提取 method/body/charset。
 */
export function parseUrlOptions(text: string): Record<string, string> {
  const raw: string = text.trim();
  try {
    const o = JSON.parse(raw) as Record<string, string>;
    return o === null ? {} : o;
  } catch (e) {
    // 归一：单引号→双引号、去尾逗号
    let fixed: string = raw.replace(/'/g, '"').replace(/,\s*([}\]])/g, '$1');
    try {
      const o2 = JSON.parse(fixed) as Record<string, string>;
      return o2 === null ? {} : o2;
    } catch (e2) {
      // 正则兜底：只取我们真正要用的几个字段
      const out: Record<string, string> = {};
      const method = raw.match(/["']?method["']?\s*:\s*["']([A-Za-z]+)["']/);
      if (method) { out['method'] = method[1]; }
      const body = raw.match(/["']?body["']?\s*:\s*['"]([\s\S]*?)['"]\s*[,}]/);
      if (body) { out['body'] = body[1]; }
      const charset = raw.match(/["']?charset["']?\s*:\s*["']([\w-]+)["']/);
      if (charset) { out['charset'] = charset[1]; }
      return out;
    }
  }
}

/** 逐条 JSON 模板：{{$.field}} → 当前条目字段（Legado JSON 源的常见写法） */
export function applyItemTemplate(text: string, item: Object): string {
  if (!text || text.indexOf('{{$.') < 0) { return text; }
  const obj = item as Record<string, Object>;
  return text.replace(/\{\{\$\.([\w.]+)\}\}/g, (whole: string, path: string): string => {
    let cur: Object = obj;
    for (const seg of path.split('.')) {
      if (cur === null || cur === undefined) { return whole; }
      cur = (cur as Record<string, Object>)[seg];
    }
    return cur === null || cur === undefined ? whole : String(cur);
  });
}

export interface SearchUrlParts {
  url: string;
  options: Record<string, string>;
}

/** 模板变量上下文（声明式替换用，不做 JS 求值） */
export interface TemplateCtx {
  key: string;
  page: number;
  baseUrl: string;
}

/** 取 host（含端口） */
function hostOfUrl(u: string): string {
  const m = u.match(/^https?:\/\/([^\/]+)/i);
  return m ? m[1] : '';
}

/**
 * 声明式模板替换：{{key}} / {{page}} / {{baseUrl}} / {{host}} / 常见转义函数 / page±N。
 *
 * 为什么必须有（2026-11-08 实测）：用户 522 源合集里 29.9% 只用 {{}} 模板（不写 JS），
 * 但旧实现只认 `{{key}}` 与 `{{page}}` 两个字面量，`{{java.encodeURI(key)}}`、`{{page+1}}`、
 * `{{baseUrl}}` 全部原样留在 URL 里 → 请求必然拿不到结果，源被判"不可用"。
 * 这与"别的软件能搜出来"的差距高度相关（他们的 Legado 引擎求值这些模板）。
 *
 * 边界：只做声明式替换（字符串/整数运算/白名单转义函数），绝不 eval 任意 JS；
 * 未识别的表达式原样保留，避免静默变成错误 URL。
 */
export function applyUrlTemplate(input: string, ctx: TemplateCtx, encodeKey: boolean = true): string {
  if (!input || input.indexOf('{{') < 0) { return input; }
  const host = hostOfUrl(ctx.baseUrl);
  return input.replace(/\{\{([^{}]+)\}\}/g, (whole: string, exprRaw: string): string => {
    const expr: string = exprRaw.trim();
    if (expr === 'key') { return encodeKey ? encodeURIComponent(ctx.key) : ctx.key; }
    if (expr === 'page') { return String(ctx.page); }
    if (expr === 'baseUrl' || expr === 'baseURL') { return ctx.baseUrl; }
    if (expr === 'host') { return host; }
    if (expr === 'title' || expr === 'author' || expr === 'book.name' || expr === 'book.author') {
      return encodeURIComponent(ctx.key); // 搜索阶段只有关键词可用
    }
    // page 算术：page+1 / page-1 / page*2
    const arith = expr.match(/^page\s*([+\-*])\s*(\d+)$/);
    if (arith) {
      const n = parseInt(arith[2]);
      const v = arith[1] === '+' ? ctx.page + n : (arith[1] === '-' ? ctx.page - n : ctx.page * n);
      return String(v);
    }
    // 白名单转义函数（Legado 最常见写法）
    const fn = expr.match(/^java\.(encodeURI|encodeURIComponent|base64Encode|base64Decode)\s*\(\s*(key|page|baseUrl)\s*\)$/);
    if (fn) {
      const arg: string = fn[2] === 'key' ? ctx.key : (fn[2] === 'page' ? String(ctx.page) : ctx.baseUrl);
      if (fn[1] === 'encodeURI') { return encodeURI(arg); }
      if (fn[1] === 'encodeURIComponent') { return encodeURIComponent(arg); }
      // base64：ArkTS 无同步内置，保留原样（宁可失败也不猜）
      return whole;
    }
    return whole; // 未识别：原样保留
  });
}

/** 解析 searchUrl："url,{json}" 或纯 url；按 TemplateCtx 做声明式替换 */
export function parseSearchUrl(searchUrl: string, key: string, page: number, baseUrl: string): SearchUrlParts {
  let url = searchUrl;
  let options: Record<string, string> = {};
  const commaIdx = searchUrl.indexOf(',{');
  if (commaIdx >= 0) {
    url = searchUrl.substring(0, commaIdx);
    options = parseUrlOptions(searchUrl.substring(commaIdx + 1));
  }
  const ctx: TemplateCtx = { key: key, page: page, baseUrl: baseUrl };
  url = applyUrlTemplate(url, ctx, true);
  if (options['body'] !== undefined) {
    options['body'] = applyUrlTemplate(options['body'], ctx, false);
  }
  if (options['headers'] !== undefined) {
    options['headers'] = applyUrlTemplate(options['headers'], ctx, false);
  }
  if (!url.startsWith('http')) { url = fullUrl(baseUrl, url); }
  return { url: url, options: options };
}

