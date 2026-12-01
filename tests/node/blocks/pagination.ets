import { hilog } from '@kit.PerformanceAnalysisKit';
import { paginate } from '../../../modules/reader-core/src/main/ets/Pagination';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('ReaderPageLogicTest', () => {
    // Real runtime constants (verified via hilog: calcPageLayout screen=361x804vp)
    const CHARS_PER_LINE = 14;
    const LINES_PER_PAGE = 17;
    const INDENT_CHARS = 2;

    it('pagesFilledToCapacity', 0, () => {
      // KEY TEST: every page except the last must be filled to near LINES_PER_PAGE
      // This is the test that was MISSING — the old tests checked formulas, not behavior
      const paras = ['a'.repeat(50), 'b'.repeat(100), 'c'.repeat(80), 'd'.repeat(30), 'e'.repeat(200)];
      const result = paginate(paras, CHARS_PER_LINE, LINES_PER_PAGE, INDENT_CHARS);
      expect(true).assertEqual(result.content.length > 1);
      // Count visual lines per page (not paragraph count)
      for (let i = 0; i < result.content.length - 1; i++) {
        const entries = result.content[i].split('\n').filter((s: string) => s.length > 0);
        let visualLines = 0;
        for (const entry of entries) {
          const hasIndent = entry.startsWith('\u3000\u3000');
          const textLen = hasIndent ? entry.length - INDENT_CHARS : entry.length;
          const firstCap = hasIndent ? CHARS_PER_LINE - INDENT_CHARS : CHARS_PER_LINE;
          visualLines += textLen <= firstCap ? 1 : 1 + Math.ceil((textLen - firstCap) / CHARS_PER_LINE);
        }
        expect(true).assertEqual(visualLines >= LINES_PER_PAGE - 1);
      }
    });

    it('noTextLostAcrossPages', 0, () => {
      // All paragraph text must appear somewhere in the pages — no content dropped
      const paras = ['第一段内容', '第二段比较长的内容用来测试分页', '第三段'];
      const result = paginate(paras, CHARS_PER_LINE, LINES_PER_PAGE, INDENT_CHARS);
      const allPageText = result.content.join('');
      for (const para of paras) {
        expect(true).assertEqual(allPageText.includes(para));
      }
    });

    it('paragraphSplitAcrossPages', 0, () => {
      // A paragraph longer than a full page must be split — not overflow or dropped
      const longPara = 'x'.repeat(300); // 300 chars >> 14*17=238 chars per page
      const result = paginate([longPara], CHARS_PER_LINE, LINES_PER_PAGE, INDENT_CHARS);
      expect(true).assertEqual(result.content.length > 1);
      // All 'x' chars must be present across pages
      const totalXs = result.content.join('').split('x').length - 1;
      expect(300).assertEqual(totalXs);
    });

    it('emptyParagraphsReturnsNoPages', 0, () => {
      const result = paginate([], CHARS_PER_LINE, LINES_PER_PAGE, INDENT_CHARS);
      expect(0).assertEqual(result.content.length);
    });

    it('singleShortParagraphOnePage', 0, () => {
      const result = paginate(['短文'], CHARS_PER_LINE, LINES_PER_PAGE, INDENT_CHARS);
      expect(1).assertEqual(result.content.length);
    });

    // ADV: 对抗式测试 — 期望值来自 M02 B04/B10/B11 用例文档
    it('ADV_paginate_charsPerLineZero_returnsEmpty_noInfiniteLoop', 0, () => {
      // M02 B04: charsPerLine=0 不应死循环（guard: if charsPerLine<=0 return empty）。
      // (曾是 bug: splitPos=0 → text 不消耗 → 死循环。现已修复)
      const r = paginate(['测试文本'], 0, 17, 2);
      expect(0).assertEqual(r.content.length);
    });

    it('ADV_paginate_linesPerPageZero_returnsEmpty', 0, () => {
      // M02 B04: linesPerPage=0 也不应死循环（同 guard）。
      const r = paginate(['测试文本'], 14, 0, 2);
      expect(0).assertEqual(r.content.length);
    });

    it('ADV_paginate_indentCharsZero_noIndentAdded', 0, () => {
      // M02 B10: indentChars=0 时首行不应有全角空格缩进。
      // (曾是 bug: hasIndent 始终 true。现已修复: hasIndent = indentChars > 0)
      const r = paginate(['测试文本'], 14, 17, 0);
      expect(false).assertEqual(r.content[0].includes('\u3000\u3000'));
    });

    it('ADV_paginate_longParagraph_contentNotLost', 0, () => {
      // M02 B11: 长段落跨页不截断，内容不丢失。
      const longPara = 'x'.repeat(1000);
      const r = paginate([longPara], CHARS_PER_LINE, LINES_PER_PAGE, INDENT_CHARS);
      const totalChars = r.content.join('').replace(/\u3000/g, '').replace(/\n/g, '').length;
      expect(1000).assertEqual(totalChars);
    });

    it('ADV_paginate_emptyArray_returnsEmpty', 0, () => {
      // M02: 空段落数组 → 空结果。
      const r = paginate([], CHARS_PER_LINE, LINES_PER_PAGE, INDENT_CHARS);
      expect(0).assertEqual(r.content.length);
      expect(0).assertEqual(r.paraStart.length);
    });
  });

import { getNextReadingTarget } from '../../../modules/reader-core/src/main/ets/ReadingFlow';
import { getFlipTtsAction } from '../../../modules/playback-core/src/main/ets/FlipTtsAction';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('PageTransitionTest', () => {
    // P5: Page/chapter transition logic — getNextReadingTarget edge cases
    it('transition_nextPageOnMultiPage', 0, () => {
      expect('nextPage').assertEqual(getNextReadingTarget(0, 3, 0, 5));
      expect('nextPage').assertEqual(getNextReadingTarget(1, 3, 0, 5));
    });

    it('transition_nextChapterOnLastPage', 0, () => {
      expect('nextChapter').assertEqual(getNextReadingTarget(2, 3, 0, 5));
      expect('nextChapter').assertEqual(getNextReadingTarget(0, 1, 2, 5));
    });

    it('transition_finishedAtEnd', 0, () => {
      expect('finished').assertEqual(getNextReadingTarget(2, 3, 4, 5));
      expect('finished').assertEqual(getNextReadingTarget(0, 1, 4, 5));
    });

    // ADV: 对抗式测试 — 期望值来自 M03 C05/C06/C20 用例文档
    it('ADV_transition_firstPage_returnsNextPage', 0, () => {
      // M03 C05: 第一页（非最后一页）→ nextPage。
      expect('nextPage').assertEqual(getNextReadingTarget(0, 5, 0, 10));
    });

    it('ADV_transition_lastPageNotLastChapter_returnsNextChapter', 0, () => {
      // M03 C06: 最后一页但非最后一章 → nextChapter。
      expect('nextChapter').assertEqual(getNextReadingTarget(4, 5, 3, 10));
    });

    it('ADV_transition_singlePageNotLastChapter_returnsNextChapter', 0, () => {
      // M03 C06: 单页（totalPages=1）非最后一章 → nextChapter。
      expect('nextChapter').assertEqual(getNextReadingTarget(0, 1, 0, 10));
    });

    // === v1.5.2 RCA 防护 UT: 翻页时 pause+clear ===
    // BUG: flipLeft/flipRight 没 pause+clear，TTS 继续读旧页
    // FIX: 翻页时 isListening=true → 先 pause + clear 再 speakChapter
    it('REGRESSION_flipTtsAction_playing_needsPauseAndClear', 0, () => {
      // 用户在听时翻页 → 需要 pause + clear + speak
      const action = getFlipTtsAction(true);
      expect(true).assertEqual(action.needPause);
      expect(true).assertEqual(action.needClear);
      expect(true).assertEqual(action.needSpeak);
    });

    it('REGRESSION_flipTtsAction_notPlaying_noActionNeeded', 0, () => {
      // 用户没在听时翻页 → 不需要操作 TTS
      const action = getFlipTtsAction(false);
      expect(false).assertEqual(action.needPause);
      expect(false).assertEqual(action.needClear);
      expect(false).assertEqual(action.needSpeak);
    });
  });

import { clampChapterIndex } from '../../../modules/reader-core/src/main/ets/ReadingFlow';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('SetChapterClampTest', () => {
    it('clampChapterIndex_normalInRange_unchanged', 0, () => {
      // 正常索引在 [0, totalChapters-1] 范围内 → 原值返回
      expect(0).assertEqual(clampChapterIndex(0, 10));
      expect(5).assertEqual(clampChapterIndex(5, 10));
      expect(9).assertEqual(clampChapterIndex(9, 10));
    });

    it('clampChapterIndex_negative_returnsZero', 0, () => {
      // 边界：idx < 0 → clamp 到 0（第一章）
      expect(0).assertEqual(clampChapterIndex(-1, 10));
      expect(0).assertEqual(clampChapterIndex(-999, 10));
    });

    it('clampChapterIndex_overMax_returnsLastIndex', 0, () => {
      // 边界：idx > totalChapters-1 → clamp 到 totalChapters-1（最后一章）
      expect(9).assertEqual(clampChapterIndex(10, 10));
      expect(9).assertEqual(clampChapterIndex(15, 10));
      expect(9).assertEqual(clampChapterIndex(999, 10));
    });

    it('clampChapterIndex_totalChaptersZero_returnsZero', 0, () => {
      // 边界：totalChapters=0 → max(0, min(idx, max(0, -1))) = 0
      expect(0).assertEqual(clampChapterIndex(0, 0));
      expect(0).assertEqual(clampChapterIndex(5, 0));
      expect(0).assertEqual(clampChapterIndex(-1, 0));
    });

    it('clampChapterIndex_singleChapter_alwaysZero', 0, () => {
      // 边界：totalChapters=1 → 只有第0章，任何索引 clamp 到 0
      expect(0).assertEqual(clampChapterIndex(0, 1));
      expect(0).assertEqual(clampChapterIndex(1, 1));
      expect(0).assertEqual(clampChapterIndex(-1, 1));
    });
  });

import { shouldExecuteFlip, getFlipTarget, FLIP_LOCK_DURATION_MS } from '../../../modules/playback-core/src/main/ets/FlipDebounce';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('FlipDebounceTest', () => {
    it('shouldExecuteFlip_true_whenNotSwipping', 0, () => {
      // 首次翻页，未锁定 → 允许
      expect(true).assertEqual(shouldExecuteFlip(false));
    });

    it('shouldExecuteFlip_false_whenSwipping', 0, () => {
      // 翻页锁定中 → 忽略
      expect(false).assertEqual(shouldExecuteFlip(true));
    });

    it('shouldExecuteFlip_simulatesRapidFlips_ignoresSubsequent', 0, () => {
      // 模拟快速连续翻页：第1次 isSwipping=false → 执行
      expect(true).assertEqual(shouldExecuteFlip(false));
      // 翻页后立即设为 true（setTimeout 500ms 内）
      // 第2次快速翻页 → 忽略
      expect(false).assertEqual(shouldExecuteFlip(true));
      // 第3次快速翻页 → 仍忽略
      expect(false).assertEqual(shouldExecuteFlip(true));
      // 500ms 后解锁（setTimeout 回调），第4次翻页 → 执行
      expect(true).assertEqual(shouldExecuteFlip(false));
    });

    it('FLIP_LOCK_DURATION_MS_is500', 0, () => {
      expect(500).assertEqual(FLIP_LOCK_DURATION_MS);
    });

    it('getFlipTarget_forwardToNextPage', 0, () => {
      expect(2).assertEqual(getFlipTarget(1, 10, 1));
    });

    it('getFlipTarget_backwardToPrevPage', 0, () => {
      expect(0).assertEqual(getFlipTarget(1, 10, -1));
    });

    it('getFlipTarget_clampAtLastPage', 0, () => {
      expect(9).assertEqual(getFlipTarget(9, 10, 1));
    });

    it('getFlipTarget_clampAtFirstPage', 0, () => {
      expect(0).assertEqual(getFlipTarget(0, 10, -1));
    });

    it('getFlipTarget_zeroTotalPages', 0, () => {
      expect(0).assertEqual(getFlipTarget(5, 0, 1));
    });
  });

import { shouldAllowSearch } from '../../../entry/src/main/ets/common/ui/UiVisibility';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('SearchDebounceTest', () => {
    it('shouldAllowSearch_true_whenNotSearchingAndDebouncePassed', 0, () => {
      // 上次搜索 500ms 前，现在搜索 → 允许
      expect(true).assertEqual(shouldAllowSearch(false, 1000, 1500, 300));
    });

    it('shouldAllowSearch_false_whenSearching', 0, () => {
      // 正在搜索中 → 禁用（防止重复提交）
      expect(false).assertEqual(shouldAllowSearch(true, 1000, 1500, 300));
    });

    it('shouldAllowSearch_false_whenWithinDebounceWindow', 0, () => {
      // 快速连续搜索：上次 1000ms，现在 1100ms，防抖 300ms → 禁用
      expect(false).assertEqual(shouldAllowSearch(false, 1000, 1100, 300));
    });

    it('shouldAllowSearch_true_whenDebounceExactlyReached', 0, () => {
      // 刚好达到防抖窗口：1000ms → 1300ms, 防抖 300ms → 允许
      expect(true).assertEqual(shouldAllowSearch(false, 1000, 1300, 300));
    });

    it('shouldAllowSearch_false_simulatesRapidClicks', 0, () => {
      // 模拟快速连续点击：t=0 发起搜索，t=50 再点击 → 被拦截
      expect(false).assertEqual(shouldAllowSearch(false, 0, 50, 300));
      // t=200 再点击 → 仍被拦截
      expect(false).assertEqual(shouldAllowSearch(false, 0, 200, 300));
      // t=300 达到防抖窗口 → 允许
      expect(true).assertEqual(shouldAllowSearch(false, 0, 300, 300));
    });
  });

// === v2.3 字号调节（设计27，简报16）— TDD RED 先行 ===
import { lineHeightForFontSize, clampFontSize, stepFontSize, parseStoredFontSize,
  locatePageByParagraph, captureReadingAnchor, calcLayoutForScreen, READER_FONT_SIZE_KEY,
  shouldCommitFontSize } from '../../../modules/reader-core/src/main/ets/ReaderLayoutFlow';
import { buildPages, PageState } from '../../../entry/src/main/ets/common/reader/ReaderPageHelper';
import { READER_FONT_MIN, READER_FONT_MAX, READER_FONT_STEP, READER_FONT_DEFAULT }
  from '../../../entry/src/main/ets/common/ui/StyleSpec';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('FontSizeTest', () => {
    // 361x804vp 真机屏幕（ReaderPageLogicTest 已验证的运行时常量）
    const SW = 361;
    const SH = 804;
    const INSET = 36;
    const PAD_H = 12;
    const PAD_TOP = 14;
    const PAD_BOTTOM = 8;
    const INDICATOR = 32;
    const INDENT = 2;

    it('constants_design27_values', 0, () => {
      expect(16).assertEqual(READER_FONT_MIN);
      expect(32).assertEqual(READER_FONT_MAX);
      expect(2).assertEqual(READER_FONT_STEP);
      expect(24).assertEqual(READER_FONT_DEFAULT);
      expect('reader_font_size').assertEqual(READER_FONT_SIZE_KEY);
    });

    it('UT1_layout_charsPerLine_shrinks_whenFontGrows', 0, () => {
      const small = calcLayoutForScreen(SW, SH, INSET, 16, lineHeightForFontSize(16), PAD_H, PAD_TOP, PAD_BOTTOM, INDICATOR);
      const large = calcLayoutForScreen(SW, SH, INSET, 32, lineHeightForFontSize(32), PAD_H, PAD_TOP, PAD_BOTTOM, INDICATOR);
      expect(true).assertEqual(small.charsPerLine > large.charsPerLine);
    });

    it('UT1_layout_linesPerPage_shrinks_whenFontGrows', 0, () => {
      const small = calcLayoutForScreen(SW, SH, INSET, 16, lineHeightForFontSize(16), PAD_H, PAD_TOP, PAD_BOTTOM, INDICATOR);
      const large = calcLayoutForScreen(SW, SH, INSET, 32, lineHeightForFontSize(32), PAD_H, PAD_TOP, PAD_BOTTOM, INDICATOR);
      expect(true).assertEqual(small.linesPerPage > large.linesPerPage);
    });

    it('lineHeight_24_matchesLegacyConstant42', 0, () => {
      // 24 号字行距必须与旧硬编码 LINE_HEIGHT=42 完全一致（向后兼容锚点）
      expect(42).assertEqual(lineHeightForFontSize(24));
      expect(28).assertEqual(lineHeightForFontSize(16));
      expect(56).assertEqual(lineHeightForFontSize(32));
    });

    it('UT3_stepFontSize_bounds_16NoDown_32NoUp', 0, () => {
      expect(16).assertEqual(stepFontSize(16, -READER_FONT_STEP));
      expect(32).assertEqual(stepFontSize(32, READER_FONT_STEP));
      expect(26).assertEqual(stepFontSize(24, READER_FONT_STEP));
      expect(22).assertEqual(stepFontSize(24, -READER_FONT_STEP));
    });

    it('clampFontSize_outOfRangeClamped', 0, () => {
      expect(16).assertEqual(clampFontSize(14));
      expect(32).assertEqual(clampFontSize(34));
      expect(24).assertEqual(clampFontSize(24));
      expect(24).assertEqual(clampFontSize(NaN));
    });

    it('UT5_parseStoredFontSize_invalidFallsBack24', 0, () => {
      expect(24).assertEqual(parseStoredFontSize('abc'));
      expect(24).assertEqual(parseStoredFontSize(''));
      expect(24).assertEqual(parseStoredFontSize('99'));
      expect(24).assertEqual(parseStoredFontSize('8'));
    });

    it('UT5_parseStoredFontSize_validInRange', 0, () => {
      expect(16).assertEqual(parseStoredFontSize('16'));
      expect(24).assertEqual(parseStoredFontSize('24'));
      expect(28).assertEqual(parseStoredFontSize('28'));
      expect(32).assertEqual(parseStoredFontSize('32'));
    });

    it('UT4_persistRoundtrip_set28_reload_readBack28', 0, () => {
      // 写入路径（commitFontSize 松手防抖到期后落盘）: Storage.put(READER_FONT_SIZE_KEY, String(fontSize))
      const written: string = String(stepFontSize(24, 4)); // 24 →+2→ 26 →+2→ 28
      expect('28').assertEqual(written);
      // 模拟重启：新会话 init → Storage.get(READER_FONT_SIZE_KEY, '24') → parseStoredFontSize
      expect(28).assertEqual(parseStoredFontSize(written));
    });

    it('UT_slider_spec_matches_clamp_domain', 0, () => {
      // 常驻字号行 Slider 规格 min16/max32/step2 必须与 clampFontSize 值域一致（简报19）
      expect(16).assertEqual(READER_FONT_MIN);
      expect(32).assertEqual(READER_FONT_MAX);
      expect(2).assertEqual(READER_FONT_STEP);
      // 值域宽度能被步长整除 → 滑杆停点全部落在合法域内
      expect(0).assertEqual((READER_FONT_MAX - READER_FONT_MIN) % READER_FONT_STEP);
      // 每个步进停点 clamp 后不变（Slider 停点 = 合法字号，不需要二次取整）
      for (let v = READER_FONT_MIN; v <= READER_FONT_MAX; v += READER_FONT_STEP) {
        expect(v).assertEqual(clampFontSize(v));
      }
    });

    it('shouldCommitFontSize_false_whenPreviewClampsToCommitted', 0, () => {
      // 提交门：拖动中(Moving)预览值 clamp 后 == 已提交值 → 松手不落盘不重排
      expect(false).assertEqual(shouldCommitFontSize(24, 24));
      expect(false).assertEqual(shouldCommitFontSize(16, 16));
      expect(false).assertEqual(shouldCommitFontSize(32, 32));
      // Slider step=2 停点外不会出现，但半点值也按 clamp 语义守卫
      expect(false).assertEqual(shouldCommitFontSize(15, 16)); // clamp(15)=16
      // NaN 预览 → clamp=24（默认字号）→ 与已提交 24 相同 → 不提交
      expect(false).assertEqual(shouldCommitFontSize(NaN, 24));
    });

    it('shouldCommitFontSize_true_whenPreviewDiffersFromCommitted', 0, () => {
      // 预览值 clamp 后 ≠ 已提交值 → 松手提交（落盘+整章重排+朗读锚点保持）
      expect(true).assertEqual(shouldCommitFontSize(26, 24));
      expect(true).assertEqual(shouldCommitFontSize(22, 24));
      expect(true).assertEqual(shouldCommitFontSize(14, 24)); // clamp(14)=16 ≠ 24
      expect(true).assertEqual(shouldCommitFontSize(34, 24)); // clamp(34)=32 ≠ 24
    });

    it('locatePageByParagraph_mapsGlobalParaToPage', 0, () => {
      expect(0).assertEqual(locatePageByParagraph([], 5));
      expect(0).assertEqual(locatePageByParagraph([0, 3, 6], 0));
      expect(0).assertEqual(locatePageByParagraph([0, 3, 6], 2));
      expect(1).assertEqual(locatePageByParagraph([0, 3, 6], 3));
      expect(1).assertEqual(locatePageByParagraph([0, 3, 6], 5));
      expect(2).assertEqual(locatePageByParagraph([0, 3, 6], 6));
      expect(2).assertEqual(locatePageByParagraph([0, 3, 6], 100));
    });

    it('captureReadingAnchor_localToGlobal', 0, () => {
      const starts: number[] = [0, 3, 6];
      expect(3).assertEqual(captureReadingAnchor(starts, 1, 0));
      expect(5).assertEqual(captureReadingAnchor(starts, 1, 2));
      expect(3).assertEqual(captureReadingAnchor(starts, 1, -1)); // 暂停态 → 页首段
      expect(0).assertEqual(captureReadingAnchor([], 0, 2)); // 空内容 → 0
    });

    it('UT2_relayout_anchorParagraphTextPreserved', 0, () => {
      // 场景：字号变大 → 每页行数变少 → 重排后"正在读的段"必须还在当前页可见且文本不变
      const paras: string[] = [];
      for (let i = 0; i < 12; i++) { paras.push(`第${i}段` + '文'.repeat(88)); }
      // 旧布局（字号16，每页行多段多）
      const la = calcLayoutForScreen(SW, SH, INSET, 16, lineHeightForFontSize(16), PAD_H, PAD_TOP, PAD_BOTTOM, INDICATOR);
      const stateA: PageState = { paragraphs: paras, pageContent: [], pageParaStart: [], totalPages: 0 };
      buildPages(stateA, paras, la.charsPerLine, la.linesPerPage, INDENT);
      expect(true).assertEqual(stateA.totalPages >= 3);
      // 用户正在读：第1页第2段 → 全局段落锚点
      const anchor = captureReadingAnchor(stateA.pageParaStart, 1, 2);
      // 新布局（字号32，每页行少）
      const lb = calcLayoutForScreen(SW, SH, INSET, 32, lineHeightForFontSize(32), PAD_H, PAD_TOP, PAD_BOTTOM, INDICATOR);
      expect(true).assertEqual(lb.linesPerPage < la.linesPerPage);
      const stateB: PageState = { paragraphs: paras, pageContent: [], pageParaStart: [], totalPages: 0 };
      buildPages(stateB, paras, lb.charsPerLine, lb.linesPerPage, INDENT);
      // 段落锚点反查新页码 + 新页内局部段下标
      const newPage = locatePageByParagraph(stateB.pageParaStart, anchor);
      const newLocal = anchor - stateB.pageParaStart[newPage];
      const entries = stateB.pageContent[newPage].split('\n').filter((s: string) => s.length > 0);
      expect(true).assertEqual(newLocal >= 0 && newLocal < entries.length);
      const frag = entries[newLocal];
      const stripped = frag.startsWith('\u3000\u3000') ? frag.slice(2) : frag;
      // 重排后 readingParaIdx 对应文本仍是同一段（段首片段=前缀；跨页续段=中段片段）
      expect(true).assertEqual(paras[anchor].startsWith(stripped) || paras[anchor].includes(stripped));
    });
  });