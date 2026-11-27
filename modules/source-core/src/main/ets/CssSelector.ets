import { DomNode, textContent } from './HtmlDom';

/** CSS 选择器解析与匹配（RuleEngineCore 的选择器层）。 */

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
