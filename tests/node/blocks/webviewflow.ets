import { describe, it, expect } from 'hypium';
import { decideWebviewAction, shouldReleaseWebview, shouldRequestWebview,
  ENABLE_WEBVIEW_IDLE_RELEASE, WEBVIEW_IDLE_RELEASE_MS } from '../../../entry/src/main/ets/common/WebviewLifecycleFlow';

function repoRoot(): string {
  const p = require('node:path');
  const runDir = p.dirname(p.resolve(process.argv[1]));
  return p.dirname(p.dirname(runDir));
}

describe('WebviewLifecycleFlowTest', () => {
  // ---- 决策：未挂载 → mount ----
  it('decide_notAttached_mounts', 0, () => {
    expect('mount').assertEqual(decideWebviewAction(false, false, 0, 999999, 60000));
    expect('mount').assertEqual(decideWebviewAction(false, true, 3, 999999, 60000)); // 有在飞请求也要挂
  });

  // ---- 决策：已挂但桥未就绪 → none（等待，不重复挂）----
  it('decide_attachedNotReady_waits', 0, () => {
    expect('none').assertEqual(decideWebviewAction(true, false, 0, 999999, 60000));
  });

  // ---- 决策：已就绪 + 有在飞请求 → none（严禁释放）----
  it('decide_inflight_neverReleases', 0, () => {
    expect('none').assertEqual(decideWebviewAction(true, true, 1, 999999, 60000));
    expect(false).assertEqual(shouldReleaseWebview(true, 1, 999999, 60000));
  });

  // ---- 决策：空闲够久且无请求 → release ----
  it('decide_idleNoInflight_releases', 0, () => {
    expect('release').assertEqual(decideWebviewAction(true, true, 0, 60000, 60000));
    expect('release').assertEqual(decideWebviewAction(true, true, 0, 120000, 60000));
  });

  // ---- 释放阈值边界 ----
  it('shouldRelease_boundaries', 0, () => {
    expect(false).assertEqual(shouldReleaseWebview(true, 0, 59999, 60000));
    expect(true).assertEqual(shouldReleaseWebview(true, 0, 60000, 60000));
    expect(false).assertEqual(shouldReleaseWebview(false, 0, 999999, 60000));   // 未挂载无需释放
    expect(false).assertEqual(shouldReleaseWebview(true, 0, 999999, 0));        // 阈值<=0 = 关闭
    expect(false).assertEqual(shouldReleaseWebview(true, 0, 999999, -1));
  });

  // ---- 挂载请求判定 ----
  it('shouldRequestWebview_onlyWhenDetached', 0, () => {
    expect(true).assertEqual(shouldRequestWebview(false));
    expect(false).assertEqual(shouldRequestWebview(true));
  });

  // ---- 常量契约 ----
  it('constants_contract', 0, () => {
    expect(true).assertEqual(ENABLE_WEBVIEW_IDLE_RELEASE);   // 方案B默认开启
    expect(60000).assertEqual(WEBVIEW_IDLE_RELEASE_MS);      // 60s：避开"每章一次调用"的节奏
  });

  // ---- 源码防复发：引擎必须有在飞计数/懒挂载门/熔断 ----
  it('engine_hasLazyMountGuardAndBreaker', 0, () => {
    const fs = require('node:fs');
    const p = require('node:path');
    const src = fs.readFileSync(p.join(repoRoot(), 'entry', 'src', 'main', 'ets', 'common', 'BookSourceEngine.ets'), 'utf8');
    expect(true).assertEqual(src.includes('private inflight: number'));
    expect(true).assertEqual(src.includes('ensureMounted'));
    expect(true).assertEqual(src.includes('disableReleaseForever'));
    expect(true).assertEqual(src.includes('setMountHooks'));
    expect(true).assertEqual(src.includes('endRequest();'));
  });

  // ---- 源码防复发：MainPage 必须是条件渲染 + 挂载钩子接线 ----
  it('mainPage_hasNoWebView_engineIsArkTs', 0, () => {
    // 2026-11-05 L4：规则引擎迁到 ArkTS 后，MainPage 不再挂任何 WebView（render 进程消失）
    const fs = require('node:fs');
    const p = require('node:path');
    const src = fs.readFileSync(p.join(repoRoot(), 'entry', 'src', 'main', 'ets', 'pages', 'MainPage.ets'), 'utf8');
    expect(false).assertEqual(src.includes('Web({'));
    expect(false).assertEqual(src.includes('bridge.html'));
    const eng = fs.readFileSync(p.join(repoRoot(), 'entry', 'src', 'main', 'ets', 'common', 'BookSourceEngine.ets'), 'utf8');
    expect(true).assertEqual(eng.includes('USE_ARK_ENGINE'));
    expect(true).assertEqual(eng.includes('ArkBookSourceEngine'));
  });

  // ---- 源码防复发：预取仍是"5章一批"（方案B的批次边界，不能被改成逐章）----
  it('prefetchBatch_stillFiveChaptersAhead', 0, () => {
    const fs = require('node:fs');
    const p = require('node:path');
    const src = fs.readFileSync(p.join(repoRoot(), 'entry', 'src', 'main', 'ets', 'common', 'ChapterListLoader.ets'), 'utf8');
    expect(true).assertEqual(src.includes('[1, 2, 3, 4, 5, -1]'));
    expect(true).assertEqual(src.includes('[-1, -2, -3, -4, -5, 1]'));
  });
});
