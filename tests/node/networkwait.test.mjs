// 网络切换（Wi-Fi ↔ 蜂窝 / 断网）后自动续读：错误分类、退避节奏、等网编排与接线
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
const read = (rel) => fs.readFileSync(path.join(root, rel), 'utf8');

const flow = loadEtsModule(path.join(root, 'modules/playback-core/src/main/ets/OnlineTtsFlow.ets'));
const { isNetworkErrorCode, nextNetworkRetryDelayMs, NET_WAIT_MAX_MS, NET_RETRY_FIRST_MS } = flow;
const { TtsNetworkWait } = loadEtsModule(path.join(root, 'modules/playback-adapter/src/main/ets/TtsNetworkWait.ets'));

function fakeHost(state) {
  return {
    isCurrentlyListening: () => state.listening,
    getCurrentChunk: () => state.chunk,
    cancelInflight: (reason) => state.calls.push(`cancel:${reason}`),
    retryCurrentChunk: () => state.calls.push('retry'),
    onNetworkWaitGiveUp: () => state.calls.push('giveup'),
  };
}

function sleep(ms) { return new Promise((r) => setTimeout(r, ms)); }

describe('network error classification', () => {
  it('network_codes_wait_instead_of_failing', 0, () => {
    // 切网/断网/超时都只是「此刻发不出去」，不能算合成失败。
    [2300005, 2300006, 2300007, 2300028, 2300055, 2300056, -2].forEach((c) => {
      expect(isNetworkErrorCode(c)).assertTrue();
    });
    // 服务端拒绝 / 明文被拦 / 参数问题重发也没用，必须走原来的失败语义。
    [400, 401, 403, 404, 429, 500, 2300997, -8, 0].forEach((c) => {
      expect(isNetworkErrorCode(c)).assertFalse();
    });
  });

  it('retry_backoff_is_dense_then_30s', 0, () => {
    expect(nextNetworkRetryDelayMs(1)).assertEqual(2000);
    expect(nextNetworkRetryDelayMs(2) > nextNetworkRetryDelayMs(1)).assertTrue();
    expect(nextNetworkRetryDelayMs(6) > nextNetworkRetryDelayMs(5)).assertTrue();
    // 真断网时不能无限拉长：最长 30 秒一次，网络回来最多 30 秒内自动续读。
    expect(nextNetworkRetryDelayMs(7)).assertEqual(30000);
    expect(nextNetworkRetryDelayMs(99)).assertEqual(30000);
    expect(NET_RETRY_FIRST_MS < 1000).assertTrue();
    expect(NET_WAIT_MAX_MS).assertEqual(3 * 60 * 1000);
  });
});

describe('network wait orchestration', () => {
  it('non_network_error_is_not_taken_over', 0, () => {
    const state = { listening: true, chunk: 2, calls: [] };
    const w = new TtsNetworkWait(fakeHost(state));
    expect(w.enter(500)).assertFalse();
    expect(w.isWaiting()).assertFalse();
  });

  it('paused_user_never_enters_wait', 0, () => {
    const state = { listening: false, chunk: 2, calls: [] };
    const w = new TtsNetworkWait(fakeHost(state));
    expect(w.enter(2300028)).assertFalse();
    expect(w.isWaiting()).assertFalse();
  });

  it('network_failure_keeps_listening_and_waits', 0, () => {
    const state = { listening: true, chunk: 4, calls: [] };
    const w = new TtsNetworkWait(fakeHost(state));
    expect(w.enter(2300028)).assertTrue();
    expect(w.isWaiting()).assertTrue();
    // 关键：失败不等于停止朗读，事件队列里不能出现 giveup。
    expect(state.calls.includes('giveup')).assertFalse();
    w.leave();
    expect(w.isWaiting()).assertFalse();
  });

  it('network_back_cancels_inflight_and_retries_same_chunk', 0, async () => {
    const state = { listening: true, chunk: 4, calls: [] };
    const w = new TtsNetworkWait(fakeHost(state));
    w.enter(2300007);
    w.leave(); // 先清掉退避，再验证「网络回来立刻重发」这条独立路径
    w.enter(2300007);
    w.onNetworkAvailable();
    await sleep(NET_RETRY_FIRST_MS + 150);
    // 顺序很重要：先掐在途（切网后旧 socket 已死），再重发同一段。
    expect(state.calls.join(',')).assertEqual('cancel:netRetry,retry');
    expect(state.chunk).assertEqual(4); // 不跳段
    w.leave();
  });

  it('net_lost_cancels_inflight_even_without_wait', 0, () => {
    // 当前段还在下载、网络刚断：立刻掐掉，别白等 30 秒读超时。
    const state = { listening: true, chunk: 1, calls: [] };
    const w = new TtsNetworkWait(fakeHost(state));
    w.onNetworkLost();
    expect(state.calls.join(',')).assertEqual('cancel:netLost');
  });

  it('retry_is_dropped_when_user_paused_meanwhile', 0, async () => {
    const state = { listening: true, chunk: 1, calls: [] };
    const w = new TtsNetworkWait(fakeHost(state));
    w.enter(2300028);
    state.listening = false; // 等网期间用户自己点了暂停
    w.onNetworkAvailable();
    await sleep(NET_RETRY_FIRST_MS + 150);
    expect(state.calls.includes('retry')).assertFalse();
    expect(w.isWaiting()).assertFalse();
  });

  it('retry_is_dropped_when_page_flipped_meanwhile', 0, async () => {
    // 等网期间翻页了：等的是旧页那一 段，不能拿它去打断新页的朗读。
    const state = { listening: true, chunk: 1, calls: [] };
    const w = new TtsNetworkWait(fakeHost(state));
    w.enter(2300028);
    state.chunk = 0; // 翻到下一页，targetChunk 归零
    w.onNetworkAvailable();
    await sleep(NET_RETRY_FIRST_MS + 150);
    expect(state.calls.includes('retry')).assertFalse();
    expect(w.isWaiting()).assertFalse();
  });
});

describe('network wait wiring', () => {
  const manager = read('modules/playback-adapter/src/main/ets/TTSManager.ets');
  const engine = read('modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets');
  const watchdog = read('modules/playback-adapter/src/main/ets/TTSWatchdog.ets');
  const bridge = read('modules/playback-adapter/src/main/ets/TtsOnlineBridge.ets');
  const moduleJson = read('entry/src/main/module.json5');

  it('manager_routes_network_errors_before_retry_budget', 0, () => {
    const entry = manager.slice(manager.indexOf('handleSynthError(reqId: string, code: number): void {'),
      manager.indexOf('TtsNetworkWaitHost：等网期间'));
    expect(entry.includes('this.netWait.enter(code)')).assertTrue();
    // 必须先问等网，再走「重试两次后暂停」的旧预算，否则切网会被判成合成失败。
    expect(entry.indexOf('this.netWait.enter(code)') < entry.indexOf('TtsListenerBinder.handleSynthError')).assertTrue();
  });

  it('successful_start_leaves_wait', 0, () => {
    expect(manager.includes('markStart(): void { this.watchdog.markStart(); this.netWait.leave(); }')).assertTrue();
    expect(manager.includes('this.netWait.startMonitor()')).assertTrue();
    expect(manager.includes('this.netWait.stopMonitor()')).assertTrue();
  });

  it('engine_cancels_inflight_and_marks_network_error', 0, () => {
    expect(engine.includes('cancelInflight(reason: string): void')).assertTrue();
    expect(engine.includes('slot.req.destroy()')).assertTrue();
    // 主动掐断的结果必须算网络类错误，否则会被当成合成失败而暂停。
    // 2026-12-10：掐断标记提到局部变量 cancelled（要先给请求记录/端点健康看），语义不变。
    expect(engine.includes('cancelled ? CANCELLED_CODE')).assertTrue();
    expect(isNetworkErrorCode(2300007)).assertTrue();
    expect(bridge.includes('cancelInflight(reason: string)')).assertTrue();
  });

  it('watchdog_extends_without_consuming_rebuild_budget', 0, () => {
    const block = watchdog.slice(watchdog.indexOf('const extend: number = this.startExtensionMs();'),
      watchdog.indexOf('this.rebuildCount >= 1'));
    expect(block.includes('this.armStart(extend)')).assertTrue();
    expect(block.includes('this.rebuildCount++')).assertFalse();
  });

  it('network_permission_declared', 0, () => {
    expect(moduleJson.includes('ohos.permission.GET_NETWORK_INFO')).assertTrue();
  });
});

describe('waiting for network must not look like a mute engine (app_20261210.log)', () => {
  const manager = read('modules/playback-adapter/src/main/ets/TTSManager.ets');
  const watchdog = read('modules/playback-adapter/src/main/ets/TTSWatchdog.ets');

  it('watchdog_defers_while_net_wait_is_pending', () => {
    // 真机 14:37:13：退避 13 秒的空档里没有在途请求，看门狗判定「哑死」，又补打一次请求并
    // 把退避推到 21 秒。等网期间这一段只是「还没发出去」，顺延即可。
    const ext = manager.slice(manager.indexOf('private startExtensionMs(): number {'),
      manager.indexOf('static getInstance()'));
    expect(ext.includes('this.netWait.isWaiting()')).assertTrue();
    expect(ext.indexOf('this.netWait.isWaiting()') < ext.indexOf('this.online.startExtensionMs')).assertTrue();
    expect(manager.includes('new TTSWatchdog(this, (): number => this.startExtensionMs())')).assertTrue();
  });

  it('late_error_after_user_pause_is_dropped', () => {
    // 真机 14:43:22：用户已在 1.5 秒前点了暂停，旧请求的取消回调迟到，仍记了一次「重试 1/2」。
    // 不在朗读时这条与用户无关，继续走会把预算记到下一段头上。
    const entry = manager.slice(manager.indexOf('handleSynthError(reqId: string, code: number): void {'),
      manager.indexOf('TtsNetworkWaitHost：等网期间'));
    expect(entry.includes('if (!this.isListening)')).assertTrue();
    expect(entry.indexOf('if (!this.isListening)') < entry.indexOf('this.netWait.enter(code)')).assertTrue();
  });

  it('watchdog_log_does_not_blame_a_mute_engine', () => {
    // 在线通道没有本地引擎可重建，日志里写「engine is mute → recreateEngine」会误导真机排查。
    expect(watchdog.includes('engine is mute')).assertFalse();
    expect(watchdog.includes('retry current chunk')).assertTrue();
  });
});

describe('primary/backup alternation while waiting for network', () => {
  const manager = read('modules/playback-adapter/src/main/ets/TTSManager.ets');
  const engine = read('modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets');
  const bridge = read('modules/playback-adapter/src/main/ets/TtsOnlineBridge.ets');

  it('every_network_retry_flips_to_the_other_endpoint', () => {
    // 每次等网重发都换另一端：主失败→备→主→备，不等 3 次阈值慢慢切。
    // 等网重发必经 cancelInflight('netRetry') → retryCurrentChunk()，交替放在前者，不碰 TTSManager 的 800 行预算。
    const fn = bridge.slice(bridge.indexOf('cancelInflight(reason: string): void {'),
      bridge.indexOf('getConfig(): OnlineTtsConfig'));
    expect(fn.includes("reason === 'netRetry'")).assertTrue();
    expect(fn.includes("flipEndpointForRetry('netRetry')")).assertTrue();
    expect(manager.includes('this.online.cancelInflight(reason)')).assertTrue();
    expect(manager.includes('retryCurrentChunk(): void')).assertTrue();
    const flip = engine.slice(engine.indexOf('flipEndpointForRetry(reason: string): void {'),
      engine.indexOf('private delay('));
    expect(flip.includes('hasBackupUrl(this.cfg)')).assertTrue();
    expect(flip.includes('this.endpoint.flip()')).assertTrue();
  });

  it('auth_failure_flips_endpoint_but_never_retries_in_place', () => {
    // 401/403：不原地重试（重打一次还是 401），但主备各有自己的密码，换一端有可能就对。
    const fn = engine.slice(engine.indexOf('private noteEndpoint('), engine.indexOf('private delay('));
    expect(fn.includes('isAuthErrorCode(r.code)')).assertTrue();
    expect(fn.indexOf('isAuthErrorCode(r.code)') < fn.indexOf("flipEndpointForRetry('auth')")).assertTrue();
    const retry = engine.slice(engine.indexOf('private async requestWithRetry('),
      engine.indexOf('private noteEndpoint('));
    // auth 分支必须在 delay 之前就 return，不能落到「350ms 后原地再打一次」那条路上。
    expect(retry.indexOf('isAuthErrorCode(r.code)') < retry.indexOf('this.delay(RETRY_DELAY_MS)')).assertTrue();
    const authBlock = retry.slice(retry.indexOf('if (isAuthErrorCode(r.code))'),
      retry.indexOf('this.delay(RETRY_DELAY_MS)'));
    expect(authBlock.includes('return r;')).assertTrue();
  });

  it('flip_is_a_pure_immediate_switch', () => {
    // 纯逻辑契约在 blocks/failover.ets 里；这里只锁定它已被导出给引擎使用。
    expect(engine.includes('this.endpoint.flip()')).assertTrue();
  });
});
