#!/usr/bin/env node
/**
 * tests/node/run.mjs — Node直跑UT极简runner（零第三方测试框架依赖）
 *
 * 设计要点：
 * 1. 用 typescript 包（npm devDeps已有typescript@6）的 ts.transpileModule 把 .ets 转成 JS：
 *    - ArkTS装饰器/类型注解/interface/enum 声明在transpile时自然剥掉或降级为JS对象
 *    - compilerOptions 用 CommonJS 目标，配自研 require() 拦截加载 transpile 产物
 * 2. 自研极简 require()：拦截 .ets 请求 → 读源码 → transpile → 包一层 (module, exports, require)
 *    → import路径重写：'./BookSourceTypes' 等相对路径改指向 .ets 原文件（同样走transpile）
 * 3. @ohos.* / @kit.* 系统能力（hilog、fileIo等）在Node下不存在 → 注入stub：
 *    - hilog.info/error 等 → 打印到 stderr（调试可见，不影响断言）
 *    - fileIo.* → 抛错（第1层不该用到文件IO）
 * 4. describe/it/expect 极简框架：与 hypium 写法兼容（it(name, filter, fn)、
 *    expect(x).assertEqual(y) 等），收集结果统一输出 PASS/FAIL 汇总，exit code 0/1
 * 5. 测试文件约定：tests/node/*.test.mjs，导出 register(suite) 或直接调用全局 describe/it
 */

import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import url from 'node:url';
import ts from 'typescript';

const __filename = url.fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PROJECT_ROOT = path.resolve(__dirname, '..', '..');

// ---------------------------------------------------------------------------
// 1. 极简测试框架：describe / it / expect
// ---------------------------------------------------------------------------

const suites = []; // [{ name, tests: [{name, fn}] }]
let currentSuite = null;
const onlyQueue = [];

function describe(name, fn) {
  const suite = { name, tests: [], beforeAll: [], beforeEach: [] };
  suites.push(suite);
  const prev = currentSuite;
  currentSuite = suite;
  try { fn(); } finally { currentSuite = prev; }
}

function beforeAll(fn) {
  if (!currentSuite) throw new Error('beforeAll() outside describe');
  currentSuite.beforeAll.push(fn);
}

function beforeEach(fn) {
  if (!currentSuite) throw new Error('beforeEach() outside describe');
  currentSuite.beforeEach.push(fn);
}

async function beforeAllSuite(suite) {
  for (const fn of suite.beforeAll) await fn();
}

async function runTest(t, suite) {
  for (const fn of suite.beforeEach) await fn();
  await t.fn();
}

function it(name, filterOrFn, maybeFn) {
  // hypium风格: it(name, filter, fn)；兼容 it(name, fn)
  const fn = typeof filterOrFn === 'function' ? filterOrFn : maybeFn;
  if (!currentSuite) throw new Error(`it() outside describe: ${name}`);
  if (typeof fn !== 'function') {
    currentSuite.tests.push({ name, fn: null, skipped: true });
    return;
  }
  currentSuite.tests.push({ name, fn, skipped: false });
}

class Expectation {
  constructor(actual, negated = false) {
    this.actual = actual;
    this.negated = negated;
  }
  _pass() { return !this.negated; }
  _fail(msg) { throw new Error(msg); }
  _fmt(v) {
    try { return JSON.stringify(v); } catch { return String(v); }
  }
  assertEqual(expected) {
    const ok = this.actual === expected;
    if (ok === this._pass()) return this;
    this._fail(`assertEqual: expected ${this._fmt(expected)}, got ${this._fmt(this.actual)}`);
  }
  assertNotEqual(expected) {
    const ok = this.actual !== expected;
    if (ok === this._pass()) return this;
    this._fail(`assertNotEqual: expected NOT ${this._fmt(expected)}, got ${this._fmt(this.actual)}`);
  }
  assertTrue() {
    const ok = this.actual === true;
    if (ok === this._pass()) return this;
    this._fail(`assertTrue: expected true, got ${this._fmt(this.actual)}`);
  }
  assertFalse() {
    const ok = this.actual === false;
    if (ok === this._pass()) return this;
    this._fail(`assertFalse: expected false, got ${this._fmt(this.actual)}`);
  }
  assertNull() {
    const ok = this.actual === null || this.actual === undefined;
    if (ok === this._pass()) return this;
    this._fail(`assertNull: expected null/undefined, got ${this._fmt(this.actual)}`);
  }
  assertNotNull() {
    const ok = this.actual !== null && this.actual !== undefined;
    if (ok === this._pass()) return this;
    this._fail(`assertNotNull: expected non-null, got null/undefined`);
  }
  toEqual(expected) {
    const ok = deepEqual(this.actual, expected);
    if (ok === this._pass()) return this;
    this._fail(`toEqual: expected ${this._fmt(expected)}, got ${this._fmt(this.actual)}`);
  }
  // hypium的链式取反写法 expect(x).not().assertEqual(y)
  not() { return new Expectation(this.actual, !this.negated); }
}

function deepEqual(a, b) {
  if (a === b) return true;
  if (typeof a !== typeof b) return false;
  if (a === null || b === null || typeof a !== 'object') return false;
  if (Array.isArray(a) !== Array.isArray(b)) return false;
  const ka = Object.keys(a), kb = Object.keys(b);
  if (ka.length !== kb.length) return false;
  for (const k of ka) {
    if (!Object.prototype.hasOwnProperty.call(b, k)) return false;
    if (!deepEqual(a[k], b[k])) return false;
  }
  return true;
}

function expect(actual) { return new Expectation(actual); }

// ---------------------------------------------------------------------------
// 2. ArkTS → JS transpile + 自研require（.ets拦截 + 路径重写 + 系统API stub）
// ---------------------------------------------------------------------------

const transpileCache = new Map(); // absEtsPath → module.exports

function transpileEts(source, fileName) {
  const out = ts.transpileModule(source, {
    fileName,
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020,
      esModuleInterop: true,
    },
  });
  return out.outputText;
}

/** .ets源码中的 import 路径重写：'./Foo' → './Foo.ets'（无扩展名时补.ets）。 */
function rewriteEtsImports(transpiled) {
  // require("./BookSourceTypes") → require("./BookSourceTypes.ets")
  return transpiled.replace(
    /require\((['"])(\.[^'"]*?)\1\)/g,
    (m, q, p) => {
      if (p.endsWith('.ets') || p.endsWith('.js') || p.endsWith('.json')) return m;
      return `require(${q}${p}.ets${q})`;
    }
  );
}

/**
 * 在Node里同步"require"一个.ets文件：transpile后以CommonJS执行。
 * 相对import递归解析到同目录的.ets文件；@ohos.* / @kit.* 返回stub。
 */
function loadEtsModule(absEtsPath) {
  const key = path.resolve(absEtsPath);
  if (transpileCache.has(key)) return transpileCache.get(key);

  const source = fs.readFileSync(key, 'utf8');
  let js = transpileEts(source, key);
  js = rewriteEtsImports(js);

  const moduleObj = { exports: {} };
  transpileCache.set(key, moduleObj.exports); // 先占位防循环依赖

  const moduleDir = path.dirname(key);
  const localRequire = (spec) => {
    if (spec.startsWith('.')) {
      // 相对路径：解析到同目录（或向上）的.ets。
      // ArkTS 的 import 不带扩展名（`./TTSChunker`），这里补一次 `.ets` 再试，
      // 否则「带相对依赖的模块」（如 TTSPreloadBuffer → TTSChunker）无法被 node UT 直接加载。
      const resolved = path.resolve(moduleDir, spec);
      if (fs.existsSync(resolved)) return loadEtsModule(resolved);
      if (fs.existsSync(`${resolved}.ets`)) return loadEtsModule(`${resolved}.ets`);
      throw new Error(`[run.mjs] cannot resolve .ets import "${spec}" from ${key}`);
    }
    if (spec === 'hypium') {
      // 测试框架本体→globalThis上的兼容实现
      return { describe, it, expect, beforeAll, beforeEach };
    }
    if (spec === '@audiobook/shared-infra') {
      // HAR 包：Node UT 通过 Index.ets 复用同一套导出，编译期与运行期口径一致
      return loadEtsModule(path.join(PROJECT_ROOT, 'modules/shared-infra/Index.ets'));
    }
    if (spec === '@audiobook/playback-core') {
      return loadEtsModule(path.join(PROJECT_ROOT, 'modules/playback-core/Index.ets'));
    }
    if (spec === '@audiobook/source-core') {
      return loadEtsModule(path.join(PROJECT_ROOT, 'modules/source-core/Index.ets'));
    }
    if (spec === '@audiobook/playback-adapter') {
      return loadEtsModule(path.join(PROJECT_ROOT, 'modules/playback-adapter/Index.ets'));
    }
    if (spec === '@audiobook/reader-core') {
      return loadEtsModule(path.join(PROJECT_ROOT, 'modules/reader-core/Index.ets'));
    }
    if (spec.startsWith('@')) {
      // @ohos.* / @kit.* / @kit.*.*（点分或斜分）等OpenHarmony系统能力 → stub
      return getOhosStub(spec);
    }
    // 其余（如 node: 内置）交回真require
    return realRequire(spec);
  };

  const wrapper = vm.compileFunction(js, ['module', 'exports', 'require'], { filename: key });
  wrapper(moduleObj, moduleObj.exports, localRequire);
  return moduleObj.exports;
}

/** @ohos.* / @kit.* 系统能力stub：第1层测试不该依赖真实设备能力。 */
const ohosStubCache = new Map();
const stubLog = (spec) => function (...a) { process.stderr.write(`[hilog.stub ${spec}] ${a.join(' ')}\n`); };
function getOhosStub(spec) {
  if (ohosStubCache.has(spec)) return ohosStubCache.get(spec);
  // 递归Proxy：任意属性访问都返回"可调用+可再取属性"的对象，
  // 兼容 namespace prop（@kit.X 的 hilog）→ method（hilog.info）两级访问。
  const makeStub = (depth) => {
    const fn = stubLog(spec);
    return new Proxy(fn, {
      get(target, prop) {
        if (prop === Symbol.toPrimitive) return () => `[stub ${spec}]`;
        if (prop in target) return target[prop];
        return depth < 4 ? makeStub(depth + 1) : stubLog(`${spec}.${String(prop)}`);
      },
      construct() {
        // new stub.Xxx() — 测试里只构造不调真实方法,返回可再取属性的空实例
        return makeStub(depth + 1);
      },
      apply() {
        return makeStub(depth + 1);
      },
    });
  };
  const stub = makeStub(0);
  ohosStubCache.set(spec, stub);
  return stub;
}

// node:xxx 等，转给真require（run.mjs是ESM，用createRequire）
import { createRequire } from 'node:module';
const realRequire = createRequire(__filename);

// 全局暴露 hypium 兼容API，供 *.test.mjs 直接使用（也可显式import本文件）
globalThis.describe = describe;
globalThis.it = it;
globalThis.expect = expect;
globalThis.beforeAll = beforeAll;
globalThis.beforeEach = beforeEach;

// 供测试文件从被测模块import：把常用common模块加载并挂到全局
// （searchsort.test.mjs 通过 import { ... } from './load.mjs' 拿，这里先不管）
export { describe, it, expect, beforeAll, beforeEach, loadEtsModule, PROJECT_ROOT };

// ---------------------------------------------------------------------------
// 3. 收集 tests/node/*.test.mjs 并执行
// ---------------------------------------------------------------------------

const onlyFlag = process.argv.includes('--only');
const onlyArg = onlyFlag ? process.argv[process.argv.indexOf('--only') + 1] : null;

async function main() {
  const testDir = __dirname;
  const files = fs.readdirSync(testDir)
    .filter((f) => f.endsWith('.test.mjs'))
    .sort();
  if (files.length === 0) {
    console.error('[run.mjs] no *.test.mjs found in', testDir);
    process.exit(1);
  }

  for (const f of files) {
    await import(url.pathToFileURL(path.join(testDir, f)).href);
  }

  let passed = 0, failed = 0, skipped = 0;
  const failures = [];
  for (const suite of suites) {
    console.log(`\n=== ${suite.name} ===`);
    let beforeAllRan = false;
    for (const t of suite.tests) {
      if (t.skipped) { skipped++; console.log(`  SKIP  ${t.name}`); continue; }
      if (onlyArg && !t.name.includes(onlyArg)) { skipped++; continue; }
      try {
        if (!beforeAllRan) {
          await beforeAllSuite(suite);
          beforeAllRan = true;
        }
        await runTest(t, suite);
        passed++;
        console.log(`  PASS  ${t.name}`);
      } catch (e) {
        failed++;
        const msg = (e && e.message) ? e.message : String(e);
        failures.push({ suite: suite.name, test: t.name, msg });
        console.log(`  FAIL  ${t.name}`);
        console.log(`        ${msg.split('\n')[0]}`);
      }
    }
  }

  console.log(`\n----------------------------------------`);
  console.log(`Total: ${passed + failed + skipped}  PASS: ${passed}  FAIL: ${failed}  SKIP: ${skipped}`);

  // 可选：模块级覆盖（哪些 .ets 被测试真正加载过）。不是行覆盖，但足以发现「整块没人测」。
  if (process.argv.includes('--module-coverage')) {
    const base = path.resolve(PROJECT_ROOT, 'entry/src/main/ets');
    const all = [];
    const walk = (dir) => {
      for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
        const p = path.join(dir, ent.name);
        if (ent.isDirectory()) walk(p);
        else if (ent.name.endsWith('.ets')) all.push(path.resolve(p));
      }
    };
    walk(base);
    const loaded = new Set(Array.from(transpileCache.keys()).filter((k) => k.startsWith(base)));
    const covered = all.filter((p) => loaded.has(p));
    const uncovered = all.filter((p) => !loaded.has(p))
      .map((p) => path.relative(base, p).split(path.sep).join('/')).sort();
    const pct = all.length ? ((covered.length * 100) / all.length).toFixed(1) : '0.0';
    console.log(`Module coverage: ${covered.length}/${all.length} (${pct}%)  [loaded by node UT, not line coverage]`);
    if (uncovered.length > 0) {
      console.log(`Uncovered modules (${uncovered.length}):`);
      for (const u of uncovered) { console.log(`  ${u}`); }
    }
  }
  if (failures.length > 0) {
    console.log(`\nFailures:`);
    for (const f of failures) {
      console.log(`  [${f.suite}] ${f.test}`);
      console.log(`    ${f.msg}`);
    }
  }
  process.exit(failed > 0 ? 1 : 0);
}

main().catch((e) => {
  console.error('[run.mjs] fatal:', e);
  process.exit(2);
});
