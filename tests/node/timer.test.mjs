import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const timerModule = loadEtsModule(fileURLToPath(new URL('../../modules/shared-infra/src/main/ets/TimerRegistry.ets', import.meta.url)));
const { TimerRegistry } = timerModule;

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// 负载高时 5ms 定时器可能被推迟到几十毫秒后；用「等到条件成立（上限 500ms）」代替固定 sleep，
// 断言的是行为，不是调度精度（固定 sleep 曾是并发 UT 的随机红灯来源）。
const waitFor = async (cond) => {
  const deadline = Date.now() + 500;
  while (!cond() && Date.now() < deadline) {
    await sleep(5);
  }
};

describe('TimerRegistryTest', () => {
  it('after_fires_once_and_clears_key', async () => {
    const timers = new TimerRegistry();
    let hits = 0;
    timers.after('once', 5, () => { hits++; });
    expect(timers.has('once')).assertTrue();
    await waitFor(() => hits >= 1);
    await sleep(20); // 再留一拍，确认没有被重复触发
    expect(1).assertEqual(hits);
    expect(timers.has('once')).assertFalse();
    timers.cancelAll();
  });

  it('rearm_same_key_cancels_previous_timeout', async () => {
    const timers = new TimerRegistry();
    let first = 0;
    let second = 0;
    timers.after('dup', 30, () => { first++; });
    timers.after('dup', 5, () => { second++; });
    await waitFor(() => second >= 1);
    await sleep(50);
    expect(0).assertEqual(first);
    expect(1).assertEqual(second);
  });

  it('every_fires_repeatedly_until_cancel', async () => {
    const timers = new TimerRegistry();
    let ticks = 0;
    timers.every('tick', 5, () => { ticks++; });
    await waitFor(() => ticks >= 2);
    timers.cancel('tick');
    const snapshot = ticks;
    expect(snapshot >= 2).assertTrue();
    await sleep(20);
    expect(snapshot).assertEqual(ticks);
  });

  it('cancelAll_stops_mixed_timers', async () => {
    const timers = new TimerRegistry();
    let timeoutHits = 0;
    let intervalHits = 0;
    timers.after('timeout', 10, () => { timeoutHits++; });
    timers.every('interval', 5, () => { intervalHits++; });
    timers.cancelAll();
    await sleep(30);
    expect(0).assertEqual(timeoutHits);
    expect(0).assertEqual(intervalHits);
    expect(timers.has('timeout')).assertFalse();
    expect(timers.has('interval')).assertFalse();
  });
});
