#!/usr/bin/env node
/**
 * free-search.mjs — 用 DSH 桌面版同一套「免费搜索引擎」做检索（无 key、无 API 额度）。
 *
 * 为什么有它：本机 T3/ACP 会话的 web_search 走的是 DeepSeek 付费搜索端点（欠费即 402），
 * 而 DSH 桌面 profile 里装了 dsh-search-boost，它的 free 层是 Bing / DuckDuckGo / Yahoo /
 * Exa-free 四个**无 key** 引擎并行。这里直接复用那份实现，不复制代码、不新增依赖。
 *
 * 用法：
 *   node tools/free-search.mjs "HarmonyOS ArkTS 状态机"
 *   node tools/free-search.mjs "query" --n 8 --json
 *   node tools/free-search.mjs "query" --engine exa-free,bing
 *
 * 本机实测（2026-11-25）：**exa-free 可用**；bing 返回无关结果（HTML 结构已变/被降级），
 * ddg 解析不到结果锚点且退出时会触发 libuv 断言，yahoo HTTP 500。因此默认只跑 exa-free，
 * 其它引擎需要显式 --engine 才启用（它们可能已随上游站点改版失效）。
 *
 * 依赖：本机安装过 dsh-search-boost（DSH desktop profile）。可用 DSH_SEARCH_BOOST_DIR 指定路径。
 * 退出码：0 = 有结果；2 = 找不到 boost 包；3 = 所有引擎都没返回。
 */

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

function resolveBoostDir() {
  const candidates = [];
  if (process.env.DSH_SEARCH_BOOST_DIR) candidates.push(process.env.DSH_SEARCH_BOOST_DIR);
  const home = process.env.DSH_HOME || path.join(os.homedir(), '.dsh');
  candidates.push(path.join(home, 'profiles', 'desktop', 'node_modules', 'dsh-search-boost'));
  candidates.push(path.join(home, 'profiles', 'web', 'node_modules', 'dsh-search-boost'));
  candidates.push(path.join(process.cwd(), 'node_modules', 'dsh-search-boost'));
  for (const c of candidates) {
    if (fs.existsSync(path.join(c, 'lib', 'engines.js'))) return c;
  }
  return null;
}

function parseArgs(argv) {
  const out = { query: '', n: 5, json: false, engines: null };
  const rest = [];
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--json') out.json = true;
    else if (a === '--n') out.n = Math.max(1, Math.min(20, Number(argv[++i]) || 5));
    else if (a === '--engine') out.engines = String(argv[++i] || '').split(',').filter(Boolean);
    else rest.push(a);
  }
  out.query = rest.join(' ').trim();
  return out;
}

const args = parseArgs(process.argv.slice(2));
if (!args.query) {
  console.error('用法: node tools/free-search.mjs "查询词" [--n 5] [--json] [--engine bing,ddg]');
  process.exit(2);
}

const boostDir = resolveBoostDir();
if (!boostDir) {
  console.error('[free-search] 找不到 dsh-search-boost（试过 DSH_SEARCH_BOOST_DIR / ~/.dsh/profiles/{desktop,web}）。');
  console.error('[free-search] 这是 DSH desktop 的插件；未安装时请改用 web_fetch 直取已知 URL。');
  process.exit(2);
}

const enginesMod = await import(pathToFileURL(path.join(boostDir, 'lib', 'engines.js')).href);
const registry = enginesMod.engineRegistry(enginesMod.loadKeys());
const wanted = args.engines || ['exa-free'];
const picked = wanted.filter((name) => registry[name] && registry[name].available());

if (picked.length === 0) {
  console.error('[free-search] 没有可用引擎：' + wanted.join(', '));
  process.exit(3);
}

const settled = await Promise.allSettled(picked.map(async (name) => {
  try {
    const hits = await registry[name].search(args.query, args.n, { signal: AbortSignal.timeout(20000) });
    return { engine: name, hits: Array.isArray(hits) ? hits : [] };
  } catch (e) {
    const err = e instanceof Error ? e : new Error(String(e));
    err.engine = name;
    throw err;
  }
}));

const merged = new Map();
const engineHits = {};
for (const r of settled) {
  if (r.status !== 'fulfilled') {
    engineHits[r.reason?.engine || 'unknown'] = r.reason?.message || 'failed';
    continue;
  }
  const { engine, hits } = r.value;
  engineHits[engine] = hits.length;
  for (const h of hits) {
    const url = String(h.url || '').trim();
    if (!url) continue;
    const prev = merged.get(url);
    if (prev) {
      prev.engines.push(engine);
      if (!prev.snippet && h.snippet) prev.snippet = h.snippet;
    } else {
      merged.set(url, {
        title: String(h.title || url).trim(),
        url,
        snippet: String(h.snippet || '').replace(/\s+/g, ' ').trim(),
        engines: [engine],
      });
    }
  }
}

const results = Array.from(merged.values())
  .sort((a, b) => b.engines.length - a.engines.length)
  .slice(0, args.n);

if (args.json) {
  console.log(JSON.stringify({ query: args.query, engines: engineHits, results }, null, 2));
} else {
  console.log(`# ${args.query}`);
  console.log(`# engines: ${Object.entries(engineHits).map(([k, v]) => `${k}=${v}`).join(' ')}`);
  results.forEach((r, i) => {
    console.log(`\n${i + 1}. ${r.title}`);
    console.log(`   ${r.url}`);
    console.log(`   [${r.engines.join('+')}] ${r.snippet.slice(0, 200)}`);
  });
}

process.exitCode = results.length > 0 ? 0 : 3;
