// C1 内存告警真处置UT：缓存上限裁剪纯逻辑（CacheTrimFlow）+ 两处接线防复发源码断言。
// 为什么用纯函数测：LocalBookManager 依赖 @kit.CoreFileKit（fileIo），node 下加载不了；
// 上限判定/删哪些 key 的逻辑抽到 CacheTrimFlow 后才能在 node UT 里回归。
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
import { keysToTrim, trimPlan, CHAPTER_CACHE_MAX, INDEX_CACHE_MAX } from '../../../entry/src/main/ets/common/platform/CacheTrimFlow';

describe('CacheTrimFlowTest', () => {
  /** 模拟 Map 插入序：生成 n 个 key，旧 → 新 */
  function makeKeys(n: number): string[] {
    const keys: string[] = [];
    for (let i = 0; i < n; i++) {
      keys.push(`k${i}`);
    }
    return keys;
  }

  function countOccurrences(src: string, needle: string): number {
    return src.split(needle).length - 1;
  }

  function readSource(relativeFromRepoRoot: string): string {
    const fs = require('node:fs');
    const p = require('node:path');
    const runDir = p.dirname(p.resolve(process.argv[1])); // run.mjs 所在 = <repo>/tests/node
    const repoRoot = p.dirname(p.dirname(runDir));        // 再上两级 = <repo>
    return fs.readFileSync(p.join(repoRoot, relativeFromRepoRoot), 'utf8');
  }

  // UT1: keys 未超上限 → 不删任何 key（等于上限也不删）
  it('keysToTrim_underOrEqualLimit_returnsEmpty', 0, () => {
    const keys = makeKeys(3);
    expect(keysToTrim(keys, 40)).toEqual([]);
    expect(keysToTrim(keys, 3)).toEqual([]);      // 恰好等于上限属于"没超"
    expect(keysToTrim(makeKeys(0), 40)).toEqual([]); // 空数组不崩
  });

  // UT2: 超上限 → 只删最旧的差额部分，最新的一定保留
  it('keysToTrim_overLimit_deletesOnlyOldestSurplus', 0, () => {
    const keys = makeKeys(45);
    const doomed = keysToTrim(keys, 40);
    expect(doomed.length).assertEqual(5);         // 45-40，只删差额
    expect(doomed).toEqual(['k0', 'k1', 'k2', 'k3', 'k4']); // 最旧在前，保持插入序
    // 最新 40 个一个都不能出现在删除清单里（正在读的书在尾部）
    for (let i = 5; i < 45; i++) {
      expect(doomed.includes(`k${i}`)).assertFalse();
    }
  });

  // UT3: max<=0 / 空数组 → 不崩、返回空（坏参数宁可不省内存，也不能批量删缓存）
  it('keysToTrim_invalidMaxAndEmptyInput_areSafe', 0, () => {
    const keys = makeKeys(4);
    expect(keysToTrim(keys, 0)).toEqual([]);
    expect(keysToTrim(keys, -1)).toEqual([]);
    expect(keysToTrim([], 0)).toEqual([]);
    expect(keysToTrim([], -5)).toEqual([]);
    // 入参不能被就地改写（纯函数）
    expect(keys).toEqual(['k0', 'k1', 'k2', 'k3']);
    expect(trimPlan(keys, 0)).toEqual([]);
    expect(trimPlan(keys, -1)).toEqual([]);
    expect(trimPlan([], 5)).toEqual([]);
  });

  // UT4: 插入序保持（直接拿 Map.keys() 的顺序模拟真实调用）
  it('keysToTrim_followsMapInsertOrder_keepsNewest', 0, () => {
    const cache = new Map<string, string>();
    cache.set('bookA/1', 'a1'); // 最早读的
    cache.set('bookA/2', 'a2');
    cache.set('bookA/3', 'a3'); // 当前正在读（最后写入）
    const keys: string[] = [];
    cache.forEach((_v: string, k: string) => { keys.push(k); });

    const doomed = keysToTrim(keys, 2);
    expect(doomed).toEqual(['bookA/1']);
    // 删完后按插入序保留最新两个：当前章节 bookA/3 必须在
    const kept = trimPlan(keys, 2);
    expect(kept).toEqual(['bookA/2', 'bookA/3']);
    expect(kept.includes('bookA/3')).assertTrue();
  });

  // UT5: trimPlan 保留尾部 max 个且顺序不变；未超上限时全保留
  it('trimPlan_returnsNewestSliceInOrder', 0, () => {
    const keys = makeKeys(6);
    expect(trimPlan(keys, 4)).toEqual(['k2', 'k3', 'k4', 'k5']);
    expect(trimPlan(keys, 100)).toEqual(keys);
    // 与 keysToTrim 互补：删除数 + 保留数 = 总数
    expect(keysToTrim(keys, 4).length + trimPlan(keys, 4).length).assertEqual(keys.length);
  });

  // UT6: 默认上限常量约定（章节 40 / 目录 5）——别被随手改小把缓存收益抹平
  it('defaultCacheLimits_matchContract', 0, () => {
    expect(CHAPTER_CACHE_MAX).assertEqual(40);
    expect(INDEX_CACHE_MAX).assertEqual(5);
    expect(keysToTrim(makeKeys(41), CHAPTER_CACHE_MAX).length).assertEqual(1);
    expect(keysToTrim(makeKeys(6), INDEX_CACHE_MAX).length).assertEqual(1);
  });

  // UT7: MyAbilityStage CRITICAL 分支真去处置（防回归成"只留遗言不动手"）
  it('myAbilityStage_criticalActuallyTrimsCaches', 0, () => {
    const src = readSource('entry/src/main/ets/abilitystage/MyAbilityStage.ets');
    // 原有取证仍在：logCritical + flushNow
    expect(src.includes('logCritical')).assertTrue();
    expect(src.includes('MEMORY_LEVEL_CRITICAL')).assertTrue();
    // 2026-11-05：瘦身动作抽到 MemorySlimmer（与 AVSessionManager rss80% 共用），页面侧只调它
    const idxEvidence = src.indexOf('logCritical');
    const idxSlim = src.indexOf('slimMemory(');
    expect(idxSlim > 0).assertTrue();
    expect(idxEvidence < idxSlim).assertTrue();   // 先落证词，再动缓存
    // 最后还要再落一次盘（动作结果）
    expect(countOccurrences(src, 'flushNow()') >= 2).assertTrue();
    // 硬约束：不得在内存告警路径里 clear TTSManager（会打断播放）
    expect(src.includes('TTSManager.getInstance().clear()')).assertFalse();
  });

  it('memorySlimmer_slimsRebuildableCachesOnly', 0, () => {
    const src = readSource('modules/shared-infra/src/main/ets/MemorySlimmer.ets');
    // 2026-11-27 模块化：shared-infra 不直接依赖业务缓存，改由应用壳注入三个清理动作
    expect(src.includes('configureMemorySlimmer')).assertTrue();
    expect(src.includes('runAction(reason')).assertTrue();
    expect(src.includes('ContentCache.getInstance().clearAll()')).assertFalse();
    expect(src.includes("from './ContentCache'")).assertFalse();
    expect(src.includes("from './TTSManager'")).assertFalse();
    expect(src.includes('clearPreload')).assertTrue();
    expect(src.includes('TTSManager.getInstance().clear()')).assertFalse();
  });

  // UT8: LocalBookManager 每次 cache.set 之后都自约束上限（不是只在 trim 时收）
  it('localBookManager_enforcesLimitAfterEachSet', 0, () => {
    const src = readSource('entry/src/main/ets/common/bookshelf/LocalBookManager.ets');
    const setCount = countOccurrences(src, 'this.chapterCache.set(')
      + countOccurrences(src, 'this.indexCache.set(');
    const enforceCount = countOccurrences(src, 'this.enforceCacheLimits();');
    expect(setCount).assertEqual(enforceCount); // 每个 set 都紧跟一次自约束
    expect(setCount > 0).assertTrue();
    // 告警入口存在且走纯函数 + 默认上限常量
    expect(src.includes('trimCaches(maxChapters: number, maxIndex: number): void')).assertTrue();
    expect(src.includes("from '../platform/CacheTrimFlow'")).assertTrue();
  });
});
