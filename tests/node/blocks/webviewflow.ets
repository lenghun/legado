import { describe, it, expect } from 'hypium';

function repoRoot(): string {
  const p = require('node:path');
  const runDir = p.dirname(p.resolve(process.argv[1]));
  return p.dirname(p.dirname(runDir));
}

describe('NoWebViewArchitectureTest', () => {
  // ---- 决策：未挂载 → mount ----
  it('mainPage_hasNoWebView_engineIsArkTs', 0, () => {
    // 2026-11-05 L4：规则引擎迁到 ArkTS 后，MainPage 不再挂任何 WebView（render 进程消失）
    const fs = require('node:fs');
    const p = require('node:path');
    const src = fs.readFileSync(p.join(repoRoot(), 'entry', 'src', 'main', 'ets', 'pages', 'MainPage.ets'), 'utf8');
    expect(false).assertEqual(src.includes('Web({'));
    expect(false).assertEqual(src.includes('bridge.html'));
    const eng = fs.readFileSync(p.join(repoRoot(), 'entry', 'src', 'main', 'ets', 'common', 'source', 'BookSourceEngine.ets'), 'utf8');
    expect(true).assertEqual(eng.includes('ArkBookSourceEngine'));
    expect(false).assertEqual(eng.includes('WebviewController'));
    expect(true).assertEqual(eng.includes('ArkBookSourceEngine'));
  });

  // ---- 源码防复发：预取仍是"5章一批"（方案B的批次边界，不能被改成逐章）----
  it('prefetchBatch_stillFiveChaptersAhead', 0, () => {
    const fs = require('node:fs');
    const p = require('node:path');
    const src = fs.readFileSync(p.join(repoRoot(), 'entry', 'src', 'main', 'ets', 'common', 'reader', 'ChapterListLoader.ets'), 'utf8');
    expect(true).assertEqual(src.includes('[1, 2, 3, 4, 5, -1]'));
    expect(true).assertEqual(src.includes('[-1, -2, -3, -4, -5, 1]'));
  });
});
