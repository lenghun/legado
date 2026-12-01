// TTSChunker：真实章节的短段合并（minChars>0）不得破坏旧契约（minChars=0 逐段切）
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const mod = loadEtsModule(path.join(here, '..', '..', 'modules/playback-core/src/main/ets/TTSChunker.ets'));
const { splitTextIntoChunks, getParagraphIdx } = mod;

describe('TTSChunkerMergeTest', () => {
  it('chunker_legacy_minCharsZero_onePerParagraph', 0, () => {
    const r = splitTextIntoChunks('段A\n段B\n段C', 8000);
    expect(r.chunks.length).assertEqual(3);
    expect(r.chunkParaMap[2][0]).assertEqual(2);
  });

  it('chunker_longText_mergesShortParagraphs', 0, () => {
    const paras = [];
    for (let i = 0; i < 20; i++) { paras.push('这是第' + i + '段对白内容大约二十个字'); }
    const text = paras.join('\n');
    const r = splitTextIntoChunks(text, 8000, 60);
    // 合并后段数必须少于段落数，且除末段外都攒到 60 字
    expect(r.chunks.length < paras.length).assertTrue();
    for (let i = 0; i < r.chunks.length - 1; i++) {
      expect(r.chunks[i].length >= 60).assertTrue();
    }
    // 段落区间连续覆盖，且不重叠
    expect(r.chunkParaMap[0][0]).assertEqual(0);
    for (let i = 1; i < r.chunkParaMap.length; i++) {
      expect(r.chunkParaMap[i][0]).assertEqual(r.chunkParaMap[i - 1][1] + 1);
    }
    expect(r.chunkParaMap[r.chunkParaMap.length - 1][1]).assertEqual(paras.length - 1);
  });

  it('chunker_merge_respectsMaxLen', 0, () => {
    const paras = [];
    for (let i = 0; i < 10; i++) { paras.push('x'.repeat(40)); }
    const r = splitTextIntoChunks(paras.join('\n'), 100, 60);
    for (const c of r.chunks) { expect(c.length <= 100).assertTrue(); }
  });

  it('chunker_merge_paragraphIdxPointsToRangeStart', 0, () => {
    const text = ['a'.repeat(50), 'b'.repeat(50), 'c'.repeat(50)].join('\n');
    const r = splitTextIntoChunks(text, 8000, 60);
    // 攒到 >=60 就收口：a+b 成一段，c 单独一段
    expect(r.chunks.length).assertEqual(2);
    expect(r.chunkParaMap[0][0]).assertEqual(0);
    expect(r.chunkParaMap[0][1]).assertEqual(1);
    expect(r.chunkParaMap[1][0]).assertEqual(2);
    expect(getParagraphIdx(r.chunkParaMap, 0)).assertEqual(0);
  });
});

describe('TTSChunkerPropertyTest', () => {
  // 固定种子的 LCG：用例可复现，不依赖 Math.random
  function makeParas(seed, count) {
    let s = seed;
    const paras = [];
    for (let i = 0; i < count; i++) {
      s = (s * 1103515245 + 12345) % 2147483648;
      const len = 5 + (s % 116); // 5..120
      paras.push('段' + i + ':' + 'x'.repeat(len));
    }
    return paras;
  }

  it('chunker_property_coversAllTextAndRespectsMax', 0, () => {
    for (const seed of [1, 7, 42]) {
      const paras = makeParas(seed, 24);
      const text = paras.join('\n');
      const r = splitTextIntoChunks(text, 8000, 60);
      // 覆盖：拼回去等于原文（换行归一）
      expect(r.chunks.join('\n')).assertEqual(text);
      for (const c of r.chunks) { expect(c.length <= 8000).assertTrue(); }
      // 非末段都攒够 60 字
      for (let i = 0; i < r.chunks.length - 1; i++) { expect(r.chunks[i].length >= 60).assertTrue(); }
      // 区间连续覆盖全部段落
      expect(r.chunkParaMap[0][0]).assertEqual(0);
      for (let i = 1; i < r.chunkParaMap.length; i++) {
        expect(r.chunkParaMap[i][0]).assertEqual(r.chunkParaMap[i - 1][1] + 1);
      }
      expect(r.chunkParaMap[r.chunkParaMap.length - 1][1]).assertEqual(paras.length - 1);
    }
  });

  it('chunker_property_smallMaxNeverExceeds', 0, () => {
    const paras = makeParas(9, 12);
    const r = splitTextIntoChunks(paras.join('\n'), 50, 0);
    for (const c of r.chunks) { expect(c.length <= 50).assertTrue(); }
    // 硬切会在段内插入边界，比较时只认字符内容
    expect(r.chunks.join('').replace(/\n/g, '')).assertEqual(paras.join('').replace(/\n/g, ''));
  });
});
