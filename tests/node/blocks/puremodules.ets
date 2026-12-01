// puremodules block — 此前 node 层完全没加载过的纯逻辑模块（模块覆盖基线补洞）
//   LazyArray         ：ArkUI 数据源契约（注册/去重/注销/重置通知）
//   LocalBookImport   ：URI → 书名（百分号解码、扩展名剥离）
//   SourceSort        ：书源排序（稳定性 + 不改入参）
import { describe, it, expect } from 'hypium';
import { LazyArray } from '../../../entry/src/main/ets/common/ui/LazyArray';
import { extractBookNameFromUri } from '../../../modules/source-core/src/main/ets/LocalBookImport';
import { sortByRespondTime, sortByWeightAndTime } from '../../../modules/source-core/src/main/ets/SourceSort';
import { BookSource } from '../../../modules/source-core/src/main/ets/BookSourceTypes';

describe('LazyArrayTest', () => {
  it('lazy_initialCountAndData', 0, () => {
    const ds = new LazyArray<string>(['a', 'b', 'c']);
    expect(3).assertEqual(ds.totalCount());
    expect('b').assertEqual(ds.getData(1));
  });

  it('lazy_resetReplacesAllAndNotifiesEveryListenerOnce', 0, () => {
    const ds = new LazyArray<string>(['a']);
    let first = 0;
    let second = 0;
    const l1 = { onDataReloaded: (): void => { first++; } };
    const l2 = { onDataReloaded: (): void => { second++; } };
    ds.registerDataChangeListener(l1);
    ds.registerDataChangeListener(l2);
    ds.reset(['x', 'y']);
    expect(2).assertEqual(ds.totalCount());
    expect('y').assertEqual(ds.getData(1));
    expect(1).assertEqual(first);
    expect(1).assertEqual(second);
  });

  it('lazy_duplicateRegisterIgnored', 0, () => {
    const ds = new LazyArray<number>();
    let calls = 0;
    const l = { onDataReloaded: (): void => { calls++; } };
    ds.registerDataChangeListener(l);
    ds.registerDataChangeListener(l);
    ds.reset([1]);
    expect(1).assertEqual(calls);   // 注册两次仍只通知一次
  });

  it('lazy_unregisterStopsNotifications', 0, () => {
    const ds = new LazyArray<number>();
    let calls = 0;
    const l = { onDataReloaded: (): void => { calls++; } };
    ds.registerDataChangeListener(l);
    ds.unregisterDataChangeListener(l);
    ds.reset([1, 2]);
    expect(0).assertEqual(calls);
  });

  it('lazy_emptyArrayIsSafe', 0, () => {
    const ds = new LazyArray<string>();
    expect(0).assertEqual(ds.totalCount());
    ds.reset([]);
    expect(0).assertEqual(ds.totalCount());
  });
});

describe('LocalBookImportTest', () => {
  it('bookName_decodesPercentEncoding', 0, () => {
    expect('我的 书名').assertEqual(extractBookNameFromUri('file:///docs/%E6%88%91%E7%9A%84%20%E4%B9%A6%E5%90%8D.txt'));
  });

  it('bookName_stripsTxtCaseInsensitive', 0, () => {
    expect('斗破').assertEqual(extractBookNameFromUri('content://x/斗破.TXT'));
    expect('斗破').assertEqual(extractBookNameFromUri('content://x/斗破.txt'));
  });

  it('bookName_keepsOtherExtensions', 0, () => {
    expect('书名.epub').assertEqual(extractBookNameFromUri('content://x/书名.epub'));
  });

  it('bookName_emptyInputFallsBack', 0, () => {
    expect('未知').assertEqual(extractBookNameFromUri(''));
  });

  it('bookName_trailingSlashFallsBackToLastSegment', 0, () => {
    expect('').assertEqual(extractBookNameFromUri('content://x/'));
  });
});

function src(url: string, weight: number, respondTime: number): BookSource {
  return {
    name: url, url: url, code: url, enabled: true, available: true,
    lastCheckTime: 0, respondTime: respondTime, weight: weight,
  };
}

describe('SourceSortPropertyTest', () => {
  it('sortRespond_ascendingAndStable', 0, () => {
    const input = [src('a', 1, 300), src('b', 1, 100), src('c', 1, 100), src('d', 1, 200)];
    const out = sortByRespondTime(input);
    expect('b c d a').assertEqual(out.map((s: BookSource): string => s.url).join(' '));
    expect('a b c d').assertEqual(input.map((s: BookSource): string => s.url).join(' ')); // 不改入参
  });

  it('sortWeight_descThenRespondAsc', 0, () => {
    const input = [src('low', 1, 10), src('highSlow', 9, 500), src('highFast', 9, 100)];
    const out = sortByWeightAndTime(input);
    expect('highFast highSlow low').assertEqual(out.map((s: BookSource): string => s.url).join(' '));
  });

  it('sort_emptyIsSafe', 0, () => {
    expect(0).assertEqual(sortByRespondTime([]).length);
    expect(0).assertEqual(sortByWeightAndTime([]).length);
  });

  it('PROP_sort_isPermutationAndOrdered', 0, () => {
    // 30 个随机源：输出必须是输入的一个排列，且相邻对满足 weight 降序 / 同 weight 时 respondTime 升序
    let seed = 20261125;
    const rnd = (n: number): number => {
      seed = (seed * 16807) % 2147483647;
      return seed % n;
    };
    const input: BookSource[] = [];
    for (let i = 0; i < 30; i++) { input.push(src('s' + i, rnd(5), rnd(1000))); }
    const out = sortByWeightAndTime(input);
    expect(JSON.stringify(input.map((s: BookSource): string => s.url).sort()))
      .assertEqual(JSON.stringify(out.map((s: BookSource): string => s.url).sort()));
    for (let i = 1; i < out.length; i++) {
      const a = out[i - 1];
      const b = out[i];
      expect(true).assertTrue(a.weight > b.weight || (a.weight === b.weight && a.respondTime <= b.respondTime));
    }
  });
});
