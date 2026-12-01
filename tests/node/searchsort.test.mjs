/**
 * tests/node/searchsort.test.mjs — SearchSort 块（v2.3.1 搜书管线精简版）
 *
 * v2.3.1 变更（_briefs/6_searchflow.md）：
 * - 删聚合链（aggregateResults/normalizeAuthor/normalizeName），相关用例删除
 * - 排序：书名完全匹配优先 → chapterCount 降序 → 末章序号降序 → sourceCount 降序；作者不参与
 * - makeSearchKey 键规则：书名trim + '\u0001' + 作者trim，小写；不剥后缀不归一
 * 测试通过 run.mjs 挂到全局的 describe/it/expect（hypium 兼容签名），
 * 被测模块从 transpile 产物加载。
 */
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const m = loadEtsModule(fileURLToPath(new URL('../../modules/source-core/src/main/ets/SearchSort.ets', import.meta.url)));
const { sortResults, getMatchType, MatchType, makeSearchKey, isSearchNameUsable, normalizeSearchAuthor } = m;
const searchStore = loadEtsModule(fileURLToPath(new URL('../../entry/src/main/ets/common/search/SearchResultStore.ets', import.meta.url)));
const { shouldCacheSearch } = searchStore;

describe('SearchSortTest', () => {
  // 匹配等级判定
  it('matchType_equal_exact_match', 0, () => {
    expect(MatchType.EQUAL).assertEqual(getMatchType('斗破苍穹', '斗破苍穹'));
  });

  it('matchType_equal_trims_whitespace', 0, () => {
    expect(MatchType.EQUAL).assertEqual(getMatchType(' 斗破苍穹 ', '斗破苍穹'));
  });

  it('matchType_tags_standalone_token', 0, () => {
    // "斗破苍穹" 作为独立词（空格分隔）
    expect(MatchType.TAGS).assertEqual(getMatchType('斗破苍穹 全集', '斗破苍穹'));
  });

  it('matchType_tags_punctuation_boundary', 0, () => {
    expect(MatchType.TAGS).assertEqual(getMatchType('斗破苍穹·外传', '斗破苍穹'));
  });

  it('matchType_contains_prefix_not_tags', 0, () => {
    // 关键词是书名前缀但非独立词 → contains，不是 tags
    // ponytail: 这是 tags vs contains 的核心区别，防"斗破苍穹全集"误判为 tags
    expect(MatchType.CONTAINS).assertEqual(getMatchType('斗破苍穹全集', '斗破苍穹'));
  });

  it('matchType_contains_substring', 0, () => {
    expect(MatchType.CONTAINS).assertEqual(getMatchType('我的斗破苍穹日记', '斗破苍穹'));
  });

  it('matchType_other_no_keyword', 0, () => {
    expect(MatchType.OTHER).assertEqual(getMatchType('凡人修仙', '斗破苍穹'));
  });

  it('matchType_other_empty_keyword', 0, () => {
    expect(MatchType.OTHER).assertEqual(getMatchType('斗破苍穹', ''));
  });

  it('matchType_tags_english_token', 0, () => {
    expect(MatchType.TAGS).assertEqual(getMatchType('Harry Potter', 'Harry'));
  });

  // 2026-11-08 新排序：只有"完全同名"置顶，其余一律按书源数降序（TAGS/CONTAINS 不再特权）
  it('sort_exact_name_first_then_by_sourceCount', 0, () => {
    const results = [
      { name: '斗破苍穹全集', author: '', bookUrl: 'u3', coverUrl: '', lastChapter: '', sourceCount: 5, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹 外传', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 3, isLocal: false, chapterCount: -1 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('斗破苍穹').assertEqual(sorted[0].name);      // 完全同名 → 第 1，即使只有 1 个源
    expect('斗破苍穹全集').assertEqual(sorted[1].name);   // 其余按源数：5 > 3
    expect('斗破苍穹 外传').assertEqual(sorted[2].name);
  });

  it('sort_contains_not_privileged_over_sourceCount', 0, () => {
    // CONTAINS（1 源）不得压过 OTHER（9 源）——旧逻辑会把它排前面
    const results = [
      { name: '我的斗破苍穹日记', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1 },
      { name: '诸天万界', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 9, isLocal: false, chapterCount: -1 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('诸天万界').assertEqual(sorted[0].name);
    expect('我的斗破苍穹日记').assertEqual(sorted[1].name);
  });

  it('sort_local_books_excluded_from_ranking', 0, () => {
    // 本地书不参与排名：恒后置且保序（即便名字完全一致、源数更高也不抢位）
    const results = [
      { name: '斗破苍穹', author: '本地', bookUrl: 'local1', coverUrl: '', lastChapter: '', sourceCount: 99, isLocal: true, chapterCount: -1 },
      { name: '斗破苍穹', author: '网文', bookUrl: 'net1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹', author: '本地2', bookUrl: 'local2', coverUrl: '', lastChapter: '', sourceCount: 88, isLocal: true, chapterCount: -1 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('net1').assertEqual(sorted[0].bookUrl);   // 网络结果先
    expect('local1').assertEqual(sorted[1].bookUrl); // 两条本地书保持入参顺序
    expect('local2').assertEqual(sorted[2].bookUrl);
  });

  it('sort_same_matchType_by_sourceCount_desc', 0, () => {
    const results = [
      { name: '斗破苍穷', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 2, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穷', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 5, isLocal: false, chapterCount: -1 },
    ];
    const sorted = sortResults(results, '斗破苍穷');
    expect(5).assertEqual(sorted[0].sourceCount);
    expect(2).assertEqual(sorted[1].sourceCount);
  });

  it('sort_does_not_mutate_input', 0, () => {
    const results = [
      { name: 'B', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1 },
      { name: 'A', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1 },
    ];
    const sorted = sortResults(results, 'A');
    // 入参顺序不变
    expect('B').assertEqual(results[0].name);
    expect('A').assertEqual(sorted[0].name);
  });

  // v2.3.1：chapterCount 不再参与排序（探测已删）——同matchType同sourceCount，章节数差异不影响顺序（稳定排序保持入参序）
  // 2026-11-19（B 方案）：chapterCount 参与排序，章节多的在前
  it('sort_chapterCount_desc_is_primary_after_exact_match', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 500 },
      { name: '斗破苍穹', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 2000 },
      { name: '斗破苍穹', author: '', bookUrl: 'u3', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 1200 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('u2').assertEqual(sorted[0].bookUrl);
    expect('u3').assertEqual(sorted[1].bookUrl);
    expect('u1').assertEqual(sorted[2].bookUrl);
  });

  // 2026-11-19（B 方案）：已探测到章节数的排在未探测(-1)之前
  it('sort_probed_chapters_before_unprobed', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 9, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 10 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('u2').assertEqual(sorted[0].bookUrl);
    expect('u1').assertEqual(sorted[1].bookUrl);
  });

  // 同matchType（均-1）→ sourceCount降序
  it('sort_same_chapterCount_unprobed_by_sourceCount_desc', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 2, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 5, isLocal: false, chapterCount: -1 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect(5).assertEqual(sorted[0].sourceCount);
    expect(2).assertEqual(sorted[1].sourceCount);
  });

  // matchType 优先：equal但章节少 仍排在 contains但章节多 之前（chapterCount非排序键）
  it('sort_matchType_beats_chapterCount', 0, () => {
    const results = [
      { name: '斗破苍穹 外传', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 9000 },
      { name: '斗破苍穹', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 5 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('u2').assertEqual(sorted[0].bookUrl);
    expect('u1').assertEqual(sorted[1].bookUrl);
  });

  // 章节数相同 → sourceCount降序兜底
  it('sort_same_chapterCount_by_sourceCount_desc', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 800 },
      { name: '斗破苍穹', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 4, isLocal: false, chapterCount: 800 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('u2').assertEqual(sorted[0].bookUrl);
    expect('u1').assertEqual(sorted[1].bookUrl);
  });

  // v2.3.1：作者不再参与排序——无作者沉底规则已删，同级matchType内sourceCount决定
  it('sort_author_does_not_affect_order_sourceCount_decides', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 2, isLocal: false, chapterCount: 100 },
      { name: '斗破苍穹', author: '天蚕土豆', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 100 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    // 无作者但sourceCount高 → 在前（旧"无作者沉底"规则已删）
    expect('u1').assertEqual(sorted[0].bookUrl);
    expect('u2').assertEqual(sorted[1].bookUrl);
  });

  // matchType 优先于作者：equal(无作者) 仍在 contains(有作者) 之前
  it('sort_matchType_beats_author', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 100 },
      { name: '斗破苍穹外传', author: '天蚕土豆', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 100 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('u1').assertEqual(sorted[0].bookUrl);
    expect('u2').assertEqual(sorted[1].bookUrl);
  });

  // v2.3.1：作者与章节数均非排序键——同matchType同sourceCount保持入参顺序
  // 2026-11-19（B 方案）：作者仍不是排序键，但章节数是
  it('sort_author_not_key_but_chapterCount_is', 0, () => {
    const results = [
      { name: '盘龙', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
      { name: '盘龙', author: '我吃西红柿', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 300, matchType: 0, probeStatus: '' },
    ];
    const sorted = sortResults(results, '盘龙');
    expect('u2').assertEqual(sorted[0].bookUrl);
    expect('u1').assertEqual(sorted[1].bookUrl);
  });

  // v2.3.1 makeSearchKey 新键规则：书名trim+作者trim+小写，不剥后缀
  it('makeSearchKey_suffix_not_stripped', 0, () => {
    const key = makeSearchKey('斗破苍穹全集', '天蚕土豆');
    expect('斗破苍穹全集\u0001天蚕土豆').assertEqual(key);
  });

  it('makeSearchKey_trims_and_lowercases', 0, () => {
    const key = makeSearchKey(' Book ', ' Author ');
    expect('book\u0001author').assertEqual(key);
  });

  // author变体不再归一："作者："前缀保留在键里（旧normalizeAuthor已删）
  it('makeSearchKey_author_variant_not_normalized', 0, () => {
    const key1 = makeSearchKey('盘龙', '作者：我吃西红柿');
    const key2 = makeSearchKey('盘龙', '我吃西红柿');
    expect(false).assertEqual(key1 === key2);
  });

  it('makeSearchKey_empty_inputs', 0, () => {
    const key = makeSearchKey('', '');
    expect('\u0001').assertEqual(key);
  });

  it('searchName_usable_onlyRequiresName', 0, () => {
    expect(true).assertEqual(isSearchNameUsable('斗破苍穹'));
    expect(false).assertEqual(isSearchNameUsable(''));
    expect(false).assertEqual(isSearchNameUsable('   '));
  });

  it('normalizeSearchAuthor_trims_andDefaultsEmpty', 0, () => {
    expect('天蚕土豆').assertEqual(normalizeSearchAuthor(' 天蚕土豆 '));
    expect('').assertEqual(normalizeSearchAuthor(''));
    expect('').assertEqual(normalizeSearchAuthor(undefined));
  });


  // 2026-11-19 (B 方案)：排序优先"章节更全/更新"，源数退居兜底
  it('sort_prefers_more_chapters_over_more_sources', 0, () => {
    const a = { name: 'A', author: 'x', bookUrl: 'a', coverUrl: '', lastChapter: '第 10 章', sourceCount: 9, isLocal: false, chapterCount: 100 };
    const b = { name: 'B', author: 'x', bookUrl: 'b', coverUrl: '', lastChapter: '第 500 章', sourceCount: 1, isLocal: false, chapterCount: 800 };
    const out = sortResults([a, b], 'kw');
    expect('B').assertEqual(out[0].name);
  });

  it('sort_uses_last_chapter_number_when_counts_unknown', 0, () => {
    const a = { name: 'A', author: 'x', bookUrl: 'a', coverUrl: '', lastChapter: '第 12 章 起步', sourceCount: 9, isLocal: false, chapterCount: -1 };
    const b = { name: 'B', author: 'x', bookUrl: 'b', coverUrl: '', lastChapter: '第 320 章 大结局', sourceCount: 1, isLocal: false, chapterCount: -1 };
    const out = sortResults([a, b], 'kw');
    expect('B').assertEqual(out[0].name);
  });

  it('sort_exact_name_still_wins_over_chapters', 0, () => {
    const exact = { name: '斗破苍穹', author: 'x', bookUrl: 'a', coverUrl: '', lastChapter: '第 1 章', sourceCount: 1, isLocal: false, chapterCount: 1 };
    const other = { name: '斗破苍穹外传', author: 'x', bookUrl: 'b', coverUrl: '', lastChapter: '第 900 章', sourceCount: 30, isLocal: false, chapterCount: 900 };
    const out = sortResults([other, exact], '斗破苍穹');
    expect('斗破苍穹').assertEqual(out[0].name);
  });

  // 缓存决策：部分源网络失败时，空的“无结果”不能锁死 1 天
  it('cache_skip_when_all_sources_failed', 0, () => {
    expect(false).assertEqual(shouldCacheSearch(10, 10, 0));
  });

  it('cache_write_nonempty_even_if_some_sources_failed', 0, () => {
    expect(true).assertEqual(shouldCacheSearch(10, 8, 2));
  });

  it('cache_skip_empty_when_some_sources_failed', 0, () => {
    expect(false).assertEqual(shouldCacheSearch(10, 8, 0));
  });

  it('cache_write_empty_when_all_sources_succeeded', 0, () => {
    expect(true).assertEqual(shouldCacheSearch(10, 0, 0));
  });

  it('cache_skip_zero_sources', 0, () => {
    expect(false).assertEqual(shouldCacheSearch(0, 0, 0));
  });

});
