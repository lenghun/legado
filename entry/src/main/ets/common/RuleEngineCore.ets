import { evalJs, JsCtx } from './JsExprFlow';
import { DomNode, textContent, textNodes, innerHtml } from './HtmlDom';
import { queryAll } from './CssSelector';

/**
 * RuleEngineCore — 书源规则执行门面：正则链、CSS/JSONPath 取值、URL/模板。
 * DOM 解析在 HtmlDomFlow，选择器在 CssSelectorFlow；本文件保留 rule-root 与 URL 语义。
 */

export * from './HtmlDom';
export * from './CssSelector';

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

