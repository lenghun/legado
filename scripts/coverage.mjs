#!/usr/bin/env node
/**
 * coverage.mjs — 用 V8 覆盖率给 node UT 里的 .ets 源码算「字节覆盖率」。
 *
 * 为什么不用 c8/nyc：本项目 UT 走自研 loadEtsModule，不是 node:test；V8 的
 * NODE_V8_COVERAGE 是唯一不需要改测试运行器的采集方式。字节覆盖率不等于行覆盖率，
 * 但足以定位「哪些文件几乎没被测到」，作为基线比拍脑袋定阈值可靠。
 *
 * 用法：
 *   node scripts/coverage.mjs                 # 打印报告
 *   node scripts/coverage.mjs --min 60        # 低于 60% 退出 1
 *   node scripts/coverage.mjs --top 30        # 看未覆盖最多的 30 个文件
 */
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..');

function arg(name, fallback) {
  const i = process.argv.indexOf(name);
  return i >= 0 && process.argv[i + 1] ? Number(process.argv[i + 1]) : fallback;
}

const min = arg('--min', 0);
const top = arg('--top', 20);
const outDir = fs.mkdtempSync(path.join(os.tmpdir(), 'read-listen-cov-'));

const run = spawnSync(process.execPath, [path.join(root, 'tests/node/run.mjs')], {
  cwd: root,
  env: { ...process.env, NODE_V8_COVERAGE: outDir },
  stdio: 'inherit',
});
if (run.status !== 0) {
  console.error('[coverage] UT 未通过，覆盖率无意义');
  process.exit(run.status ?? 1);
}

/** 合并同一 URL 的多个 coverage 进程，按字节区间去重 */
const files = new Map();
for (const name of fs.readdirSync(outDir)) {
  if (!name.endsWith('.json')) continue;
  const data = JSON.parse(fs.readFileSync(path.join(outDir, name), 'utf8'));
  for (const script of data.result ?? []) {
    if (!script.url.startsWith('file://') || !script.url.endsWith('.ets')) continue;
    const file = fileURLToPath(script.url);
    const total = fs.statSync(file).size;
    const ranges = [];
    for (const fn of script.functions ?? []) {
      for (const r of fn.ranges ?? []) {
        if (r.count > 0) ranges.push([r.startOffset, Math.min(r.endOffset, total)]);
      }
    }
    ranges.sort((a, b) => a[0] - b[0]);
    let covered = 0;
    let end = -1;
    for (const [s, e] of ranges) {
      const start = Math.max(s, end);
      if (e > start) { covered += e - start; end = e; }
    }
    const prev = files.get(file) ?? { total, covered: 0 };
    files.set(file, { total, covered: Math.max(prev.covered, covered) });
  }
}

const rows = [...files.entries()]
  .map(([file, v]) => ({ file: path.relative(root, file), total: v.total, covered: v.covered,
    pct: v.total === 0 ? 100 : (v.covered / v.total) * 100 }))
  .sort((a, b) => a.pct - b.pct);

const sumTotal = rows.reduce((s, r) => s + r.total, 0);
const sumCovered = rows.reduce((s, r) => s + r.covered, 0);
const overall = sumTotal === 0 ? 0 : (sumCovered / sumTotal) * 100;

console.log(`\n[coverage] 文件 ${rows.length} 个，字节覆盖率 ${overall.toFixed(1)}%（${sumCovered}/${sumTotal}）`);
console.log('[coverage] 覆盖最低的文件：');
for (const r of rows.slice(0, top)) {
  console.log(`  ${r.pct.toFixed(1).padStart(6)}%  ${String(r.total).padStart(7)}B  ${r.file}`);
}

fs.rmSync(outDir, { recursive: true, force: true });
if (min > 0 && overall < min) {
  console.error(`[coverage] FAIL: ${overall.toFixed(1)}% < ${min}%`);
  process.exit(1);
}
