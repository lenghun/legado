// algorithms block — 分页 / 搜索排序 / 正文校验的性质测试（不变式 + 穷举边界 + 固定种子随机）
//
// 与 ttsproperty 同一思路：例子只能证明"这几种输入对"，这里断言的是「对任意输入都成立」的性质：
//   paginate       ：不丢字、不重复、paraStart 单调、非法参数必空
//   sortResults    ：输出是输入的排列、精确书名置顶、本地书恒后置且保序、幂等、同键保序
//   validateChapterText：确定性、分数边界、黑名单必失败、纯符号必失败、正常中文必通过
import { describe, it, expect } from 'hypium';
import { paginate, PageResult } from '../../../modules/playback-core/src/main/ets/Pagination';
import { sortResults, SearchResult, parseChapterNumber } from '../../../modules/source-core/src/main/ets/SearchSort';
import { validateChapterText, cleanForMeasure, isExternalLinkOnly,
  ContentValidationResult } from '../../../modules/source-core/src/main/ets/ContentValidator';

/** 固定种子 LCG：失败可复现，不用 Math.random */
function makeRng(seed: number): () => number {
  let s = seed % 2147483648;
  if (s <= 0) { s += 2147483646; }
  return (): number => {
    s = (s * 16807) % 2147483647;
    return s;
  };
}

function pick(rng: () => number, arr: string[]): string {
  return arr[rng() % arr.length];
}

const CJK = ['天', '地', '玄', '黄', '宇', '宙', '洪', '荒', '日', '月', '盈', '昃'];
const LAT = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'];

/** 生成 n 段正文：长度随机，无空白/缩进字符（保证"不丢字"可精确比较） */
function genParagraphs(rng: () => number, n: number, maxLen: number): string[] {
  const out: string[] = [];
  for (let i = 0; i < n; i++) {
    const len = 1 + (rng() % maxLen);
    let s = '';
    for (let j = 0; j < len; j++) {
      s += rng() % 5 === 0 ? pick(rng, LAT) : pick(rng, CJK);
    }
    out.push(s);
  }
  return out;
}

function stripLayout(pages: string[]): string {
  return pages.join('').replace(/\u3000/g, '').replace(/\n/g, '');
}

describe('PaginationPropertyTest', () => {
  it('PROP_paginate_neverLosesOrDuplicatesText', 0, () => {
    const rng = makeRng(20261125);
    let cases = 0;
    for (let t = 0; t < 120; t++) {
      const paragraphs = genParagraphs(rng, 1 + (rng() % 12), 220);
      const charsPerLine = 1 + (rng() % 40);
      const linesPerPage = 1 + (rng() % 25);
      const indent = rng() % Math.max(1, Math.min(4, charsPerLine));
      const r: PageResult = paginate(paragraphs, charsPerLine, linesPerPage, indent);
      expect(paragraphs.join('')).assertEqual(stripLayout(r.content));
      cases++;
    }
    expect(120).assertEqual(cases);
  });

  it('PROP_paginate_paraStartIsMonotonicAndInRange', 0, () => {
    const rng = makeRng(777);
    for (let t = 0; t < 80; t++) {
      const paragraphs = genParagraphs(rng, 1 + (rng() % 10), 150);
      const r: PageResult = paginate(paragraphs, 18, 12, 2);
      expect(r.content.length).assertEqual(r.paraStart.length);
      if (r.content.length > 0) {
        expect(0).assertEqual(r.paraStart[0]);
        for (let i = 1; i < r.paraStart.length; i++) {
          expect(true).assertTrue(r.paraStart[i] >= r.paraStart[i - 1]);
          expect(true).assertTrue(r.paraStart[i] >= 0 && r.paraStart[i] < paragraphs.length);
        }
      }
      for (const p of r.content) { expect(true).assertTrue(p.length > 0); }
    }
  });

  it('PROP_paginate_isDeterministic', 0, () => {
    const paragraphs = genParagraphs(makeRng(42), 8, 300);
    const a = paginate(paragraphs, 20, 15, 2);
    const b = paginate(paragraphs, 20, 15, 2);
    expect(JSON.stringify(a)).assertEqual(JSON.stringify(b));
  });

  it('PROP_paginate_invalidParamsAlwaysEmpty', 0, () => {
    const rng = makeRng(99);
    for (let t = 0; t < 60; t++) {
      const paragraphs = genParagraphs(rng, 1 + (rng() % 5), 80);
      const badChars = rng() % 2 === 0 ? 0 : -(1 + (rng() % 5));
      const badLines = rng() % 2 === 0 ? 0 : -(1 + (rng() % 5));
      const overIndent = t % 3 === 0;
      const r: PageResult = overIndent
        ? paginate(paragraphs, 4, 10, 4 + (rng() % 3))
        : paginate(paragraphs, badChars, badLines, 0);
      expect(0).assertEqual(r.content.length);
      expect(0).assertEqual(r.paraStart.length);
    }
  });

  it('PROP_paginate_singleShortParagraphIsOnePage', 0, () => {
    const r: PageResult = paginate(['短句'], 20, 10, 2);
    expect(1).assertEqual(r.content.length);
    expect(0).assertEqual(r.paraStart[0]);
    expect(true).assertTrue(r.content[0].indexOf('短句') >= 0);
  });

  it('PROP_paginate_emptyInputIsEmpty', 0, () => {
    expect(0).assertEqual(paginate([], 20, 10, 2).content.length);
  });
});

/** 结果构造：只填排序相关字段 */
function mkResult(url: string, name: string, isLocal: boolean,
  chapterCount: number, lastChapter: string, sourceCount: number): SearchResult {
  return {
    name: name, author: '作者', bookUrl: url, coverUrl: '',
    lastChapter: lastChapter, sourceCount: sourceCount, isLocal: isLocal, chapterCount: chapterCount,
  };
}

/** 独立规格：与实现同义的末章序号（首个 1~5 位数字），用于对拍 */
function specChapterNo(lastChapter: string): number {
  if (!lastChapter) { return -1; }
  const m = lastChapter.match(/(\d{1,5})/);
  return m ? parseInt(m[1], 10) : -1;
}

describe('SearchSortPropertyTest', () => {
  function genResults(rng: () => number, n: number, keyword: string): SearchResult[] {
    const out: SearchResult[] = [];
    const localCount = rng() % Math.max(1, Math.floor(n / 3) + 1);
    for (let i = 0; i < n; i++) {
      const isLocal = i >= n - localCount;
      const exact = !isLocal && rng() % 4 === 0;
      const name = exact ? keyword : keyword + '续' + i;
      const chapterCount = isLocal ? -1 : (rng() % 5 === 0 ? -1 : rng() % 400);
      const lastChapter = rng() % 3 === 0 ? '' : '第 ' + (rng() % 500) + ' 章';
      out.push(mkResult('u' + i, name, isLocal, chapterCount, lastChapter, 1 + (rng() % 6)));
    }
    return out;
  }

  it('PROP_sortResults_outputIsPermutationOfInput', 0, () => {
    const rng = makeRng(1234);
    for (let t = 0; t < 60; t++) {
      const input = genResults(rng, 1 + (rng() % 12), '剑来');
      const out = sortResults(input, '剑来');
      expect(input.length).assertEqual(out.length);
      const a = input.map((r: SearchResult): string => r.bookUrl).sort();
      const b = out.map((r: SearchResult): string => r.bookUrl).sort();
      expect(JSON.stringify(a)).assertEqual(JSON.stringify(b));
    }
  });

  it('PROP_sortResults_exactNameFirst_localsLast', 0, () => {
    const rng = makeRng(5678);
    for (let t = 0; t < 60; t++) {
      const input = genResults(rng, 2 + (rng() % 10), '剑来');
      const out = sortResults(input, '剑来');
      let seenNonExact = false;
      for (const r of out) {
        if (r.isLocal) { continue; }
        const exact = r.name.trim() === '剑来';
        if (!exact) { seenNonExact = true; }
        else { expect(seenNonExact).assertFalse(); }   // 精确名前不允许出现非精确
      }
      // 本地书全部在尾部且保持输入顺序
      const outLocals = out.filter((r: SearchResult): boolean => r.isLocal)
        .map((r: SearchResult): string => r.bookUrl);
      const inLocals = input.filter((r: SearchResult): boolean => r.isLocal)
        .map((r: SearchResult): string => r.bookUrl);
      expect(JSON.stringify(inLocals)).assertEqual(JSON.stringify(outLocals));
      if (out.length > 0 && outLocals.length > 0) {
        expect(true).assertTrue(out[out.length - 1].isLocal);
      }
    }
  });

  it('PROP_sortResults_idempotent', 0, () => {
    const rng = makeRng(31415);
    for (let t = 0; t < 40; t++) {
      const input = genResults(rng, 1 + (rng() % 10), '遮天');
      const once = sortResults(input, '遮天');
      const twice = sortResults(once, '遮天');
      expect(JSON.stringify(once)).assertEqual(JSON.stringify(twice));
    }
  });

  it('PROP_sortResults_adjacentOrderMatchesSpec', 0, () => {
    const rng = makeRng(2718);
    for (let t = 0; t < 40; t++) {
      const out = sortResults(genResults(rng, 2 + (rng() % 10), '凡人'), '凡人');
      for (let i = 1; i < out.length; i++) {
        const a = out[i - 1];
        const b = out[i];
        if (a.isLocal || b.isLocal) { continue; }
        const exactA = a.name.trim() === '凡人';
        const exactB = b.name.trim() === '凡人';
        if (exactA || exactB) { continue; }
        if (a.chapterCount !== b.chapterCount) {
          expect(true).assertTrue(a.chapterCount > b.chapterCount);
          continue;
        }
        const na = specChapterNo(a.lastChapter);
        const nb = specChapterNo(b.lastChapter);
        if (na !== nb) {
          expect(true).assertTrue(na > nb);
          continue;
        }
        expect(true).assertTrue(a.sourceCount >= b.sourceCount);
      }
    }
  });

  it('PROP_sortResults_sameKeysKeepInputOrder', 0, () => {
    const input: SearchResult[] = [];
    for (let i = 0; i < 8; i++) {
      input.push(mkResult('stable' + i, '同名书' + i, false, 100, '第 100 章', 3));
    }
    const out = sortResults(input, '别的词');
    expect(JSON.stringify(input.map((r: SearchResult): string => r.bookUrl)))
      .assertEqual(JSON.stringify(out.map((r: SearchResult): string => r.bookUrl)));
  });
});

describe('ContentValidatorPropertyTest', () => {
  it('PROP_cleanForMeasure_idempotent', 0, () => {
    const rng = makeRng(8888);
    const pieces = ['<p>', '</p>', '正文', 'a b', '\n', '\t', '<br/>', '  ', '测试'];
    for (let t = 0; t < 80; t++) {
      let raw = '';
      const n = rng() % 12;
      for (let i = 0; i < n; i++) { raw += pieces[rng() % pieces.length]; }
      const once = cleanForMeasure(raw);
      expect(once).assertEqual(cleanForMeasure(once));
    }
  });

  it('PROP_validate_deterministicAndScoreBounded', 0, () => {
    const rng = makeRng(4242);
    for (let t = 0; t < 80; t++) {
      const paragraphs = genParagraphs(rng, 1 + (rng() % 4), 120);
      const text = paragraphs.join('\n');
      const a: ContentValidationResult = validateChapterText(text);
      const b: ContentValidationResult = validateChapterText(text);
      expect(JSON.stringify(a)).assertEqual(JSON.stringify(b));
      expect(true).assertTrue(a.score <= 100);
      if (a.ok) { expect(true).assertTrue(a.score >= 60); }
      else { expect(true).assertTrue(a.reason.length > 0); }
    }
  });

  it('PROP_validate_emptyAndWhitespaceFail', 0, () => {
    for (const t of ['', '   ', '\n\n', '\t \n']) {
      const r = validateChapterText(t);
      expect(r.ok).assertFalse();
      expect(0).assertEqual(r.score);
    }
  });

  it('PROP_validate_blacklistAlwaysFails', 0, () => {
    const pad = '天地玄黄宇宙洪荒'.repeat(40);
    for (const kw of ['章节错误', '正在手打', '请开启javascript', 'cloudflare']) {
      const r = validateChapterText(pad + kw + pad);
      expect(r.ok).assertFalse();
    }
  });

  it('PROP_validate_symbolGarbageFails', 0, () => {
    const r = validateChapterText('★☆※§¶◆◇○●'.repeat(40));
    expect(r.ok).assertFalse();
  });

  it('PROP_validate_longChinesePasses', 0, () => {
    const r = validateChapterText('天地玄黄，宇宙洪荒。日月盈昃，辰宿列张。'.repeat(20));
    expect(true).assertTrue(r.ok);
  });

  it('PROP_validate_addingBlacklistFlipsOk', 0, () => {
    // 单调性：正常正文通过；一旦拼上黑名单词，必须失败（不允许"分数高就能放行"）
    const rng = makeRng(1357);
    for (let t = 0; t < 20; t++) {
      const body = genParagraphs(rng, 4, 120).join('\n');
      if (!validateChapterText(body).ok) { continue; }
      expect(validateChapterText(body + '\n章节错误').ok).assertFalse();
    }
  });

  it('PROP_isExternalLinkOnly_exhaustiveShapes', 0, () => {
    expect(true).assertTrue(isExternalLinkOnly(' https://a.com/x '));
    expect(true).assertTrue(isExternalLinkOnly('http://a.com'));
    expect(isExternalLinkOnly('简介\nhttps://a.com')).assertFalse();
    expect(isExternalLinkOnly('https://a.com 文字')).assertFalse();
    expect(isExternalLinkOnly('')).assertFalse();
  });
});
