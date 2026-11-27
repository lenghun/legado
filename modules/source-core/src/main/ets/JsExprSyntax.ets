import { Token, Node, JsUnsupported } from './JsExprTypes';

/** 受限表达式的词法分析器 + 递归下降解析器。 */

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


export { tokenize };
export { Parser };
