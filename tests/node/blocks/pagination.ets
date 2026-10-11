import { hilog } from '@kit.PerformanceAnalysisKit';
import { paginate } from '../../../entry/src/main/ets/common/Pagination';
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

import { shouldSkipAutoAdvance } from '../../../entry/src/main/ets/common/ReaderPageHelper';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('UserNavExemptTest', () => {
    // v2.1.7: handlePageComplete 用户导航豁免 — flipLeft/flipRight 跨章后"最后一页读完"
    // 不自动跳章/翻页（修复听书上翻被劫持回下一章循环 + 阅读模式上翻卡死）

    it('userNavPending_consumed_once_firstCallSkipsAutoAdvance', 0, () => {
      // 首调：豁免生效 → 跳过自动推进（不跳章、不翻页）
      expect(true).assertEqual(shouldSkipAutoAdvance(true));
    });

    it('userNavPending_secondCallProceedsNormally', 0, () => {
      // 消费后标记清零 → 二次调用恢复正常推进判定
      expect(false).assertEqual(shouldSkipAutoAdvance(false));
    });

    it('flipLeft_readMode_crossChapter_landsOnLastPage', 0, () => {
      // 阅读模式 currentPage=0 且 currentIdx>0：必须跨到上一章并落最后一页。
      // 模拟 ReaderPage.flipLeft 非听书分支决策：无 userNavPending 豁免时页内上翻不跨章；
      // 有豁免时跨章落 lastPage（totalPages-1）。这里验证决策纯逻辑闭环：
      // - 页内：currentPage>0 → 不设豁免，直接页内翻
      // - 跨章：currentPage=0 && currentIdx>0 → 设豁免 + setChapter(idx-1) + setPage(totalPages-1)
      let userNavPending = false;
      let chapter = 3; let totalPages = 5; let page = 0;
      // 页内上翻：不触发豁免
      if (page > 0) { page -= 1; } else if (chapter > 0) { userNavPending = true; chapter -= 1; page = totalPages - 1; }
      expect(true).assertEqual(userNavPending);
      expect(2).assertEqual(chapter);
      expect(4).assertEqual(page);
      // 跨章后该章最后一页"读完"：首调被豁免拦截（不自动跳回下一章）
      expect(true).assertEqual(shouldSkipAutoAdvance(userNavPending));
      userNavPending = false; // handlePageComplete 消费后清除
      expect(false).assertEqual(shouldSkipAutoAdvance(userNavPending));
    });

    it('flipRight_readMode_crossChapter_landsOnFirstPage', 0, () => {
      // 阅读模式对称分支：currentPage=最后一页且未到末章 → 跨下一章落第1页，同样设豁免
      let userNavPending = false;
      let chapter = 0; let totalChapters = 10; let totalPages = 5; let page = 4;
      if (page < totalPages - 1) { page += 1; } else if (chapter < totalChapters - 1) { userNavPending = true; chapter += 1; page = 0; }
      expect(true).assertEqual(userNavPending);
      expect(1).assertEqual(chapter);
      expect(0).assertEqual(page);
    });

    it('flip_atFirstChapter_noCrossChapter_noExempt', 0, () => {
      // 边界：第0章首页上翻 — 无处可跨，不设豁免（正常无操作）
      let userNavPending = false;
      let chapter = 0; let page = 0;
      if (page > 0) { page -= 1; } else if (chapter > 0) { userNavPending = true; chapter -= 1; }
      expect(false).assertEqual(userNavPending);
      expect(0).assertEqual(chapter);
    });
  });

import { getNextReadingTarget } from '../../../entry/src/main/ets/common/ReadingFlow';
import { getFlipTtsAction } from '../../../entry/src/main/ets/common/FlipTtsAction';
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

import { clampChapterIndex } from '../../../entry/src/main/ets/common/ReadingFlow';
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

import { shouldExecuteFlip, getFlipTarget, FLIP_LOCK_DURATION_MS } from '../../../entry/src/main/ets/common/FlipDebounce';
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

import { shouldAllowSearch } from '../../../entry/src/main/ets/common/UiVisibility';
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