import { i18n } from '@kit.LocalizationKit';
/**
 * JsExprFlow.ets — 书源 `@js:` / `<js>` 的**受限表达式求值器**（不是 JS 引擎）
 *
 * 背景（2026-11-08 实测 522 源合集）：349/522（66.9%）的源在规则里用 @js:/<js>，其中绝大多数
 * 是"对 result 做字符串/JSON 处理 + 取值"这类**纯表达式**：
 *   result.replace(/30/,'') / String(result) / java.getString('siteid') /
 *   java.put('k',x) / java.timeFormat(result[0]*1000) / a&&b?x:y / result.match(...)[1]
 *
 * 设计目标：把这些**声明式可表达**的部分支持起来，同时坚持项目铁律 R1（不执行任意源脚本）：
 *   · 只做词法/语法解析 + 白名单求值：无 eval、无 Function、无网络、无文件、无全局对象
 *   · 语句支持：var/let/const、if/else、return、表达式语句、块、for/while（最多 1000 次）
 *   · 表达式支持：字面量、变量、成员/下标、函数调用（白名单）、算术/比较/逻辑/三元/赋值/拼接
 *   · 白名单函数：String/Number/parseInt/parseFloat/Boolean/JSON.parse/JSON.stringify/Math.*
 *     java.encodeURI/encodeURIComponent/getString/put/get/timeFormat/log
 *   · 遇到 `function`、`new`、`Packages.*`、`JavaImporter`、箭头函数等 → 抛 Unsupported，调用方回落空串
 *
 * 任何异常都返回空串（与"不执行"时的行为一致），保证不会让整条规则崩。
 */

/** 求值上下文 */
export interface JsCtx {
  result: string;
  baseUrl: string;
  key: string;
  page: number;
  book: Record<string, string>;
  source: Record<string, string>;
  vars: Map<string, string>;
}

/** java.ajax 预取缓存：URL → 响应正文（由引擎在求值前填充；求值器只读，不发网络） */
const ajaxCache: Map<string, string> = new Map<string, string>();

export function primeAjaxCache(url: string, body: string): void {
  ajaxCache.set(url, body);
}

export function clearAjaxCache(): void {
  ajaxCache.clear();
}

export class JsUnsupported extends Error {
  constructor(msg: string) {
    super(msg);
  }
}

interface Token {
  kind: string; // num | str | id | op | eof
  text: string;
  num: number;
}

function tokenize(src: string): Token[] {
  const out: Token[] = [];
  let i = 0;
  const n = src.length;
  const isDigit = (c: string): boolean => c >= '0' && c <= '9';
  const isIdStart = (c: string): boolean => /[A-Za-z_$]/.test(c);
  const isIdPart = (c: string): boolean => /[A-Za-z0-9_$]/.test(c);
  while (i < n) {
    const c = src.charAt(i);
    if (c === ' ' || c === '\t' || c === '\n' || c === '\r') { i++; continue; }
    // 注释
    if (c === '/' && src.charAt(i + 1) === '/') { while (i < n && src.charAt(i) !== '\n') { i++; } continue; }
    if (c === '/' && src.charAt(i + 1) === '*') {
      i += 2;
      while (i < n && !(src.charAt(i) === '*' && src.charAt(i + 1) === '/')) { i++; }
      i += 2;
      continue;
    }
    // 字符串
    if (c === '\'' || c === '"' || c === '`') {
      const quote = c;
      i++;
      let s = '';
      while (i < n && src.charAt(i) !== quote) {
        if (src.charAt(i) === '\\') {
          const nx = src.charAt(i + 1);
          if (nx === 'n') { s += '\n'; } else if (nx === 't') { s += '\t'; } else if (nx === 'r') { s += '\r'; }
          else { s += nx; }
          i += 2;
          continue;
        }
        s += src.charAt(i);
        i++;
      }
      i++;
      out.push({ kind: 'str', text: s, num: 0 });
      continue;
    }
    // 正则字面量（只允许简单形式 /.../flags，供 replace/match 使用）
    if (c === '/') {
      let j = i + 1; let body = ''; let closed = false;
      while (j < n) {
        const ch = src.charAt(j);
        if (ch === '\\') { body += ch + src.charAt(j + 1); j += 2; continue; }
        if (ch === '/') { closed = true; break; }
        body += ch; j++;
      }
      if (closed) {
        let flags = '';
        j++;
        while (j < n && /[gimsuy]/.test(src.charAt(j))) { flags += src.charAt(j); j++; }
        out.push({ kind: 'regex', text: body + '\u0001' + flags, num: 0 });
        i = j;
        continue;
      }
    }
    // 数字
    if (isDigit(c) || (c === '.' && isDigit(src.charAt(i + 1)))) {
      let j = i; let s = '';
      while (j < n && /[0-9.]/.test(src.charAt(j))) { s += src.charAt(j); j++; }
      out.push({ kind: 'num', text: s, num: Number(s) });
      i = j;
      continue;
    }
    // 标识符
    if (isIdStart(c)) {
      let j = i; let s = '';
      while (j < n && isIdPart(src.charAt(j))) { s += src.charAt(j); j++; }
      out.push({ kind: 'id', text: s, num: 0 });
      i = j;
      continue;
    }
    // 多字符运算符
    const three = src.substring(i, i + 3);
    const two = src.substring(i, i + 2);
    if (three === '===' || three === '!==' || three === '>>>') { out.push({ kind: 'op', text: three, num: 0 }); i += 3; continue; }
    if (['==', '!=', '<=', '>=', '&&', '||', '++', '--', '+=', '-=', '*=', '/=', '=>'].indexOf(two) >= 0) {
      out.push({ kind: 'op', text: two, num: 0 }); i += 2; continue;
    }
    out.push({ kind: 'op', text: c, num: 0 });
    i++;
  }
  out.push({ kind: 'eof', text: '', num: 0 });
  return out;
}

/** 极简 AST（ArkTS 禁止无类型对象字面量，故用显式接口） */
type Val = Object | null;

interface Node {
  t: string;
  name?: string | null;
  op?: string | null;
  v?: Object | null;
  cond?: Node | null;
  then?: Node | null;
  alt?: Node | null;
  body?: Node[] | Node | null;
  items?: Node[] | null;
  pairs?: Node[] | null;
  k?: string | null;
  obj?: Node | null;
  idx?: Node | null;
  fn?: Node | null;
  args?: Node[] | null;
  l?: Node | null;
  r?: Node | null;
  c?: Node | null;
  a?: Node | null;
  b?: Node | null;
  left?: Node | null;
  right?: Node | null;
  init?: Node | null;
  iter?: Node | null;
  step?: Node | null;
  params?: string[] | null;
  expr?: Node | null;
}

class Parser {
  private toks: Token[];
  private pos: number = 0;

  constructor(toks: Token[]) {
    this.toks = toks;
  }

  private peek(): Token { return this.toks[this.pos]; }
  private next(): Token { const t = this.toks[this.pos]; this.pos++; return t; }
  private eat(text: string): boolean {
    if (this.peek().kind === 'op' && this.peek().text === text) { this.pos++; return true; }
    return false;
  }
  private expect(text: string): void {
    if (!this.eat(text)) { throw new JsUnsupported(`expected ${text} got ${this.peek().text}`); }
  }
  private isId(text: string): boolean {
    return this.peek().kind === 'id' && this.peek().text === text;
  }

  parseProgram(): Node[] {
    const stmts: Node[] = [];
    while (this.peek().kind !== 'eof') {
      stmts.push(this.parseStatement());
    }
    return stmts;
  }

  private parseBlockOrStatement(): Node {
    if (this.peek().kind === 'op' && this.peek().text === '{') {
      this.next();
      const body: Node[] = [];
      while (!(this.peek().kind === 'op' && this.peek().text === '}')) {
        if (this.peek().kind === 'eof') { throw new JsUnsupported('unclosed block'); }
        body.push(this.parseStatement());
      }
      this.next();
      const n1: Node = { t: 'block', body: body }; return n1;
    }
    return this.parseStatement();
  }

  private parseStatement(): Node {
    if (this.isId('var') || this.isId('let') || this.isId('const')) {
      this.next();
      const name = this.next().text;
      let init: Node | null = null;
      if (this.eat('=')) { init = this.parseExpression(); }
      this.eat(';');
      const n2: Node = { t: 'decl', name: name, init: init }; return n2;
    }
    if (this.isId('if')) {
      this.next();
      this.expect('(');
      const cond = this.parseExpression();
      this.expect(')');
      const then = this.parseBlockOrStatement();
      let alt: Node | null = null;
      if (this.isId('else')) { this.next(); alt = this.parseBlockOrStatement(); }
      const n3: Node = { t: 'if', cond: cond, then: then, alt: alt }; return n3;
    }
    if (this.isId('return')) {
      this.next();
      let v: Node | null = null;
      if (!(this.peek().kind === 'op' && (this.peek().text === ';' || this.peek().text === '}'))) {
        v = this.parseExpression();
      }
      this.eat(';');
      const n4: Node = { t: 'return', v: v }; return n4;
    }
    if (this.isId('while')) {
      this.next();
      this.expect('(');
      const cond = this.parseExpression();
      this.expect(')');
      const body = this.parseBlockOrStatement();
      const n5: Node = { t: 'while', cond: cond, body: body }; return n5;
    }
    if (this.isId('for')) {
      this.next();
      this.expect('(');
      // for (const x of arr)  或  for (init; cond; step)
      if (this.isId('const') || this.isId('let') || this.isId('var')) {
        this.next();
        const varName = this.next().text;
        if (this.isId('of') || this.isId('in')) {
          this.next();
          const iter = this.parseExpression();
          this.expect(')');
          const body = this.parseBlockOrStatement();
          const n6: Node = { t: 'forEach', name: varName, iter: iter, body: body }; return n6;
        }
        let init: Node | null = null;
        if (this.eat('=')) { init = this.parseExpression(); }
        this.expect(';');
        const cond2 = this.parseExpression();
        this.expect(';');
        const step = this.parseExpression();
        this.expect(')');
        const body2 = this.parseBlockOrStatement();
        const n7: Node = { t: 'for', name: varName, init: init, cond: cond2, step: step, body: body2 }; return n7;
      }
      const init2 = this.parseExpression();
      this.expect(';');
      const cond3 = this.parseExpression();
      this.expect(';');
      const step2 = this.parseExpression();
      this.expect(')');
      const body3 = this.parseBlockOrStatement();
      const n8: Node = { t: 'for', name: '', init: init2, cond: cond3, step: step2, body: body3 }; return n8;
    }
    if (this.isId('function')) {
      this.next();
      const fname = this.next().text;
      this.expect('(');
      const params: string[] = [];
      while (!(this.peek().kind === 'op' && this.peek().text === ')')) {
        params.push(this.next().text);
        if (!this.eat(',')) { break; }
      }
      this.expect(')');
      const body = this.parseBlockOrStatement();
      const fn: Node = { t: 'funcdecl' };
      fn.name = fname; fn.params = params; fn.body = body;
      return fn;
    }
    if (this.peek().kind === 'op' && this.peek().text === '{') {
      return this.parseBlockOrStatement();
    }
    const expr = this.parseExpression();
    this.eat(';');
    const n9: Node = { t: 'expr', v: expr }; return n9;
  }

  // Pratt 解析
  private parseExpression(): Node { return this.parseAssign(); }

  private parseAssign(): Node {
    // 箭头函数：x => expr | (a, b) => expr
    const arrow = this.tryParseArrow();
    if (arrow !== null) { return arrow; }
    const left = this.parseTernary();
    const t = this.peek();
    if (t.kind === 'op' && (t.text === '=' || t.text === '+=' || t.text === '-=')) {
      this.next();
      const right = this.parseAssign();
      const n10: Node = { t: 'assign', op: t.text, left: left, right: right }; return n10;
    }
    return left;
  }

  /** 尝试解析箭头函数；不是箭头则回退（不消费 token） */
  private tryParseArrow(): Node | null {
    const save = this.pos;
    const params: string[] = [];
    if (this.peek().kind === 'id' && this.toks[this.pos + 1] !== undefined
        && this.toks[this.pos + 1].kind === 'op' && this.toks[this.pos + 1].text === '=>') {
      params.push(this.next().text);
    } else if (this.peek().kind === 'op' && this.peek().text === '(') {
      this.next();
      while (!(this.peek().kind === 'op' && this.peek().text === ')')) {
        if (this.peek().kind !== 'id') { this.pos = save; return null; }
        params.push(this.next().text);
        if (!this.eat(',')) { break; }
      }
      if (!this.eat(')')) { this.pos = save; return null; }
      if (!(this.peek().kind === 'op' && this.peek().text === '=>')) { this.pos = save; return null; }
    } else {
      return null;
    }
    if (!this.eat('=>')) { this.pos = save; return null; }
    if (this.peek().kind === 'op' && this.peek().text === '{') {
      const block = this.parseBlockOrStatement();
      const nodeObj: Node = { t: 'arrow' };
      nodeObj.params = params; nodeObj.body = block;
      return nodeObj;
    }
    const expr = this.parseAssign();
    const nodeObj2: Node = { t: 'arrow' };
    nodeObj2.params = params; nodeObj2.expr = expr;
    return nodeObj2;
  }

  private parseTernary(): Node {
    const cond = this.parseBinary(0);
    if (this.peek().kind === 'op' && this.peek().text === '?') {
      this.next();
      const a = this.parseAssign();
      this.expect(':');
      const b = this.parseAssign();
      const n11: Node = { t: 'cond', c: cond, a: a, b: b }; return n11;
    }
    return cond;
  }

  private precedence(op: string): number {
    if (op === '||') { return 1; }
    if (op === '&&') { return 2; }
    if (op === '==' || op === '!=' || op === '===' || op === '!==') { return 3; }
    if (op === '<' || op === '>' || op === '<=' || op === '>=') { return 4; }
    if (op === '+' || op === '-') { return 5; }
    if (op === '*' || op === '/' || op === '%') { return 6; }
    return 0;
  }

  private parseBinary(minPrec: number): Node {
    let left = this.parseUnary();
    while (true) {
      const t = this.peek();
      if (t.kind !== 'op') { break; }
      const p = this.precedence(t.text);
      if (p === 0 || p <= minPrec) { break; }
      this.next();
      const right = this.parseBinary(p);
      left = ({ t: 'bin', op: t.text, l: left, r: right } as Node);
    }
    return left;
  }

  private parseUnary(): Node {
    const t = this.peek();
    if (t.kind === 'op' && (t.text === '!' || t.text === '-' || t.text === '+')) {
      this.next();
      const n12: Node = { t: 'unary', op: t.text, v: this.parseUnary() }; return n12;
    }
    return this.parsePostfix();
  }

  private parsePostfix(): Node {
    let node = this.parsePrimary();
    while (true) {
      if (this.eat('.')) {
        const name = this.next().text;
        node = ({ t: 'member', obj: node, name: name } as Node);
        continue;
      }
      if (this.eat('[')) {
        const idx = this.parseExpression();
        this.expect(']');
        node = ({ t: 'index', obj: node, idx: idx } as Node);
        continue;
      }
      if (this.peek().kind === 'op' && (this.peek().text === '++' || this.peek().text === '--')) {
        const op = this.next().text;
        node = ({ t: 'postfix', op: op, v: node } as Node);
        continue;
      }
      if (this.eat('(')) {
        const args: Node[] = [];
        if (!(this.peek().kind === 'op' && this.peek().text === ')')) {
          args.push(this.parseExpression());
          while (this.eat(',')) { args.push(this.parseExpression()); }
        }
        this.expect(')');
        node = ({ t: 'call', fn: node, args: args } as Node);
        continue;
      }
      break;
    }
    return node;
  }

  private parsePrimary(): Node {
    const t = this.next();
    if (t.kind === 'num') { const n13: Node = { t: 'lit', v: t.num }; return n13; }
    if (t.kind === 'str') { const n14: Node = { t: 'lit', v: t.text }; return n14; }
    if (t.kind === 'regex') { const n15: Node = { t: 'regex', v: t.text }; return n15; }
    if (t.kind === 'id') {
      if (t.text === 'true') { const n16: Node = { t: 'lit', v: true }; return n16; }
      if (t.text === 'false') { const n17: Node = { t: 'lit', v: false }; return n17; }
      if (t.text === 'null' || t.text === 'undefined') { const n18: Node = { t: 'lit', v: null }; return n18; }
      if (t.text === 'function' || t.text === 'new') { throw new JsUnsupported(t.text); }
      const n19: Node = { t: 'id', name: t.text }; return n19;
    }
    if (t.kind === 'op' && t.text === '(') {
      const e = this.parseExpression();
      this.expect(')');
      return e;
    }
    if (t.kind === 'op' && t.text === '{') {
      // 对象字面量：{a:1, 'b':2}
      const pairs: Node[] = [];
      while (!(this.peek().kind === 'op' && this.peek().text === '}')) {
        const kTok = this.next();
        const key = kTok.kind === 'str' ? kTok.text : kTok.text;
        this.expect(':');
        const val = this.parseExpression();
        const pr: Node = { t: 'pair', k: key, v: val }; pairs.push(pr);
        if (!this.eat(',')) { break; }
      }
      this.expect('}');
      const n20: Node = { t: 'object', pairs: pairs }; return n20;
    }
    if (t.kind === 'op' && t.text === '[') {
      const arr: Node[] = [];
      if (!(this.peek().kind === 'op' && this.peek().text === ']')) {
        arr.push(this.parseExpression());
        while (this.eat(',')) { arr.push(this.parseExpression()); }
      }
      this.expect(']');
      const n21: Node = { t: 'array', items: arr }; return n21;
    }
    throw new JsUnsupported(`unexpected token ${t.text}`);
  }
}

/** 求值结果统一装箱成 Object（string/number/boolean/null/数组/对象） */
class Env {
  vars: Map<string, Val> = new Map();
  ctx: JsCtx;
  returned: boolean = false;
  returnValue: Val = null;
  /** 闭包作用域链（箭头函数/函数声明捕获定义处作用域） */
  parent: Env | null;

  constructor(ctx: JsCtx, parent: Env | null = null) {
    this.ctx = ctx;
    this.parent = parent;
  }

  lookup(name: string): Val {
    let e: Env | null = this;
    while (e !== null) {
      if (e.vars.has(name)) { return e.vars.get(name) as Val; }
      e = e.parent;
    }
    return null;
  }

  has(name: string): boolean {
    let e: Env | null = this;
    while (e !== null) {
      if (e.vars.has(name)) { return true; }
      e = e.parent;
    }
    return false;
  }
}

/** 运行期闭包对象（箭头函数 / 函数声明） */
interface JsClosure {
  params: string[];
  body: Node | null;
  expr: Node | null;
  env: Env;
}


/** 调用闭包：参数绑定到子作用域，执行表达式或块体 */
function callClosure(cl: JsClosure, args: Val[]): Val {
  const inner = new Env(cl.env.ctx, cl.env);
  for (let i = 0; i < cl.params.length; i++) {
    inner.vars.set(cl.params[i], args.length > i ? args[i] : null);
  }
  if (cl.expr !== null) { return evalNode(cl.expr, inner); }
  if (cl.body !== null) {
    execBlock([cl.body], inner);
    return inner.returnValue;
  }
  return null;
}

const GLOBALS: string[] = ['String', 'Number', 'parseInt', 'parseFloat', 'Boolean', 'isNaN'];

function isClosure(v: Val): boolean {
  if (v === null || v === undefined || typeof v !== 'object') { return false; }
  return (v as JsClosure).params !== undefined;
}

function isNum(v: Val): boolean { return typeof v === 'number'; }
function toStr(v: Val): string {
  if (v === null || v === undefined) { return ''; }
  if (typeof v === 'string') { return v as string; }
  if (typeof v === 'boolean') { return (v as boolean) ? 'true' : 'false'; }
  if (typeof v === 'number') {
    const n = v as number;
    return Number.isInteger(n) ? String(n) : String(n);
  }
  if (Array.isArray(v)) { return (v as Object[]).map((x: Val): string => toStr(x)).join(','); }
  return '';
}
function toNum(v: Val): number {
  if (typeof v === 'number') { return v as number; }
  if (typeof v === 'boolean') { return (v as boolean) ? 1 : 0; }
  if (typeof v === 'string') { const n = Number((v as string).trim()); return Number.isNaN(n) ? 0 : n; }
  return 0;
}
function truthy(v: Val): boolean {
  if (v === null || v === undefined) { return false; }
  if (typeof v === 'boolean') { return v as boolean; }
  if (typeof v === 'number') { return (v as number) !== 0; }
  if (typeof v === 'string') { return (v as string).length > 0; }
  if (Array.isArray(v)) { return (v as Object[]).length > 0; }
  return true;
}

function regexOf(token: string): RegExp {
  const parts = token.split('\u0001');
  const body = parts[0];
  const flags = parts.length > 1 ? parts[1] : '';
  return new RegExp(body, flags.indexOf('g') >= 0 ? 'g' : '');
}

function callMember(obj: Val, name: string, args: Val[]): Val {
  const a0: Val = args.length > 0 ? args[0] : null;
  const a1: Val = args.length > 1 ? args[1] : null;
  if (typeof obj === 'string') {
    const s = obj as string;
    if (name === 'replace') {
      const pat: Val = a0;
      const rep = toStr(a1);
      if (pat instanceof RegExp) { return s.replace(pat as RegExp, rep); }
      return s.replace(toStr(pat), rep);
    }
    if (name === 'replaceAll') { return s.split(toStr(a0)).join(toStr(a1)); }
    if (name === 'match') {
      const m = (a0 instanceof RegExp) ? s.match(a0 as RegExp) : s.match(new RegExp(toStr(a0)));
      if (m === null) { return null; }
      const arrOut: string[] = [];
      for (let i = 0; i < m.length; i++) { arrOut.push(m[i] as string); }
      return arrOut;
    }
    if (name === 'split') {
      const sep = toStr(a0);
      if (a0 instanceof RegExp) { return s.split(a0 as RegExp); }
      return sep.length === 0 ? Array.from(s) as Object[] : s.split(sep);
    }
    if (name === 'slice') { return s.slice(toNum(a0), args.length > 1 ? toNum(a1) : undefined); }
    if (name === 'substring') { return s.substring(toNum(a0), args.length > 1 ? toNum(a1) : undefined); }
    if (name === 'indexOf') { return s.indexOf(toStr(a0)); }
    if (name === 'lastIndexOf') { return s.lastIndexOf(toStr(a0)); }
    if (name === 'includes') { return s.indexOf(toStr(a0)) >= 0; }
    if (name === 'startsWith') { return s.indexOf(toStr(a0)) === 0; }
    if (name === 'endsWith') { return s.endsWith(toStr(a0)); }
    if (name === 'trim') { return s.trim(); }
    if (name === 'toUpperCase') { return s.toUpperCase(); }
    if (name === 'toLowerCase') { return s.toLowerCase(); }
    if (name === 'charAt') { return s.charAt(toNum(a0)); }
    if (name === 'toString') { return s; }
    throw new JsUnsupported(`string.${name}`);
  }
  if (Array.isArray(obj)) {
    const arr = obj as Val[];
    if (name === 'join') { return arr.map((x: Val): string => toStr(x)).join(args.length > 0 ? toStr(a0) : ','); }
    if (name === 'slice') { return arr.slice(toNum(a0), args.length > 1 ? toNum(a1) : undefined); }
    if (name === 'indexOf') { return arr.findIndex((x: Val): boolean => toStr(x) === toStr(a0)); }
    if ((name === 'map' || name === 'filter' || name === 'forEach' || name === 'some' || name === 'every')
        && args.length > 0 && isClosure(a0)) {
      const fn = a0 as JsClosure;
      const out: Val[] = [];
      for (let i = 0; i < arr.length; i++) {
        const r = callClosure(fn, [arr[i], i]);
        if (name === 'map') { out.push(r); }
        else if (name === 'filter') { if (truthy(r)) { out.push(arr[i]); } }
        else if (name === 'forEach') { /* 仅副作用 */ }
        else if (name === 'some') { if (truthy(r)) { return true; } }
        else if (name === 'every') { if (!truthy(r)) { return false; } }
      }
      if (name === 'map' || name === 'filter') { return out; }
      if (name === 'some') { return false; }
      if (name === 'every') { return true; }
      return null;
    }
    if (name === 'map') { throw new JsUnsupported('array.map'); }
    if (name === 'length') { return arr.length; }
    throw new JsUnsupported(`array.${name}`);
  }
  if (isNum(obj)) {
    const n = obj as number;
    if (name === 'toFixed') { return n.toFixed(toNum(a0)); }
    if (name === 'toString') { return String(n); }
    throw new JsUnsupported(`number.${name}`);
  }
  if (obj !== null && obj !== undefined && !Array.isArray(obj)) {
    if (name === 'toString') { return JSON.stringify(obj); }
    if (name === 'length') { return Object.keys(obj as Record<string, Val>).length; }
  }
  throw new JsUnsupported(`member call on ${typeof obj}`);
}

function callGlobal(name: string, args: Val[], env: Env): Val {
  const c = env.ctx;
  const a0: Val = args.length > 0 ? args[0] : null;
  if (name === 'String') { return toStr(a0); }
  if (name === 'Number') { return toNum(a0); }
  if (name === 'parseInt') { return parseInt(toStr(a0), args.length > 1 ? toNum(args[1]) : 10); }
  if (name === 'parseFloat') { return parseFloat(toStr(a0)); }
  if (name === 'Boolean') { return truthy(a0); }
  if (name === 'isNaN') { return Number.isNaN(toNum(a0)); }
  throw new JsUnsupported(`global.${name}`);
}

function javaFn(name: string, args: Val[], env: Env): Val {
  const c = env.ctx;
  if (name === 'encodeURI') { return encodeURI(toStr(args[0])); }
  if (name === 'encodeURIComponent') { return encodeURIComponent(toStr(args[0])); }
  if (name === 'getString') {
    // java.getString('a.b') / java.getString(result, 'a.b')
    let path = '';
    if (args.length >= 2) { path = toStr(args[1]); } else { path = toStr(args[0]); }
    return getJsonPath(toStr(args.length >= 2 ? args[0] : c.result), path);
  }
  if (name === 'put') {
    if (args.length >= 2) { env.vars.set(toStr(args[0]), toStr(args[1])); }
    return '';
  }
  if (name === 'get') { const k = toStr(args[0]); return env.vars.has(k) ? env.vars.get(k) as Object : ''; }
  if (name === 'timeFormat') {
    const ms = toNum(args[0]);
    const d = new Date(ms > 0 ? ms : Date.now());
    return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
  }
  if (name === 'log') {
    return '';
  }
  if (name === 't2s' || name === 's2t') {
    // 繁简转换：HarmonyOS i18n.Transliterator（ICU）；不支持的环境原样返回
    const raw = toStr(args[0]);
    try {
      const tid = name === 't2s' ? 'Traditional-Simplified' : 'Simplified-Traditional';
      const tr = i18n.Transliterator.getInstance(tid);
      return tr.transform(raw);
    } catch (e) {
      return raw;
    }
  }
  if (name === 'ajax') {
    const u = toStr(args[0]);
    const hit = ajaxCache.get(u);
    if (hit === undefined) { throw new JsUnsupported('java.ajax(cache-miss)'); }
    return hit;
  }
  throw new JsUnsupported(`java.${name}`);
}

function pad2(n: number): string { return n < 10 ? `0${n}` : `${n}`; }

/** 简单 JSON 路径取值（a.b[0].c） */
export function getJsonPath(jsonText: string, path: string): string {
  try {
    let cur: Val = jsonText;
    let parsed = false;
    const segs: string[] = path.split('.').filter((s: string): boolean => s.length > 0);
    for (const seg of segs) {
      const idx = seg.match(/^([^\\[]*)\\[(\\d+)\\]$/);
      let key = seg;
      let ix = -1;
      if (idx !== null) { key = idx[1]; ix = parseInt(idx[2], 10); }
      if (!parsed) {
        cur = JSON.parse(jsonText) as Object;
        parsed = true;
      }
      if (key.length > 0) {
        if (cur === null || cur === undefined || Array.isArray(cur)) { return ''; }
        cur = (cur as Record<string, Val>)[key];
      }
      if (ix >= 0) {
        if (!Array.isArray(cur)) { return ''; }
        cur = (cur as Object[])[ix];
      }
    }
    return cur === null || cur === undefined ? '' : toStr(cur);
  } catch (e) {
    return '';
  }
}

function evalNode(node: Node, env: Env): Val {
  const t = node.t as string;
  if (t === 'lit') { return node.v as Object; }
  if (t === 'regex') { return regexOf(node.v as string); }
  if (t === 'array') {
    const items = node.items as Node[];
    return items.map((x: Node): Val => evalNode(x, env));
  }
  if (t === 'arrow') {
    const closure: JsClosure = {
      params: (node.params as string[]),
      body: (node.body as Node | null) ?? null,
      expr: (node.expr as Node | null) ?? null,
      env: env,
    };
    return closure as Val;
  }
  if (t === 'object') {
    const out: Record<string, Val> = {};
    for (const pr of node.pairs as Node[]) {
      out[pr.k as string] = evalNode(pr.v as Node, env);
    }
    return out;
  }
  if (t === 'id') {
    const name = node.name as string;
    if (env.vars.has(name)) { return env.vars.get(name) as Object; }
    const c = env.ctx;
    if (name === 'result') { return c.result; }
    if (name === 'baseUrl') { return c.baseUrl; }
    if (name === 'key' || name === 'keyword') { return c.key; }
    if (name === 'page') { return c.page; }
    if (name === 'source') { return c.source; }
    if (name === 'book') { return c.book; }
    if (name === 'cookie') { return new Map<string, Object>(); }
    if (name === 'JSON') { return 'JSON'; }
    if (name === 'Math') { return 'Math'; }
    if (name === 'java') { return 'java'; }
    throw new JsUnsupported(`identifier ${name}`);
  }
  if (t === 'member') {
    const obj = evalNode(node.obj as Node, env);
    const name = node.name as string;
    if (typeof obj === 'string' && (obj as string) === 'JSON') { return `JSON.${name}`; }
    if (typeof obj === 'string' && (obj as string) === 'Math') { return `Math.${name}`; }
    if (typeof obj === 'string' && (obj as string) === 'java') { return `java.${name}`; }
    if (name === 'length') {
      if (typeof obj === 'string') { return (obj as string).length; }
      if (Array.isArray(obj)) { return (obj as Object[]).length; }
      throw new JsUnsupported('length');
    }
    if (obj instanceof Map) { const m = obj as Map<string, Object>; return m.has(name) ? m.get(name) as Object : ''; }
    if (typeof obj === 'string') { throw new JsUnsupported('string prop'); }
    if (obj !== null && obj !== undefined && !Array.isArray(obj)) {
      return (obj as Record<string, Val>)[name];
    }
    throw new JsUnsupported(`member ${name}`);
  }
  if (t === 'index') {
    const obj = evalNode(node.obj as Node, env);
    const idx = evalNode(node.idx as Node, env);
    if (Array.isArray(obj)) { const i = toNum(idx); const arr = obj as Object[]; return i >= 0 && i < arr.length ? arr[i] : null; }
    if (typeof obj === 'string') { return (obj as string).charAt(toNum(idx)); }
    if (obj !== null && obj !== undefined) { return (obj as Record<string, Val>)[toStr(idx)]; }
    return null;
  }
  if (t === 'call') {
    const fnNode = node.fn as Node;
    const args: Val[] = (node.args as Node[]).map((a: Node): Val => evalNode(a, env));
    // 方法调用
    if ((fnNode.t as string) === 'member') {
      const objNode = fnNode.obj as Node;
      const name = fnNode.name as string;
      const obj = evalNode(objNode, env);
      if (obj === 'JSON') {
        if (name === 'parse') { return JSON.parse(toStr(args[0])) as Object; }
        if (name === 'stringify') { return JSON.stringify(args[0]); }
        throw new JsUnsupported(`JSON.${name}`);
      }
      if (obj === 'Math') {
        const x = toNum(args[0]);
        if (name === 'abs') { return Math.abs(x); }
        if (name === 'floor') { return Math.floor(x); }
        if (name === 'ceil') { return Math.ceil(x); }
        if (name === 'round') { return Math.round(x); }
        if (name === 'max') { return Math.max(x, toNum(args[1])); }
        if (name === 'min') { return Math.min(x, toNum(args[1])); }
        if (name === 'random') { return 0.5; }
        throw new JsUnsupported(`Math.${name}`);
      }
      if (obj === 'java') { return javaFn(name, args, env); }
      return callMember(obj, name, args);
    }
    if ((fnNode.t as string) === 'arrow') {
      const cl = evalNode(fnNode, env);
      return callClosure(cl as JsClosure, args);
    }
    if ((fnNode.t as string) === 'id') {
      const fname = fnNode.name as string;
      // 内置全局函数优先（String/Number/... 在 id 求值里不是变量）
      if (GLOBALS.indexOf(fname) >= 0) { return callGlobal(fname, args, env); }
      const maybe = evalNode(fnNode, env);
      if (isClosure(maybe)) { return callClosure(maybe as JsClosure, args); }
      return callGlobal(fname, args, env);
    }
    throw new JsUnsupported('call target');
  }
  if (t === 'postfix') {
    const vNode = node.v as Node;
    if ((vNode.t as string) !== 'id') { throw new JsUnsupported('postfix target'); }
    const nm = vNode.name as string;
    const cur = env.vars.has(nm) ? toNum(env.vars.get(nm) as Object) : 0;
    env.vars.set(nm, (node.op as string) === '++' ? cur + 1 : cur - 1);
    return cur;
  }
  if (t === 'unary') {
    const v = evalNode(node.v as Node, env);
    const op = node.op as string;
    if (op === '!') { return !truthy(v); }
    if (op === '-') { return -toNum(v); }
    return toNum(v);
  }
  if (t === 'bin') {
    const op = node.op as string;
    if (op === '&&') {
      const l = evalNode(node.l as Node, env);
      return truthy(l) ? evalNode(node.r as Node, env) : l;
    }
    if (op === '||') {
      const l = evalNode(node.l as Node, env);
      return truthy(l) ? l : evalNode(node.r as Node, env);
    }
    const l = evalNode(node.l as Node, env);
    const r = evalNode(node.r as Node, env);
    if (op === '+') {
      if (typeof l === 'string' || typeof r === 'string') { return toStr(l) + toStr(r); }
      return toNum(l) + toNum(r);
    }
    if (op === '-') { return toNum(l) - toNum(r); }
    if (op === '*') { return toNum(l) * toNum(r); }
    if (op === '/') { return toNum(l) / toNum(r); }
    if (op === '%') { return toNum(l) % toNum(r); }
    if (op === '==') { return toStr(l) === toStr(r) || toNum(l) === toNum(r); }
    if (op === '!=') { return !(toStr(l) === toStr(r) || toNum(l) === toNum(r)); }
    if (op === '===' || op === '!==') {
      const eq = (typeof l === typeof r) && toStr(l) === toStr(r);
      return op === '===' ? eq : !eq;
    }
    if (op === '<') { return toNum(l) < toNum(r); }
    if (op === '>') { return toNum(l) > toNum(r); }
    if (op === '<=') { return toNum(l) <= toNum(r); }
    if (op === '>=') { return toNum(l) >= toNum(r); }
    throw new JsUnsupported(`bin ${op}`);
  }
  if (t === 'cond') {
    return truthy(evalNode(node.c as Node, env)) ? evalNode(node.a as Node, env) : evalNode(node.b as Node, env);
  }
  if (t === 'assign') {
    const left = node.left as Node;
    if ((left.t as string) !== 'id') { throw new JsUnsupported('assign target'); }
    const name = left.name as string;
    const val = evalNode(node.right as Node, env);
    const op = node.op as string;
    if (op === '=') { env.vars.set(name, val); return val; }
    const cur = env.vars.has(name) ? env.vars.get(name) as Object : 0;
    const nv = op === '+=' ? toNum(cur) + toNum(val) : toNum(cur) - toNum(val);
    env.vars.set(name, nv);
    return nv;
  }
  throw new JsUnsupported(`node ${t}`);
}

function execBlock(stmts: Node[], env: Env): void {
  for (const st of stmts) {
    if (env.returned) { return; }
    const t = st.t as string;
    if (t === 'decl') {
      const init = st.init as Node | null;
      env.vars.set(st.name as string, init === null ? null : evalNode(init, env));
      continue;
    }
    if (t === 'funcdecl') {
      const cl: JsClosure = {
        params: st.params as string[],
        body: st.body as Node,
        expr: null,
        env: env,
      };
      env.vars.set(st.name as string, cl as Val);
      continue;
    }
    if (t === 'expr') { env.returnValue = evalNode(st.v as Node, env); continue; }
    if (t === 'return') {
      const v = st.v as Node | null;
      env.returnValue = v === null ? null : evalNode(v, env);
      env.returned = true;
      return;
    }
    if (t === 'block') { execBlock(st.body as Node[], env); continue; }
    if (t === 'if') {
      const cond = evalNode(st.cond as Node, env);
      if (truthy(cond)) { execBlock([st.then as Node], env); } else {
        const alt = st.alt as Node | null;
        if (alt !== null) { execBlock([alt], env); }
      }
      continue;
    }
    if (t === 'while') {
      let guard = 0;
      while (truthy(evalNode(st.cond as Node, env)) && guard < 1000) {
        execBlock([st.body as Node], env);
        if (env.returned) { return; }
        guard++;
      }
      continue;
    }
    if (t === 'for') {
      const name = st.name as string;
      const init = st.init as Node | null;
      if (init !== null) {
        if (name.length > 0) { env.vars.set(name, evalNode(init, env)); } else { evalNode(init, env); }
      }
      let guard2 = 0;
      while (truthy(evalNode(st.cond as Node, env)) && guard2 < 1000) {
        execBlock([st.body as Node], env);
        if (env.returned) { return; }
        evalNode(st.step as Node, env);
        guard2++;
      }
      continue;
    }
    if (t === 'forEach') {
      const arr = evalNode(st.iter as Node, env);
      const items: Val[] = Array.isArray(arr) ? arr as Val[] : [];
      for (const it of items) {
        env.vars.set(st.name as string, it);
        execBlock([st.body as Node], env);
        if (env.returned) { return; }
      }
      continue;
    }
    throw new JsUnsupported(`stmt ${t}`);
  }
}

/**
 * 求值一段 @js:/<js> 代码。
 * 不支持的结构抛 JsUnsupported（调用方捕获后回落空串，等价于旧行为）。
 */
export function evalJs(code: string, ctx: JsCtx): string {
  const src: string = code.trim();
  if (src.length === 0) { return ''; }
  const toks = tokenize(src);
  const parser = new Parser(toks);
  const prog = parser.parseProgram();
  const env = new Env(ctx);
  execBlock(prog, env);
  return toStr(env.returnValue);
}
