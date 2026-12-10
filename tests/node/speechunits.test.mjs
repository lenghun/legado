import { describe, it, expect, loadEtsModule } from './run.mjs';
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const mod = loadEtsModule(path.join(here, '..', '..', 'modules/playback-core/src/main/ets/SpeechUnits.ets'));
const {
  buildPageSpeechUnits, collectCarryBefore, isParagraphStart, stripLeadingIndent, splitPageLines,
} = mod;

/** 用真实分页算法构造 pageContent，避免手写排版与线上不一致。 */
const paginateMod = loadEtsModule(path.join(here, '..', '..', 'modules/reader-core/src/main/ets/Pagination.ets'));
const { paginate } = paginateMod;
const estimateAdvance = (s) => s.length + (s.split('').filter((c) => c.charCodeAt(0) > 0x2e80).length * 0);

describe('speech units (paragraph level, no char slicing)', () => {
  it('short_page_yields_one_unit_per_paragraph', 0, () => {
    const page = '　　第一段。\n　　第二段。\n';
    const plan = buildPageSpeechUnits([page], 0, 2);
    expect(plan.units.length).assertEqual(2);
    expect(plan.units[0]).assertEqual('第一段。');
    expect(plan.units[1]).assertEqual('第二段。');
    expect(plan.unitLines[0]).assertEqual(0);
    expect(plan.unitLines[1]).assertEqual(1);
  });

  it('long_paragraph_is_not_sliced_by_chars', 0, () => {
    // 取消切段的核心断言：一段 900 字必须仍是 **一个** 单元
    const long = '汉'.repeat(900);
    const plan = buildPageSpeechUnits(['　　' + long + '\n'], 0, 2);
    expect(plan.units.length).assertEqual(1);
    expect(plan.units[0].length).assertEqual(900);
  });

  it('paragraph_split_across_pages_is_merged_on_later_page', 0, () => {
    // 第 0 页末尾只有前半句（续接到第 1 页），前半句本页不读
    const page0 = '　　标题\n　　前半句没有说完';
    const page1 = '后半句在这里。\n　　下一段。\n';
    const plan0 = buildPageSpeechUnits([page0, page1], 0, 2);
    expect(plan0.units.length).assertEqual(1);
    expect(plan0.units[0]).assertEqual('标题');

    // 第 1 页首行是续接行 → 与第 0 页残段合并成整段，只读一次
    const plan1 = buildPageSpeechUnits([page0, page1], 1, 2);
    expect(plan1.units[0]).assertEqual('前半句没有说完后半句在这里。');
    expect(plan1.units[1]).assertEqual('下一段。');
  });

  it('paragraph_spanning_three_pages_merges_all_parts', 0, () => {
    const pages = ['　　甲乙', '丙丁', '戊己\n　　新段\n'];
    const plan = buildPageSpeechUnits(pages, 2, 2);
    expect(plan.units[0]).assertEqual('甲乙丙丁戊己');
    expect(plan.units[1]).assertEqual('新段');
  });

  it('carry_lookup_walks_back_to_paragraph_start', 0, () => {
    const pages = ['　　段首', '中间', '尾'];
    expect(collectCarryBefore(pages, 2, 2)).assertEqual('段首中间');
    expect(collectCarryBefore(pages, 0, 2)).assertEqual('');
  });

  it('last_page_tail_is_kept', 0, () => {
    // 最后一页后面没有页了，末行必须读出来（不能因为"可能续接"被丢掉）
    const plan = buildPageSpeechUnits(['　　只有这一段'], 0, 2);
    expect(plan.units.length).assertEqual(1);
    expect(plan.units[0]).assertEqual('只有这一段');
  });

  it('no_text_is_lost_when_joined_across_pages', 0, () => {
    // 严格守恒：把每页的单元按顺序拼起来，去掉缩进与换行后必须等于原文（不重不漏）
    const paras = ['第1章 测试', '汉'.repeat(700), '对白一。', '对白二。', '收尾段落。'];
    const res = paginate(paras, 38, 20, 2, estimateAdvance);
    const got = [];
    for (let p = 0; p < res.content.length; p++) {
      const plan = buildPageSpeechUnits(res.content, p, 2);
      for (const u of plan.units) got.push(u);
    }
    const joined = got.join('').replace(/[　\n]/g, '');
    const expected = paras.join('').replace(/[　\n]/g, '');
    if (joined !== expected) {
      let d = 0;
      while (d < joined.length && d < expected.length && joined[d] === expected[d]) d++;
      throw new Error('diff@' + d + ' got=' + joined.length + ' want=' + expected.length);
    }
  });

  it('indent_helpers', 0, () => {
    expect(isParagraphStart('　　有缩进', 2)).assertTrue();
    expect(isParagraphStart('无缩进', 2)).assertFalse();
    expect(stripLeadingIndent('　　有缩进', 2)).assertEqual('有缩进');
    expect(stripLeadingIndent('续接行', 2)).assertEqual('续接行');
    expect(splitPageLines('a\n\nb\n').length).assertEqual(2);
  });
});

describe('reader path uses paragraph units', () => {
  const helper = fs.readFileSync(
    path.join(here, '..', '..', 'entry/src/main/ets/common/reader/ReaderPageHelper.ets'), 'utf8');
  const page = fs.readFileSync(
    path.join(here, '..', '..', 'entry/src/main/ets/pages/ReaderPage.ets'), 'utf8');

  it('helper_builds_units_not_page_text', 0, () => {
    // 朗读入口必须走 buildPageSpeechUnits + speakUnits；退回 tts.speak(整页文本) 就会重新按字数切段，
    // 跨页的同一段又会被拆成两次请求（「读两遍 / 断半句」）。
    expect(helper.includes('tts.speakUnits(plan)')).assertTrue();
    expect(helper.includes('tts.speak(pageText)')).assertFalse();
    expect(helper.includes('buildPageSpeechUnits(pageContent, currentPage, indentChars)')).assertTrue();
    expect(helper.includes('tts.warmPageUnits(plan)')).assertTrue();
  });

  it('reader_passes_indent_chars', 0, () => {
    // 段首缩进是判定「续接行 vs 新段」的唯一依据，缩进字数传错会让合并整体失效。
    expect(page.includes('preloadNextPageText(this.tts, this.pageContent, this.currentPage, this.totalPages, this.currentIdx, this.INDENT_CHARS)')).assertTrue();
    expect(page.includes('buildPageSpeechUnits(this.pageContent, this.currentPage, this.INDENT_CHARS)')).assertTrue();
  });
});
