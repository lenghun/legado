// 正文净化契约：网址行/站点推广行整行丢，正文行只抹网址片段，缩进与正常段落必须原样保留
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const mod = loadEtsModule(
  path.join(here, '..', '..', 'modules/source-core/src/main/ets/ContentPurifier.ets'));
const { purifyChapterText, isAdLine, containsUrl, stripUrls } = mod;

describe('content purifier url detection', () => {
  it('detects_protocol_www_and_bare_domain', 0, () => {
    expect(containsUrl('看 https://a.cn/x 就知道')).assertTrue();
    expect(containsUrl('看 www.abc.com 就知道')).assertTrue();
    expect(containsUrl('m.biquge.com 最快更新')).assertTrue();
    expect(containsUrl('abc123.top/read')).assertTrue();
  });

  it('ignores_plain_text_and_abbreviations', 0, () => {
    // 不能把英文缩写、章节名、普通标点当成域名
    expect(containsUrl('第一章 初见')).assertFalse();
    expect(containsUrl('Dr. Smith arrived.')).assertFalse();
    expect(containsUrl('他叹了口气，说道。')).assertFalse();
    expect(containsUrl('')).assertFalse();
  });
});

describe('content purifier ad lines', () => {
  it('drops_url_only_and_url_dominant_lines', 0, () => {
    expect(isAdLine('请记住本站域名：www.abc.com')).assertTrue();
    expect(isAdLine('手机版阅读网址：m.abc.com')).assertTrue();
    expect(isAdLine('https://abc.com/1.html')).assertTrue();
    expect(isAdLine('去 www.abc.com 看最新章节')).assertTrue(); // 去网址后不剩正文
  });

  it('keeps_narration_that_merely_mentions_a_url', 0, () => {
    expect(isAdLine('他打开浏览器输入 www.abc.com 之后按下了回车。')).assertFalse();
  });

  it('drops_strong_site_words', 0, () => {
    expect(isAdLine('天才一秒记住本站地址')).assertTrue();
    expect(isAdLine('（本章未完，请点击下一页）')).assertTrue();
    expect(isAdLine('笔趣阁最快更新')).assertTrue();
    expect(isAdLine('更多精彩小说，尽在番茄小说')).assertTrue();
  });

  it('weak_word_needs_short_line_without_sentence_end', 0, () => {
    expect(isAdLine('本站首发')).assertTrue(); // 短行 + 弱词 + 无句末标点
    expect(isAdLine('求收藏求推荐')).assertTrue();
    // 正常叙述即使含弱词也不能删
    expect(isAdLine('他喜欢阅读。')).assertFalse();
    expect(isAdLine('这本书的广告打得很响。')).assertFalse();
    expect(isAdLine('他打开了小说，看了很久。')).assertFalse();
  });
});

describe('content purifier text', () => {
  it('keeps_clean_chapter_byte_identical', 0, () => {
    // 最关键的一条：干净的章节必须原样输出，缩进（段落判定的依据）一个字都不能动
    const src = '　　第一段正文，写得很长，足够长到不像广告。\n　　第二段正文，同样有正常的句末标点。';
    expect(purifyChapterText(src, '第一章 初见')).assertEqual(src);
  });

  it('removes_promo_lines_between_paragraphs', 0, () => {
    const src = [
      '　　他推开门，走了进去。',
      '请记住本站域名：www.abc.com',
      '　　屋里没人。',
      '天才一秒记住本站地址',
    ].join('\n');
    expect(purifyChapterText(src)).assertEqual('　　他推开门，走了进去。\n　　屋里没人。');
  });

  it('strips_inline_url_but_keeps_the_sentence', 0, () => {
    const out = purifyChapterText('　　他打开浏览器输入 www.abc.com 之后按下了回车。');
    expect(out).assertEqual('　　他打开浏览器输入 之后按下了回车。');
  });

  it('drops_duplicated_title_on_first_line', 0, () => {
    const out = purifyChapterText('第一章 初见\n　　正文开始。', '第一章 初见');
    expect(out).assertEqual('　　正文开始。');
    // 不传章节名时不动这一行
    expect(purifyChapterText('第一章 初见\n　　正文开始。')).assertEqual('第一章 初见\n　　正文开始。');
  });

  it('collapses_adjacent_duplicate_paragraphs', 0, () => {
    const dup = '　　这是一段被采集器重复了两遍的正文，长度足够。';
    expect(purifyChapterText(`${dup}\n${dup}`)).assertEqual(dup);
    // 短行重复（拟声词/口诀）是正常写法，不能合并
    expect(purifyChapterText('哈哈\n哈哈')).assertEqual('哈哈\n哈哈');
  });

  it('collapses_blank_lines', 0, () => {
    const out = purifyChapterText('　　第一段。\n\n\n\n　　第二段。\n\n');
    expect(out).assertEqual('　　第一段。\n\n　　第二段。');
  });

  it('pure_ad_chapter_becomes_empty', 0, () => {
    const out = purifyChapterText('请记住本站域名 www.abc.com\n手机版阅读 m.abc.com\n加入书签方便阅读');
    expect(out).assertEqual('');
  });

  it('empty_input_returns_empty', 0, () => {
    expect(purifyChapterText('')).assertEqual('');
  });
});

// 净化必须和排版/朗读/章末预热同源，否则预热音频命中不了翻页首段
describe('content purifier wiring', () => {
  const ctrl = fs.readFileSync(
    path.join(here, '..', '..', 'entry/src/main/ets/common/reader/ReaderContentController.ets'), 'utf8');
  const helper = fs.readFileSync(
    path.join(here, '..', '..', 'entry/src/main/ets/common/reader/ReaderPageHelper.ets'), 'utf8');
  const setting = fs.readFileSync(
    path.join(here, '..', '..', 'entry/src/main/ets/common/reader/TextPurifySetting.ets'), 'utf8');

  it('reader_and_warm_share_one_entry', 0, () => {
    expect(ctrl.includes('purifyIfEnabled(')).assertTrue();
    expect(helper.includes('prepareChapterText(')).assertTrue();
    // 章末预热走的是「sanitize + 净化」同一条组合，不是自己再拼一遍
    expect(setting.includes('purifyIfEnabled(sanitizeChapterHtml(raw)')).assertTrue();
  });

  it('purify_runs_before_pagination', 0, () => {
    const linkAt = ctrl.indexOf('isExternalLinkOnly(');
    const purifyAt = ctrl.indexOf('purifyIfEnabled(');
    const pageAt = ctrl.indexOf('buildChapterParagraphs(');
    expect(linkAt > 0).assertTrue();
    expect(purifyAt > linkAt).assertTrue(); // 外链章节先判定，否则链接会被净化掉、误报空章
    expect(pageAt > purifyAt).assertTrue(); // 净化在分页/朗读之前
  });

  it('switch_defaults_to_on', 0, () => {
    expect(setting.includes("get(CONTENT_PURIFY_KEY, '1')")).assertTrue();
    expect(setting.includes("'0'")).assertTrue();
  });
});

// 规则可编辑：设置页/规则页/正文选中三个入口必须落到同一个 Storage 键、同一条净化入口
describe('purify rules wiring', () => {
  const read = (rel) => fs.readFileSync(path.join(here, '..', '..', rel), 'utf8');
  const setting = read('entry/src/main/ets/common/reader/TextPurifySetting.ets');
  const reader = read('entry/src/main/ets/pages/ReaderPage.ets');
  const settingsView = read('entry/src/main/ets/pages/SettingsView.ets');
  const rulePage = read('entry/src/main/ets/pages/PurifyRulePage.ets');
  const pages = read('entry/src/main/resources/base/profile/main_pages.json');

  it('disabled_builtin_words_reach_the_one_entry', 0, () => {
    // 关掉的内置词也要传进净化入口，否则规则页关了、正文照删
    expect(setting.includes('content_purify_builtin_off_v1')).assertTrue();
    expect(setting.includes('getDisabledBuiltin()')).assertTrue();
  });

  it('rules_are_stored_and_fed_into_one_entry', 0, () => {
    expect(setting.includes("'content_purify_rules_v1'")).assertTrue();
    expect(setting.includes('purifyChapterText(text, chapterName, getPurifyRules(), getDisabledBuiltin())')).assertTrue();
  });

  it('reader_selection_adds_rules', 0, () => {
    // 长按选中要有自己的菜单，否则只能复制、加不了规则
    expect(reader.includes('copyOption(CopyOptions.LocalDevice)')).assertTrue();
    expect(reader.includes('onTextSelectionChange(')).assertTrue();
    expect(reader.includes('bindSelectionMenu(')).assertTrue();
    expect(reader.includes('applySelectionRule(RULE_MODE_LINE)')).assertTrue();
    expect(reader.includes('applySelectionRule(RULE_MODE_FRAGMENT)')).assertTrue();
    expect(reader.includes('addPurifyRule(raw, mode)')).assertTrue();
  });

  it('settings_entry_and_page_are_registered', 0, () => {
    expect(settingsView.includes("pages/PurifyRulePage")).assertTrue();
    expect(rulePage.includes('pages/PurifyRulePage')).assertFalse(); // 页面里不该声明自己的路由
    expect(pages.includes('pages/PurifyRulePage')).assertTrue();
    // 规则页与正文选中走同一个 add/remove（同一 Storage 键）
    expect(rulePage.includes('addPurifyRule(')).assertTrue();
    expect(rulePage.includes('removePurifyRuleAt(')).assertTrue();
  });

  it('listening_does_not_reload_mid_page', 0, () => {
    // 朗读中加规则不能立刻重排（会打断当前段），只提示下次生效
    const idx = reader.indexOf('private applySelectionRule');
    const body = reader.slice(idx, idx + 1400);
    expect(body.includes('if (this.isListening)')).assertTrue();
    expect(body.indexOf('this.loadContent()') > body.indexOf('if (this.isListening)')).assertTrue();
  });
});
