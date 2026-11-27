// switchsplit SwitchSourceFlow — 选项构建 / 任务记录变换 / 回放计划（纯函数，先红后绿）
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(here, '..', '..');
const FLOW = path.join(ROOT, 'modules/source-core/src/main/ets/SwitchSourceFlow.ets');

/** 模块缺失时返回 null：让断言普通 FAIL，而不是 import 期 fatal */
function loadFlow() {
  if (!fs.existsSync(FLOW)) return null;
  return loadEtsModule(FLOW);
}

function findByUrl(options, url) {
  for (const o of options) {
    if (o.url === url) return o;
  }
  return null;
}

describe('SwitchSourceFlow', () => {
  it('switchsplit_buildOptions_currentThenAssociatedThenEnabled', 0, () => {
    const m = loadFlow();
    expect(m !== null).assertTrue();
    const lookup = (url) => {
      if (url === 's-a') return { url: 's-a', name: '源A' };
      if (url === 's-b') return { url: 's-b', name: '源B' };
      return null; // s-missing 在引擎里查不到
    };
    const enabled = [
      { url: 's-a', name: '源A' },
      { url: 's-b', name: '源B' },
      { url: 's-c', name: '源C' },
    ];
    const options = m.buildSourceOptions('s-a', ['s-a', 's-b', 's-missing'], enabled, lookup);

    // 当前源 + 已关联 + 其余启用源（缺失源被跳过）
    expect(options.length).assertEqual(3);
    const current = findByUrl(options, 's-a');
    expect(current.isCurrent).assertTrue();
    expect(current.isAssociated).assertTrue();
    expect(current.status).assertEqual('');
    const associated = findByUrl(options, 's-b');
    expect(associated.isCurrent).assertFalse();
    expect(associated.isAssociated).assertTrue();
    const fresh = findByUrl(options, 's-c');
    expect(fresh.isAssociated).assertFalse();
    expect(fresh.status).assertEqual('刷新中');
    expect(fresh.chapterCount).assertEqual(-1);
    expect(fresh.lastChapter).assertEqual('');
    expect(findByUrl(options, 's-missing')).assertNull();
  });

  it('switchsplit_upsertTaskSource_replacesByUrlAndKeepsOthers', 0, () => {
    const m = loadFlow();
    expect(m !== null).assertTrue();
    const x1 = { url: 'x', name: 'X', bookUrl: 'bu-x', chapterCount: 1, lastChapter: 'c1' };
    const y1 = { url: 'y', name: 'Y', bookUrl: 'bu-y', chapterCount: 2, lastChapter: 'c2' };
    let list = m.upsertTaskSource([], x1);
    list = m.upsertTaskSource(list, y1);
    const x2 = { url: 'x', name: 'X', bookUrl: 'bu-x', chapterCount: 9, lastChapter: 'c9' };
    list = m.upsertTaskSource(list, x2);

    // 现有实现语义：同 url 先过滤再 push → 被更新的条目移到末尾，其余保序，不产生重复
    expect(list.length).assertEqual(2);
    expect(list[0].url).assertEqual('y');
    expect(list[1].url).assertEqual('x');
    expect(list[1].chapterCount).assertEqual(9);
    expect(list[1].lastChapter).assertEqual('c9');
  });

  it('switchsplit_appendTaskMiss_dedupsByUrl', 0, () => {
    const m = loadFlow();
    expect(m !== null).assertTrue();
    let missed = m.appendTaskMiss([], 'a');
    missed = m.appendTaskMiss(missed, 'b');
    missed = m.appendTaskMiss(missed, 'b');
    missed = m.appendTaskMiss(missed, 'a');
    expect(missed.length).assertEqual(2);
    expect(missed[0]).assertEqual('a');
    expect(missed[1]).assertEqual('b');
  });

  it('switchsplit_planTaskReplay_doneFillsAllEnabledAsMiss', 0, () => {
    const m = loadFlow();
    expect(m !== null).assertTrue();
    const record = {
      status: 'done',
      sources: [{ url: 's-a', name: 'A', bookUrl: 'bu-a', chapterCount: 7, lastChapter: '末章' }],
      missedUrls: ['s-b'],
    };
    const item = { activeSourceUrl: 's-a', sourceUrls: ['s-a'], enabledUrls: ['s-a', 's-b', 's-c'] };
    const plan = m.planTaskReplay(record, item);

    expect(plan.updates.length).assertEqual(1);
    expect(plan.updates[0].url).assertEqual('s-a');
    expect(plan.updates[0].bookUrl).assertEqual('bu-a');
    expect(plan.updates[0].chapterCount).assertEqual(7);
    expect(plan.updates[0].isAssociated).assertTrue();
    // 终态：所有启用源里没命中都算 miss（含之后才启用的源）
    expect(plan.misses).toEqual(['s-b', 's-c']);
  });

  it('switchsplit_planTaskReplay_runningOnlyReplaysKnownMisses', 0, () => {
    const m = loadFlow();
    expect(m !== null).assertTrue();
    const record = {
      status: 'running',
      sources: [{ url: 's-a', name: 'A', bookUrl: 'bu-a', chapterCount: 7, lastChapter: '末章' }],
      missedUrls: ['s-b'],
    };
    const item = { activeSourceUrl: 's-a', sourceUrls: [], enabledUrls: ['s-a', 's-b', 's-c'] };
    const plan = m.planTaskReplay(record, item);

    expect(plan.updates.length).assertEqual(1);
    expect(plan.updates[0].isAssociated).assertTrue(); // activeSourceUrl 命中即关联
    // 进行中：只回放已确认 miss，pending 源留给广播
    expect(plan.misses).toEqual(['s-b']);
  });

  it('switchsplit_taskPersistCadence_autoEveryHitRefreshEveryTen', 0, () => {
    const m = loadFlow();
    expect(m !== null).assertTrue();
    // 首跑（auto）：每源命中即落盘，miss 也即时落盘
    expect(m.shouldPersistTaskHit('auto', 1)).assertTrue();
    expect(m.shouldPersistTaskHit('auto', 3)).assertTrue();
    expect(m.shouldPersistTaskMiss('auto')).assertTrue();
    // 手动刷新（refresh）：每累计 10 条 hit 落一次，miss 不即时落盘
    expect(m.shouldPersistTaskHit('refresh', 5)).assertFalse();
    expect(m.shouldPersistTaskHit('refresh', 9)).assertFalse();
    expect(m.shouldPersistTaskHit('refresh', 10)).assertTrue();
    expect(m.shouldPersistTaskHit('refresh', 20)).assertTrue();
    expect(m.shouldPersistTaskMiss('refresh')).assertFalse();
  });
});
