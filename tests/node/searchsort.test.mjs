/**
 * tests/node/searchsort.test.mjs — SearchSort 块迁移试点
 *
 * 来源：entry/src/ohosTest/ets/test/Ability.test.ets 的 SearchSortTest describe块
 * （原文件2480-2749行，28个it，测试体逻辑零改动，仅改import来源和文件组织）。
 * 测试通过 run.mjs 挂到全局的 describe/it/expect（hypium 兼容签名），
 * 被测模块从 transpile 产物加载。
 */
import { loadEtsModule } from './run.mjs';

const m = loadEtsModule(new URL('../../entry/src/main/ets/common/SearchSort.ets', import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));
const { sortResults, getMatchType, MatchType, aggregateResults, normalizeAuthor, normalizeName } = m;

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

  // 章节数降序：同matchType，已探测章节多的在前
  it('sort_same_matchType_by_chapterCount_desc', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 500 },
      { name: '斗破苍穹', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 2000 },
      { name: '斗破苍穹', author: '', bookUrl: 'u3', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 1200 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect(2000).assertEqual(sorted[0].chapterCount);
    expect(1200).assertEqual(sorted[1].chapterCount);
    expect(500).assertEqual(sorted[2].chapterCount);
  });

  // -1（未探测/失败）沉底：即使sourceCount更高也排在已探测结果之后
  it('sort_unprobed_negOne_sinks_below_probed', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 9, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 10 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('u2').assertEqual(sorted[0].bookUrl);
    expect('u1').assertEqual(sorted[1].bookUrl);
  });

  // 三级兜底：同matchType同chapterCount(-1) → sourceCount降序
  it('sort_same_chapterCount_unprobed_by_sourceCount_desc', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 2, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 5, isLocal: false, chapterCount: -1 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect(5).assertEqual(sorted[0].sourceCount);
    expect(2).assertEqual(sorted[1].sourceCount);
  });

  // matchType 优先于 chapterCount：equal但章节少 仍排在 contains但章节多 之前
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

  // 聚合：同书名一空作者一非空作者 → 合并为一条，sourceCount累加，保留非空作者
  it('aggregate_empty_author_merges_into_named_author', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 2, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹', author: '天蚕土豆', bookUrl: 'u2', coverUrl: '', lastChapter: '第一章', sourceCount: 3, isLocal: false, chapterCount: 100 },
    ];
    const agg = aggregateResults(results);
    expect(1).assertEqual(agg.length);
    expect('天蚕土豆').assertEqual(agg[0].author);
    expect(5).assertEqual(agg[0].sourceCount);
  });

  // 聚合：同书名两个不同非空作者 → 不合并（防误伤同名异书）
  it('aggregate_two_distinct_authors_kept_separate', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '天蚕土豆', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 2, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹', author: '李四', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1 },
    ];
    const agg = aggregateResults(results);
    expect(2).assertEqual(agg.length);
    expect(2).assertEqual(agg[0].sourceCount);
    expect(1).assertEqual(agg[1].sourceCount);
  });

  // 聚合：同书同作者多条 → 合并为一条，sourceCount累加，chapterCount取最大
  it('aggregate_same_book_same_author_merges', 0, () => {
    const results = [
      { name: '斗破苍穹全集', author: '天蚕土豆', bookUrl: 'u1', coverUrl: '', lastChapter: 'a', sourceCount: 1, isLocal: false, chapterCount: -1 },
      { name: '斗破苍穹', author: '天蚕土豆', bookUrl: 'u2', coverUrl: '', lastChapter: 'b', sourceCount: 1, isLocal: false, chapterCount: 50 },
      { name: '斗破苍穹完整版', author: '天蚕土豆', bookUrl: 'u3', coverUrl: '', lastChapter: 'c', sourceCount: 1, isLocal: false, chapterCount: 30 },
    ];
    const agg = aggregateResults(results);
    expect(1).assertEqual(agg.length);
    expect(3).assertEqual(agg[0].sourceCount);
    expect(50).assertEqual(agg[0].chapterCount);
    expect('u2').assertEqual(agg[0].bookUrl);
  });
  // 防护规则(2026-09-12用户拍板)：无作者条目沉底——有作者结果永远排在无作者前面
  // 注：当前实现已实现此规则（同级matchType内沉底）
  it('sort_authored_entry_before_no_author_entry', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 2, isLocal: false, chapterCount: 100 },
      { name: '斗破苍穹', author: '天蚕土豆', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 100 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    expect('u2').assertEqual(sorted[0].bookUrl);
    expect('u1').assertEqual(sorted[1].bookUrl);
  });

  // 无作者沉底不误伤其他规则：有作者匹配度低的，仍排在无作者匹配度高的后面
  it('sort_no_author_sinks_only_within_same_matchType', 0, () => {
    const results = [
      { name: '斗破苍穹', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 100 },
      { name: '斗破苍穹外传', author: '天蚕土豆', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 100 },
    ];
    const sorted = sortResults(results, '斗破苍穹');
    // equal(无作者)仍在 contains(有作者) 之前——沉底只在同级matchType内生效
    expect('u1').assertEqual(sorted[0].bookUrl);
    expect('u2').assertEqual(sorted[1].bookUrl);
  });

  // 真实场景防护：无作者chapterCount=-1与有作者chapterCount=300混排（非同档位理想数据），
  // 无作者仍须沉底——沉底键在章节数档位判断之前生效
  it('sort_no_author_with_unchaptered_sinks_to_bottom', 0, () => {
    const results = [
      { name: '盘龙', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
      { name: '盘龙', author: '我吃西红柿', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 300, matchType: 0, probeStatus: '' },
    ];
    const sorted = sortResults(results, '盘龙');
    expect('u2').assertEqual(sorted[0].bookUrl);
    expect('u1').assertEqual(sorted[1].bookUrl);
  });

  // 真实场景防护：同书名下无作者条目并入第一个非空作者组（sourceCount累加），不再独立成组
  it('aggregate_no_author_merges_into_first_authored_group', 0, () => {
    const results = [
      { name: '盘龙', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
      { name: '盘龙', author: '', bookUrl: 'u3', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
      { name: '盘龙', author: '我吃西红柿', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 300, matchType: 0, probeStatus: '' },
    ];
    const agg = aggregateResults(results);
    // 【迁移修正】原Ability.test.ets此行写的是 expect(2)——与本用例名及后三行断言
    // （sourceCount=3/chapterCount=300/bookUrl=u2 均只在合并为1组时成立）自相矛盾，
    // 该用例在任何环境（含真机）都不可能通过，属原文件笔误（见commit 30736b4修复意图：
    // noAuthor并入第一个非空作者组→输出1组）。此处按作者意图修正为1，原文件未动。
    expect(1).assertEqual(agg.length);
    expect(3).assertEqual(agg[0].sourceCount);
    expect(300).assertEqual(agg[0].chapterCount);
    expect('u2').assertEqual(agg[0].bookUrl);
  });

  // author变体归一：前缀换行/原文/作者：前缀 三变体同书 → 聚合入口归一后合为1条
  // （日志实锤：盘龙三变体"\n我吃西红柿"/"我吃西红柿"/"作者：我吃西红柿"按author原文分组裂成3条）
  it('normalize_author_variants_merge', 0, () => {
    const results = [
      { name: '盘龙', author: '\n我吃西红柿', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
      { name: '盘龙', author: '我吃西红柿', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
      { name: '盘龙', author: '作者：我吃西红柿', bookUrl: 'u3', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
    ];
    const agg = aggregateResults(results);
    expect(1).assertEqual(agg.length);
    expect(3).assertEqual(agg[0].sourceCount);
    expect('我吃西红柿').assertEqual(agg[0].author);
  });

  // 书源把分类拼进author："米高二\n奇幻" → 换行后分类段丢弃 → "米高二"
  it('normalize_author_strips_category_suffix', 0, () => {
    expect('米高二').assertEqual(normalizeAuthor('米高二\n奇幻'));
    // 归一后的author参与聚合：同书名不再因分类后缀裂组
    const results = [
      { name: '测试书', author: '米高二', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
      { name: '测试书', author: '米高二\n奇幻', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
    ];
    const agg = aggregateResults(results);
    expect(1).assertEqual(agg.length);
    expect(2).assertEqual(agg[0].sourceCount);
    expect('米高二').assertEqual(agg[0].author);
  });

  // 边界：空author/纯空白author归一为空字符串；全角冒号"作者:"前缀同样剥离
  it('normalize_author_edge_cases', 0, () => {
    expect('').assertEqual(normalizeAuthor(''));
    expect('').assertEqual(normalizeAuthor(' \u00A0\uFEFF'));
    expect('我吃西红柿').assertEqual(normalizeAuthor('作者:我吃西红柿'));
    expect('我吃西红柿').assertEqual(normalizeAuthor('\u3000作者： 我吃西红柿'));
  });

  // 私用区字符剥离：书源图标字体隐形前缀U+E604（不可见、非空白、非换行）不再导致author裂组
  // （日志实锤：盘龙author="\uE604我吃西红柿"与"我吃西红柿"裂成两条）
  it('normalize_author_strips_pua_char', 0, () => {
    expect('我吃西红柿').assertEqual(normalizeAuthor('\uE604我吃西红柿'));
    const results = [
      { name: '盘龙', author: '\uE604我吃西红柿', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
      { name: '盘龙', author: '我吃西红柿', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
    ];
    const agg = aggregateResults(results);
    expect(1).assertEqual(agg.length);
    expect(2).assertEqual(agg[0].sourceCount);
    expect('我吃西红柿').assertEqual(agg[0].author);
  });

  // name书单坨清洗（日志实锤2026-10-09：源站搜索结果页解析错误把整页列表文本塞进name：
  // "\n盘龙\n盘龙学院\n再世盘龙…"）。父裁决：含≥2个内部换行判定为书单坨→取第一个非空段；
  // 该段为纯符号则返回''让聚合降级（无法恢复真实书名）
  it('clean_name_rejects_book_list_blob', 0, () => {
    expect('盘龙').assertEqual(normalizeName('\n盘龙\n盘龙学院\n再世盘龙'));
    expect('盘龙').assertEqual(normalizeName('\u3000\n\n盘龙\n盘龙学院'));
    // 第一段纯符号 → 返回''
    expect('').assertEqual(normalizeName('···\n盘龙\n盘龙学院'));
    // 聚合入口接入：书单坨name取首段后与正常'盘龙'归为同组
    const results = [
      { name: '\n盘龙\n盘龙学院\n再世盘龙', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
      { name: '盘龙', author: '我吃西红柿', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: 300, matchType: 0, probeStatus: '' },
    ];
    const agg = aggregateResults(results);
    expect(1).assertEqual(agg.length);
    expect('盘龙').assertEqual(agg[0].name);
  });

  // name序列化事故清洗（日志实锤2026-10-11：JS对象数组直接toString：
  // name="[object Object],[object Object],..."）。真实书名无法恢复→整个name置空，
  // 聚合分组时降级（不与正常书名误合并）
  it('clean_name_rejects_object_object', 0, () => {
    expect('').assertEqual(normalizeName('[object Object]'));
    expect('').assertEqual(normalizeName('[object Object],[object Object],[object Object]'));
    // 聚合入口接入：置空name独立成组，不与'盘龙'合并
    const results = [
      { name: '[object Object],[object Object]', author: '', bookUrl: 'u1', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
      { name: '盘龙', author: '', bookUrl: 'u2', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1, matchType: 0, probeStatus: '' },
    ];
    const agg = aggregateResults(results);
    expect(2).assertEqual(agg.length);
  });

  // 正常name原样保留：无换行/无[object Object]/仅首尾空白 → 不受清洗影响
  it('clean_name_normal_kept', 0, () => {
    expect('盘龙').assertEqual(normalizeName('盘龙'));
    expect('斗破苍穹').assertEqual(normalizeName(' 斗破苍穹 '));
    expect('斗破苍穹').assertEqual(normalizeName('斗破苍穹\uFEFF'));
  });

});
