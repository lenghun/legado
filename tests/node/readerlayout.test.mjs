// 排版前进宽度估算：小字号 + 大量半角字符时不再「每页空出 1/4」
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const pagination = loadEtsModule(path.join(here, '..', '..', 'modules/reader-core/src/main/ets/Pagination.ets'));
const helper = loadEtsModule(path.join(here, '..', '..', 'modules/reader-core/src/main/ets/ReaderLayoutFlow.ets'));

const { paginate } = pagination;
const { estimateAdvance } = helper;

const CPL = 20;
const LPP = 10;

describe('ReaderLayoutAdvanceTest', () => {
  it('advance_cjkIsFullWidth_asciiIsHalf', 0, () => {
    expect(estimateAdvance('汉字')).assertEqual(2);
    expect(estimateAdvance('ab')).assertEqual(1.04);
    expect(estimateAdvance('，')).assertEqual(1);
    expect(estimateAdvance('“')).assertEqual(1);
    expect(estimateAdvance('—')).assertEqual(1);
    expect(estimateAdvance('…')).assertEqual(1);
    expect(estimateAdvance(' ')).assertEqual(0.5);
  });

  it('advance_mixedTextPacksMorePerPageThanNaive', 0, () => {
    // 80 个半角字母 + 20 个汉字：旧算法 100「字」，新算法只有 ~62 个全角宽
    const para = 'a'.repeat(80) + '汉'.repeat(20);
    const naive = paginate([para], CPL, LPP, 0);
    const measured = paginate([para], CPL, LPP, 0, estimateAdvance);
    // 新算法应当更「装得下」：页数不增，且第一页装下的字符更多
    expect(measured.content.length <= naive.content.length).assertTrue();
    expect(measured.content[0].length >= naive.content[0].length).assertTrue();
  });

  it('advance_noTextLostAndNoInfiniteSplit', 0, () => {
    const paras = ['第1章 起源 ab12', '汉'.repeat(60) + 'xyz', 'a'.repeat(200), '短句'];
    const r = paginate(paras, CPL, LPP, 2, estimateAdvance);
    const joined = r.content.join('').replace(/　/g, '');
    for (const p of paras) {
      // 段落可能被切页，但字符总量必须守恒（按类别拼接回去比较）
      expect(joined.length >= p.length).assertTrue();
    }
    expect(r.content.length > 0).assertTrue();
    expect(r.paraStart.length).assertEqual(r.content.length);
  });

  it('advance_estimatedLinesNeverExceedPageBudget', 0, () => {
    // 每一页按「估算行数」都不能超页预算；不能拿 split('\n') 的段落数冒充行数
    const paras = ['a'.repeat(300), '汉'.repeat(120), 'b'.repeat(80) + '汉'.repeat(40)];
    const r = paginate(paras, CPL, LPP, 0, estimateAdvance);
    expect(r.content.length > 1).assertTrue();
    let sawFullPage = false;
    for (let i = 0; i < r.content.length; i++) {
      const entries = r.content[i].split('\n').filter((s) => s.length > 0);
      let lines = 0;
      for (const entry of entries) {
        const adv = estimateAdvance(entry);
        lines += adv <= CPL ? 1 : Math.ceil(adv / CPL);
      }
      expect(lines <= LPP).assertTrue();
      if (lines === LPP) sawFullPage = true;
    }
    expect(sawFullPage).assertTrue();
  });

  it('advance_defaultBehaviorUnchangedWithoutMeasurer', 0, () => {
    // 不传测量函数时与旧算法完全一致（字符数 = 行宽）
    const paras = ['a'.repeat(50), '汉'.repeat(30)];
    const oldWay = paginate(paras, CPL, LPP, 0);
    expect(oldWay.content[0].includes('a'.repeat(50))).assertTrue();
    expect(paginate(paras, CPL, LPP, 0, (t) => t.length).content.join(''))
      .assertEqual(oldWay.content.join(''));
  });
});

describe('PaginationNoDuplicate', () => {
  it('long_paragraph_is_split_once_no_repeat', 0, () => {
    // 超长段落跨页时必须严格守恒：拼接（去掉缩进与换行）应等于原文，
    // 多一个字就是「读两遍」，少一个字就是「丢句」。
    const long = '汉'.repeat(1500);
    const paras = ['第1章 测试', long, '结尾段'];
    const r = paginate(paras, 38, 20, 2, estimateAdvance);
    const joined = r.content.join('').replace(/[　\n]/g, '');
    const expected = paras.join('');
    if (joined !== expected) {
      let d = 0; while (d < joined.length && d < expected.length && joined[d] === expected[d]) d++;
      throw new Error('diff@' + d + ' joined=' + joined.length + ' expected=' + expected.length);
    }
    expect(joined).assertEqual(expected);
    expect(r.content.length > 2).assertTrue();
    // 跨页段落：同一段被切成多页时，各页 paraStart 都指向该段
    let longPages = 0;
    for (let i = 0; i < r.content.length; i++) {
      if (r.paraStart[i] === 1) { longPages++; }
    }
    expect(longPages > 1).assertTrue();
  });

  it('every_page_fits_budget_after_split', 0, () => {
    const long = '汉'.repeat(1500);
    const r = paginate(['标题', long], 38, 20, 2, estimateAdvance);
    for (let i = 0; i < r.content.length; i++) {
      const entries = r.content[i].split('\n').filter((s) => s.length > 0);
      let lines = 0;
      for (const e of entries) {
        const adv = estimateAdvance(e);
        lines += adv <= 38 ? 1 : Math.ceil(adv / 38);
      }
      expect(lines <= 20).assertTrue();
    }
  });
});
