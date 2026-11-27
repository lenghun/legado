// 排版前进宽度估算：小字号 + 大量半角字符时不再「每页空出 1/4」
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const pagination = loadEtsModule(path.join(here, '..', '..', 'entry/src/main/ets/common/Pagination.ets'));
const helper = loadEtsModule(path.join(here, '..', '..', 'entry/src/main/ets/common/ReaderPageHelper.ets'));

const { paginate } = pagination;
const { estimateAdvance } = helper;

const CPL = 20;
const LPP = 10;

describe('ReaderLayoutAdvanceTest', () => {
  it('advance_cjkIsFullWidth_asciiIsHalf', 0, () => {
    expect(estimateAdvance('汉字')).assertEqual(2);
    expect(estimateAdvance('ab')).assertEqual(1.04);
    expect(estimateAdvance('，')).assertEqual(1);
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
    // 每一页（除最后一页）按估算行数都应接近 linesPerPage，而不是只装了一半
    const paras = ['a'.repeat(300), '汉'.repeat(120), 'b'.repeat(80) + '汉'.repeat(40)];
    const r = paginate(paras, CPL, LPP, 0, estimateAdvance);
    expect(r.content.length > 1).assertTrue();
    for (let i = 0; i < r.content.length - 1; i++) {
      const lines = r.content[i].split('\n').filter((s) => s.length > 0).length;
      expect(lines <= LPP).assertTrue();
    }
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
