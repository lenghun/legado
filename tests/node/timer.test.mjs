import { loadEtsModule } from './run.mjs';

const timerModule = loadEtsModule(new URL('../../entry/src/main/ets/common/TimerRegistry.ets', import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));
const { TimerRegistry } = timerModule;

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

describe('TimerRegistryTest', () => {
  it('after_fires_once_and_clears_key', async () => {
    const timers = new TimerRegistry();
    let hits = 0;
    timers.after('once', 5, () => { hits++; });
    expect(timers.has('once')).assertTrue();
    await sleep(20);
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
    await sleep(50);
    expect(0).assertEqual(first);
    expect(1).assertEqual(second);
  });

  it('every_fires_repeatedly_until_cancel', async () => {
    const timers = new TimerRegistry();
    let ticks = 0;
    timers.every('tick', 5, () => { ticks++; });
    await sleep(24);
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
