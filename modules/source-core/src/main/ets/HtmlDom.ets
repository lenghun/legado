/** 轻量 HTML 解析与文本/HTML 序列化（RuleEngineCore 的 DOM 层）。 */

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
