import { describe, it, expect } from 'hypium';
import { isLegacyPrefKey, pickLegacyPrefKeys, keepBookSourceKeys, shouldRotateLog,
  MAX_SOURCES_PER_BOOK, keepaliveHalfPeriod, shouldReleaseBackgroundTask, KEEPALIVE_TONE_HZ,
  BG_RELEASE_IDLE_MS } from '../../../modules/shared-infra/src/main/ets/MaintenanceFlow';

describe('MaintenanceFlowTest', () => {
  it('isLegacyPrefKey_prefixKeys_true', 0, () => {
    expect(true).assertEqual(isLegacyPrefKey('search_cache_盘龙'));
    expect(true).assertEqual(isLegacyPrefKey('switch_source_cache_盘龙\u0001我吃西红柿'));
  });

  it('isLegacyPrefKey_exactIndexKey_true', 0, () => {
    expect(true).assertEqual(isLegacyPrefKey('search_cache_index'));
  });

  it('isLegacyPrefKey_currentKeys_false', 0, () => {
    expect(false).assertEqual(isLegacyPrefKey('bookshelf'));
    expect(false).assertEqual(isLegacyPrefKey('tts_speed'));
    expect(false).assertEqual(isLegacyPrefKey('reader_font_size'));
    // 只有前缀完全匹配才算遗留：`search_cache` 本身不是我们认识的键
    expect(false).assertEqual(isLegacyPrefKey('search_cache'));
    expect(false).assertEqual(isLegacyPrefKey('my_search_cache_x'));
  });

  it('pickLegacyPrefKeys_mixed_returnsOnlyLegacy', 0, () => {
    const keys: string[] = ['bookshelf', 'search_cache_盘龙', 'tts_speed', 'switch_source_cache_x', 'search_cache_index'];
    const doomed = pickLegacyPrefKeys(keys);
    expect(3).assertEqual(doomed.length);
    expect('search_cache_盘龙').assertEqual(doomed[0]);
    expect('switch_source_cache_x').assertEqual(doomed[1]);
    expect('search_cache_index').assertEqual(doomed[2]);
  });

  it('pickLegacyPrefKeys_cleanStore_returnsEmpty', 0, () => {
    expect(0).assertEqual(pickLegacyPrefKeys(['bookshelf', 'tts_speed']).length);
    expect(0).assertEqual(pickLegacyPrefKeys([]).length);
  });

  it('keepBookSourceKeys_activeFirst_thenMostRecent', 0, () => {
    const urls: string[] = ['s1', 's2', 's3', 's4', 's5', 's6'];
    const kept = keepBookSourceKeys(urls, 's2', 4);
    expect(4).assertEqual(kept.length);
    expect('s2').assertEqual(kept[0]);   // 活跃源永远第一
    expect('s6').assertEqual(kept[1]);   // 其后按最近加入倒序
    expect('s5').assertEqual(kept[2]);
    expect('s4').assertEqual(kept[3]);
  });

  it('keepBookSourceKeys_activeNotInList_keepsMostRecent', 0, () => {
    const urls: string[] = ['a', 'b', 'c'];
    const kept = keepBookSourceKeys(urls, 'zzz', 2);
    expect(2).assertEqual(kept.length);
    expect('c').assertEqual(kept[0]);
    expect('b').assertEqual(kept[1]);
  });

  it('keepBookSourceKeys_underLimit_keepsAllWithoutDup', 0, () => {
    const urls: string[] = ['a', 'b'];
    const kept = keepBookSourceKeys(urls, 'a', 4);
    expect(2).assertEqual(kept.length);
    expect('a').assertEqual(kept[0]);
    expect('b').assertEqual(kept[1]);
  });

  it('keepBookSourceKeys_zeroOrNegative_returnsEmpty', 0, () => {
    expect(0).assertEqual(keepBookSourceKeys(['a', 'b'], 'a', 0).length);
    expect(0).assertEqual(keepBookSourceKeys(['a', 'b'], 'a', -1).length);
  });

  it('keepBookSourceKeys_emptyList_returnsEmpty', 0, () => {
    expect(0).assertEqual(keepBookSourceKeys([], 'a', 4).length);
  });

  it('maxSourcesPerBook_isFifty', 0, () => {
    // 2026-11-07：4 → 50（用户反馈"几十个书源莫名其妙消失"；4 会把命中几十个的书记成一两个）
    expect(50).assertEqual(MAX_SOURCES_PER_BOOK);
  });

  it('shouldRotateLog_boundaries', 0, () => {
    expect(false).assertEqual(shouldRotateLog(0, 100));
    expect(false).assertEqual(shouldRotateLog(99, 100));
    expect(true).assertEqual(shouldRotateLog(100, 100));  // 恰好等于上限也滚，避免继续追加
    expect(true).assertEqual(shouldRotateLog(101, 100));
    expect(false).assertEqual(shouldRotateLog(1000, 0));  // 上限<=0 视为不启用
  });

  it('keepaliveHalfPeriod_44100_40hz_is551', 0, () => {
    // 44100/40/2 = 551.25 → 551 样本半周期（旧实现写死 400 → 实际 110.25Hz）
    expect(551).assertEqual(keepaliveHalfPeriod(44100, 40));
  });

  it('keepaliveHalfPeriod_otherRates_scale', 0, () => {
    expect(200).assertEqual(keepaliveHalfPeriod(16000, 40));   // 16000/40/2 = 200
    expect(551).assertEqual(keepaliveHalfPeriod(44100, KEEPALIVE_TONE_HZ));
  });

  it('keepaliveHalfPeriod_invalidInputs_fallbackOne', 0, () => {
    expect(1).assertEqual(keepaliveHalfPeriod(0, 40));
    expect(1).assertEqual(keepaliveHalfPeriod(44100, 0));
    expect(1).assertEqual(keepaliveHalfPeriod(-1, -1));
  });

  it('shouldReleaseBackgroundTask_thresholdBoundary', 0, () => {
    expect(false).assertEqual(shouldReleaseBackgroundTask(0, 600000));
    expect(false).assertEqual(shouldReleaseBackgroundTask(599999, 600000));
    expect(true).assertEqual(shouldReleaseBackgroundTask(600000, 600000));
    expect(true).assertEqual(shouldReleaseBackgroundTask(900000, 600000));
  });

  it('shouldReleaseBackgroundTask_invalidThreshold_false', 0, () => {
    expect(false).assertEqual(shouldReleaseBackgroundTask(999999, 0));
    expect(false).assertEqual(shouldReleaseBackgroundTask(999999, -1));
  });

  it('bgReleaseIdle_isTenMinutes', 0, () => {
    expect(600000).assertEqual(BG_RELEASE_IDLE_MS);
  });
});
