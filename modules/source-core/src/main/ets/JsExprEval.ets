import { Node, JsCtx, JsUnsupported, Val } from './JsExprTypes';
import { tokenize, Parser } from './JsExprSyntax';
import { Env, GLOBALS, callGlobal, javaFn, regexOf, truthy, toStr, toNum, isClosure, isNum } from './JsExprRuntime';

/** 表达式/语句求值：只调用 Runtime 的白名单内置函数。 */

interface JsClosure {
  params: string[];
  body: Node | null;
  expr: Node | null;
  env: Env;
}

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

/** facade 唯一入口：解析 + 执行，异常由调用方统一回落空串。 */
export function runJs(code: string, ctx: JsCtx): string {
  const parser = new Parser(tokenize(code));
  const prog = parser.parseProgram();
  const env = new Env(ctx);
  execBlock(prog, env);
  return toStr(env.returnValue);
}
