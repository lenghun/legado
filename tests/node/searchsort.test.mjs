/**
 * tests/node/searchsort.test.mjs — SearchSort 块（v2.3.1 搜书管线精简版）
 *
 * v2.3.1 变更（_briefs/6_searchflow.md）：
 * - 删聚合链（aggregateResults/normalizeAuthor/normalizeName），相关用例删除
 * - 排序只留两级：matchType升序 → sourceCount降序（chapterCount/作者不再参与）
 * - makeSearchKey 键规则：书名trim + '\u0001' + 作者trim，小写；不剥后缀不归一
 * 测试通过 run.mjs 挂到全局的 describe/it/expect（hypium 兼容签名），
 * 被测模块从 transpile 产物加载。
 */
import { loadEtsModule } from './run.mjs';

const m = loadEtsModule(new URL('../../entry/src/main/ets/common/SearchSort.ets', import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));
const { sortResults, getMatchType, MatchType, makeSearchKey } = m;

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

  // 排序：equal 优先于 tags 优先于 contains，同级按 sourceCount 降序
  it('sort_equal_before_tags_before_contains', 0, () => {
    const results = [
      { name: '斗破苍穹全集', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 5, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹 外传', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 3, isLocal: false, chapterCount: -1 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('斗破苍穹').assertEqual(sorted[0].name);
    expect('斗破苍穹 外传').assertEqual(sorted[1].name);
    expect('斗破苍穹全集').assertEqual(sorted[2].name);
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
  it('sort_same_matchType_chapterCount_ignored', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 500 },
      { name: '斗破苍穹', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 2000 },
      { name: '斗破苍穹', author: '', bookUrl: 'u3', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 1200 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('u1').assertEqual(sorted[0].bookUrl);
    expect('u2').assertEqual(sorted[1].bookUrl);
    expect('u3').assertEqual(sorted[2].bookUrl);
  });

  // v2.3.1：-1（未探测）不再沉底——sourceCount 9 的未探测条目排在 sourceCount 1 的已探测条目之前
  it('sort_unprobed_negOne_not_sunk', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 9, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 10 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('u1').assertEqual(sorted[0].bookUrl);
    expect('u2').assertEqual(sorted[1].bookUrl);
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
  it('sort_author_and_chapterCount_not_sort_keys', 0, () => {
    const results = [
      { name: '盘龙', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
      { name: '盘龙', author: '我吃西红柿', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 300, matchType: 0, probeStatus: '' },
    ];
    const sorted = sortResults(results, '盘龙');
    expect('u1').assertEqual(sorted[0].bookUrl);
    expect('u2').assertEqual(sorted[1].bookUrl);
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

});
