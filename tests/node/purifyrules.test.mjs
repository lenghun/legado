// 可编辑净化规则：归一化/校验/宽容解析/增删去重/两种模式的行内命中
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const rulesMod = loadEtsModule(
  path.join(here, '..', '..', 'modules/source-core/src/main/ets/PurifyRules.ets'));
const {
  RULE_MODE_LINE, RULE_MODE_FRAGMENT, RULE_MAX_CHARS, RULE_MAX_COUNT,
  normalizeRuleText, isValidRuleText, parseRules, serializeRules,
  addRule, removeRuleAt, findRuleIndex, matchLineRule, applyFragmentRules,
  parseTextList, serializeTextList, isTextDisabled, disableRule, enableRule, buildRuleView,
} = rulesMod;

const purifier = loadEtsModule(
  path.join(here, '..', '..', 'modules/source-core/src/main/ets/ContentPurifier.ets'));
const { purifyChapterText, isAdLine, builtinStrongRules } = purifier;

function rule(text, mode) {
  return { text: text, mode: mode };
}

describe('purify rule normalization', () => {
  it('collapses_whitespace_and_zero_width', 0, () => {
    expect(normalizeRuleText('  天才\u3000一秒\u200b记住  ')).assertEqual('天才 一秒记住');
    expect(normalizeRuleText('\n\t')).assertEqual('');
    expect(normalizeRuleText('')).assertEqual('');
  });

  it('validates_length_and_word_presence', 0, () => {
    expect(isValidRuleText('请记住本站')).assertTrue();
    expect(isValidRuleText('www.abc.com')).assertTrue();
    expect(isValidRuleText('')).assertFalse();
    expect(isValidRuleText('   ')).assertFalse();
    expect(isValidRuleText('。，！')).assertFalse(); // 纯标点不是规则
    expect(isValidRuleText('字'.repeat(RULE_MAX_CHARS))).assertTrue();
    expect(isValidRuleText('字'.repeat(RULE_MAX_CHARS + 1))).assertFalse();
  });
});

describe('purify rule persistence format', () => {
  it('parses_typed_array', 0, () => {
    const raw = serializeRules([rule('天才一秒记住', RULE_MODE_LINE), rule('abc.com', RULE_MODE_FRAGMENT)]);
    const back = parseRules(raw);
    expect(back.length).assertEqual(2);
    expect(back[0].text).assertEqual('天才一秒记住');
    expect(back[0].mode).assertEqual(RULE_MODE_LINE);
    expect(back[1].mode).assertEqual(RULE_MODE_FRAGMENT);
  });

  it('accepts_legacy_string_array', 0, () => {
    const back = parseRules('["本站首发","请记住本站"]');
    expect(back.length).assertEqual(2);
    expect(back[0].mode).assertEqual(RULE_MODE_LINE); // 旧格式默认整段丢弃
  });

  it('tolerates_bad_rows_and_bad_json', 0, () => {
    expect(parseRules('').length).assertEqual(0);
    expect(parseRules('not json').length).assertEqual(0);
    expect(parseRules('{"a":1}').length).assertEqual(0);
    const mixed = parseRules('[{"text":"有效规则"},{"nope":1},{"text":""},{"text":"   "}]');
    expect(mixed.length).assertEqual(1);
    expect(mixed[0].mode).assertEqual(RULE_MODE_LINE); // 缺 mode 落默认
  });

  it('drops_duplicates_on_parse', 0, () => {
    const back = parseRules('[{"text":"aa","mode":"line"},{"text":"AA","mode":"fragment"}]');
    expect(back.length).assertEqual(1);
    expect(back[0].mode).assertEqual(RULE_MODE_LINE); // 先到先得，不因大小写重复
  });
});

describe('purify rule editing', () => {
  it('adds_new_rule_to_front', 0, () => {
    const base = [rule('旧规则', RULE_MODE_LINE)];
    const next = addRule(base, '新规则', RULE_MODE_FRAGMENT);
    expect(next.length).assertEqual(2);
    expect(next[0].text).assertEqual('新规则');
    expect(next[0].mode).assertEqual(RULE_MODE_FRAGMENT);
    expect(base.length).assertEqual(1); // 旧数组不能被改（UI 靠引用变化重渲染）
  });

  it('same_text_updates_mode_instead_of_duplicating', 0, () => {
    const base = addRule([], 'www.abc.com', RULE_MODE_LINE);
    const next = addRule(base, 'WWW.ABC.COM', RULE_MODE_FRAGMENT);
    expect(next.length).assertEqual(1);
    expect(next[0].mode).assertEqual(RULE_MODE_FRAGMENT);
    expect(findRuleIndex(next, '  www.abc.com ')).assertEqual(0);
  });

  it('rejects_invalid_rule_without_touching_list', 0, () => {
    const base = [rule('有效规则', RULE_MODE_LINE)];
    expect(addRule(base, '  ', RULE_MODE_LINE) === base).assertTrue();
    expect(addRule(base, '字'.repeat(RULE_MAX_CHARS + 1), RULE_MODE_LINE) === base).assertTrue();
  });

  it('caps_rule_count', 0, () => {
    let list = [];
    for (let i = 0; i < RULE_MAX_COUNT + 5; i++) { list = addRule(list, `规则${i}`, RULE_MODE_LINE); }
    expect(list.length).assertEqual(RULE_MAX_COUNT);
    expect(list[0].text).assertEqual('规则304'); // 后加的置顶
    expect(list[RULE_MAX_COUNT - 1].text).assertEqual('规则5'); // 最早那 5 条被挤出尾部
    expect(findRuleIndex(list, '规则4')).assertEqual(-1);
  });

  it('removes_by_index', 0, () => {
    const base = [rule('一', RULE_MODE_LINE), rule('二', RULE_MODE_LINE), rule('三', RULE_MODE_LINE)];
    const next = removeRuleAt(base, 1);
    expect(next.length).assertEqual(2);
    expect(next[1].text).assertEqual('三');
    expect(removeRuleAt(base, 9) === base).assertTrue();
  });
});

describe('purify rule matching', () => {
  it('line_rule_matches_ignoring_indent', 0, () => {
    const rules = [rule('看最新章节就来本站', RULE_MODE_LINE)];
    expect(matchLineRule(rules, '　　看最新章节就来本站')).assertEqual('看最新章节就来本站');
    expect(matchLineRule(rules, '本章没有任何推广')).assertEqual('');
  });

  it('line_rule_ignores_fragment_mode', 0, () => {
    const rules = [rule('看最新章节', RULE_MODE_FRAGMENT)];
    expect(matchLineRule(rules, '看最新章节就来本站')).assertEqual('');
  });

  it('fragment_rule_strips_all_occurrences', 0, () => {
    const rules = [rule('（本站首发）', RULE_MODE_FRAGMENT)];
    expect(applyFragmentRules(rules, '　　他笑了（本站首发）一声（本站首发）。'))
      .assertEqual('　　他笑了一声。');
    expect(applyFragmentRules(rules, '他笑了。')).assertEqual('他笑了。');
  });

  it('fragment_rule_is_case_insensitive', 0, () => {
    const rules = [rule('www.ABC.com', RULE_MODE_FRAGMENT)];
    expect(applyFragmentRules(rules, '访问 www.abc.com 或 WWW.ABC.COM 都行')).assertEqual('访问  或  都行');
  });
});

describe('purify chapter with user rules', () => {
  it('empty_rules_keep_default_behaviour', 0, () => {
    const src = '　　他推开门，走了进去。\n　　屋里没人。';
    expect(purifyChapterText(src, '', [])).assertEqual(src);
  });

  it('line_rule_drops_the_whole_paragraph', 0, () => {
    const src = '　　他推开门，走了进去。\n　　本章未完，请点击下一页继续阅读精彩内容。\n　　屋里没人。';
    const out = purifyChapterText(src, '', [rule('请点击下一页继续阅读精彩内容', RULE_MODE_LINE)]);
    expect(out).assertEqual('　　他推开门，走了进去。\n　　屋里没人。');
  });

  it('fragment_rule_keeps_the_rest_of_the_sentence', 0, () => {
    const src = '　　他推开门，走了进去。（未完待续）';
    const out = purifyChapterText(src, '', [rule('（未完待续）', RULE_MODE_FRAGMENT)]);
    expect(out).assertEqual('　　他推开门，走了进去。');
  });

  it('fragment_rule_does_not_touch_other_lines', 0, () => {
    const src = '　　第一段有标记X。\n　　第二段没有。';
    const out = purifyChapterText(src, '', [rule('标记X', RULE_MODE_FRAGMENT)]);
    expect(out).assertEqual('　　第一段有。\n　　第二段没有。');
  });

  it('user_rule_beats_builtin_heuristics', 0, () => {
    // 这句话内置规则不会删（有句末标点、够长），只能靠用户规则
    const line = '他喜欢阅读。顺便说一句，这个站还不错。';
    expect(isAdLine(line)).assertFalse();
    expect(isAdLine(line, [rule('顺便说一句，这个站还不错', RULE_MODE_LINE)])).assertTrue();
  });

  it('typing_watermark_line_is_dropped', 0, () => {
    // 盗版 TXT 的抓取水印，带句末标点、够长，只能靠内置强推广词整行丢
    expect(isAdLine('正在手打中，请稍等片刻，内容更新后，请重新刷新页面。')).assertTrue();
    const src = '　　他推开门，走了进去。\n正在手打中，请稍等片刻，内容更新后，请重新刷新页面。\n　　屋里没人。';
    const out = purifyChapterText(src, '');
    expect(out.includes('正在手打')).assertFalse();
    expect(out.includes('他推开门')).assertTrue();
  });
});

// 内置强推广词（ContentPurifier.AD_STRONG）作为默认规则直接出现在列表里，可逐条关闭
describe('builtin rules in list', () => {
  it('builtin_rules_are_line_mode', 0, () => {
    const builtin = builtinStrongRules();
    expect(builtin.length > 30).assertTrue();
    expect(builtin[0].mode).assertEqual(RULE_MODE_LINE);
    expect(builtin.filter((r) => r.text === '笔趣阁').length).assertEqual(1);
  });

  it('view_puts_user_rules_first_and_marks_builtin', 0, () => {
    const view = buildRuleView(builtinStrongRules(), [rule('我的规则', RULE_MODE_FRAGMENT)], []);
    expect(view[0].text).assertEqual('我的规则');
    expect(view[0].builtin === true).assertFalse();
    expect(view[0].mode).assertEqual(RULE_MODE_FRAGMENT);
    expect(view.filter((r) => r.builtin === true).length > 30).assertTrue();
  });

  it('view_hides_builtin_shadowed_by_user_rule', 0, () => {
    const view = buildRuleView(builtinStrongRules(), [rule('笔趣阁', RULE_MODE_FRAGMENT)], []);
    const same = view.filter((r) => r.text === '笔趣阁');
    expect(same.length).assertEqual(1);
    expect(same[0].builtin === true).assertFalse(); // 只留用户那条，不重复展示
  });

  it('disabled_builtin_is_marked_and_skipped', 0, () => {
    const off = disableRule([], '笔趣阁');
    const row = buildRuleView(builtinStrongRules(), [], off).filter((r) => r.text === '笔趣阁')[0];
    expect(row.builtin).assertEqual(true);
    expect(row.disabled).assertEqual(true); // 词还在列表里，只是标「已关闭」
    expect(isAdLine('笔趣阁最快更新')).assertTrue();
    expect(isAdLine('笔趣阁最快更新', [], off)).assertFalse(); // 关掉后不再整行删
    expect(isAdLine('天才一秒记住本站地址', [], off)).assertTrue(); // 其他内置词不受影响
  });

  it('enable_removes_from_disabled_list', 0, () => {
    const off = disableRule([], '笔趣阁');
    expect(isTextDisabled(off, '笔趣阁')).assertTrue();
    expect(isTextDisabled(enableRule(off, '笔趣阁'), '笔趣阁')).assertFalse();
    expect(enableRule([], '笔趣阁').length).assertEqual(0); // 没关过就原样返回
  });

  it('disabled_list_is_case_insensitive_and_deduped', 0, () => {
    let off = disableRule([], 'WWW.ABC.com');
    off = disableRule(off, 'www.abc.com');
    expect(off.length).assertEqual(1);
    expect(isTextDisabled(off, 'www.ABC.COM')).assertTrue();
  });

  it('parses_disabled_list_tolerantly', 0, () => {
    const back = parseTextList(serializeTextList(['笔趣阁', '  一秒记住 ']));
    expect(back.length).assertEqual(2);
    expect(back[1]).assertEqual('一秒记住');
    expect(parseTextList('bad json').length).assertEqual(0);
    expect(parseTextList('["笔趣阁","笔趣阁",{"x":1}]').length).assertEqual(1);
  });

  it('serialize_does_not_persist_view_flags', 0, () => {
    const raw = serializeRules([{ text: 'a', mode: RULE_MODE_LINE, builtin: true, disabled: true }]);
    expect(raw.includes('builtin')).assertFalse();
    expect(raw.includes('disabled')).assertFalse();
  });
});
