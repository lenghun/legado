import { i18n } from '@kit.LocalizationKit';
import { Node, JsCtx, JsUnsupported, Val } from './JsExprTypes';

/** 受限表达式的白名单求值运行时。 */

const ajaxCache: Map<string, string> = new Map<string, string>();

export function primeAjaxCache(url: string, body: string): void {
  ajaxCache.set(url, body);
}

export function clearAjaxCache(): void {
  ajaxCache.clear();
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


export { Env, GLOBALS, isNum, callGlobal, javaFn, regexOf, truthy, toStr, toNum, isClosure };
