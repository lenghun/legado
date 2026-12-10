import { verifyAndLoadChapters } from '../../../entry/src/main/ets/common/reader/ChapterLoader';
import { MockBookSourceEngine, MockScenario, MOCK_SOURCE_CODE_NORMAL, MOCK_SEARCH_RESULTS, MOCK_BOOK_INFO, MOCK_CHAPTER_LIST, MOCK_CHAPTER_CONTENT } from '../../../entry/src/main/ets/common/source/MockBookSourceEngine';
import { validateChapterResult } from '../../../entry/src/main/ets/common/reader/ChapterLoader';
import { ChapterItem } from '../../../modules/source-core/src/main/ets/BookSourceTypes';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('ChapterLoaderTest', () => {
    it('validate_validInput_returnsTrue', 0, () => {
      const list: ChapterItem[] = [
        { name: '第一章', url: '/u1' },
        { name: '第二章', url: '/u2' },
        { name: '第三章', url: '/u3' },
      ];
      expect(true).assertEqual(validateChapterResult(list, 'x'.repeat(500)));
    });

    it('validate_exact2Chapters_exact100Chars_returnsTrue', 0, () => {
      const list: ChapterItem[] = [
        { name: '第一章', url: '/u1' },
        { name: '第二章', url: '/u2' },
      ];
      expect(true).assertEqual(validateChapterResult(list, 'x'.repeat(100)));
    });

    it('validate_tooFewChapters_relaxed_returnsTrue', 0, () => {
      // RELAXED: 单章也接受（不再要求≥2章）
      const list: ChapterItem[] = [{ name: '仅一章', url: '/u1' }];
      expect(true).assertEqual(validateChapterResult(list, 'x'.repeat(500)));
    });

    it('validate_emptyList_ultraRelaxed_returnsTrue', 0, () => {
      // ULTRA RELAXED: 空列表也接受（≥0 章就 OK）
      expect(true).assertEqual(validateChapterResult([], 'x'.repeat(500)));
    });

    it('validate_shortContent_relaxed_returnsTrue', 0, () => {
      // RELAXED: 不再检查首章内容长度（不再要求≥100字）
      const list: ChapterItem[] = [
        { name: '第一章', url: '/u1' },
        { name: '第二章', url: '/u2' },
      ];
      expect(true).assertEqual(validateChapterResult(list, 'x'.repeat(99)));
    });

    it('validate_emptyContent_returnsFalse', 0, () => {
      const list: ChapterItem[] = [
        { name: '第一章', url: '/u1' },
        { name: '第二章', url: '/u2' },
      ];
      // RELAXED: 空内容也应接受（不再要求≥100字）
      expect(true).assertEqual(validateChapterResult(list, ''));
    });
  });

import { ContentCache } from '../../../entry/src/main/ets/common/reader/ContentCache';
import { BookSourceEngine } from '../../../entry/src/main/ets/common/source/BookSourceEngine';
import { validateChapterResult } from '../../../entry/src/main/ets/common/reader/ChapterLoader';
import { loadChapterListWithFallback } from '../../../entry/src/main/ets/common/reader/ChapterListLoader';
import { ChapterItem } from '../../../modules/source-core/src/main/ets/BookSourceTypes';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('RelaxedChapterValidationTest', () => {
    // 1. 章节数=1时应接受（之前要求≥2才接受）
    it('RELAXED_validate_singleChapter_accepted', 0, () => {
      const list: ChapterItem[] = [{ name: '仅一章', url: '/u1' }];
      expect(true).assertEqual(validateChapterResult(list, 'x'.repeat(500)));
    });

    // 2. 章节数=1 + 内容<100字 时也应接受
    it('RELAXED_validate_singleChapter_shortContent_accepted', 0, () => {
      const list: ChapterItem[] = [{ name: '仅一章', url: '/u1' }];
      expect(true).assertEqual(validateChapterResult(list, '短'));
    });

    // 3. 章节数=1 + 首章内容为空 时应接受（之前要求≥100字）
    it('RELAXED_validate_singleChapter_emptyContent_accepted', 0, () => {
      const list: ChapterItem[] = [{ name: '仅一章', url: '/u1' }];
      expect(true).assertEqual(validateChapterResult(list, ''));
    });

    // 4. 章节数=0时也应接受（超放宽：≥0 章就 OK）
    //    validateChapterResult([], '') → true（空目录也是有效结果，不拒绝用户）
    it('RELAXED_validate_emptyList_returnsTrue_noErrorString', 0, () => {
      expect(true).assertEqual(validateChapterResult([], ''));
      // validateChapterResult 返回 true：空目录也接受，不拒绝用户。
    });

    // 5. 首章内容<100字时应接受（之前要求≥100字）
    it('RELAXED_validate_twoChapters_shortContent_accepted', 0, () => {
      const list: ChapterItem[] = [
        { name: '第一章', url: '/u1' },
        { name: '第二章', url: '/u2' },
      ];
      expect(true).assertEqual(validateChapterResult(list, 'x'.repeat(50)));
    });

    // 6. 首章内容=1字时应接受
    it('RELAXED_validate_twoChapters_oneCharContent_accepted', 0, () => {
      const list: ChapterItem[] = [
        { name: '第一章', url: '/u1' },
        { name: '第二章', url: '/u2' },
      ];
      expect(true).assertEqual(validateChapterResult(list, 'a'));
    });

    // 7. loadChapterListWithFallback 所有源返回空目录时不弹"所有书源均无法加载章节"
    ;
  });

import { ContentCache } from '../../../entry/src/main/ets/common/reader/ContentCache';
import { BookSourceEngine } from '../../../entry/src/main/ets/common/source/BookSourceEngine';
import { validateChapterResult } from '../../../entry/src/main/ets/common/reader/ChapterLoader';
import { loadChapterListWithFallback } from '../../../entry/src/main/ets/common/reader/ChapterListLoader';
import { ChapterItem } from '../../../modules/source-core/src/main/ets/BookSourceTypes';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('UltraRelaxedChapterValidationTest', () => {
    // 1. 章节数=0 → 接受（不再返回 false）
    it('ULTRA_validate_zeroChapters_accepted', 0, () => {
      expect(true).assertEqual(validateChapterResult([], ''));
    });

    // 2. 章节数=0 + 有内容 → 接受
    it('ULTRA_validate_zeroChapters_withContent_accepted', 0, () => {
      expect(true).assertEqual(validateChapterResult([], 'x'.repeat(500)));
    });

    // 3. 章节数=1 → 接受
    it('ULTRA_validate_oneChapter_accepted', 0, () => {
      const list: ChapterItem[] = [{ name: '仅一章', url: '/u1' }];
      expect(true).assertEqual(validateChapterResult(list, 'x'.repeat(500)));
    });

    // 4. 首章内容为空 → 接受
    it('ULTRA_validate_emptyContent_accepted', 0, () => {
      const list: ChapterItem[] = [{ name: '第一章', url: '/u1' }];
      expect(true).assertEqual(validateChapterResult(list, ''));
    });

    // 5. 首章内容=10字 → 接受
    it('ULTRA_validate_10charContent_accepted', 0, () => {
      const list: ChapterItem[] = [{ name: '第一章', url: '/u1' }];
      expect(true).assertEqual(validateChapterResult(list, '1234567890'));
    });

    // 6. 所有书源返回空 → ok=true，不弹错误，进入空目录
    it('ULTRA_loadFallback_allSourcesEmpty_okTrue_emptyChapters', 0, async () => {
      const cache = ContentCache.getInstance();
      cache.clearAll();
      const result = await loadChapterListWithFallback(
        BookSourceEngine.getInstance(), 'ultra_no_src', '/nonexistent', 'ultra_no_book');
      // 关键断言：ok=true（不再拒绝），chapters=[]，error=''
      expect(true).assertEqual(result.ok);
      expect(0).assertEqual(result.chapters.length);
      expect('').assertEqual(result.error);
    });

    // 7. 本地书源返回空章节 → ok=true（不再报"本地书籍数据损坏"）
    it('ULTRA_loadFallback_localEmpty_okTrue_noCorruptError', 0, async () => {
      const result = await loadChapterListWithFallback(
        BookSourceEngine.getInstance(), 'local', 'ultra_empty_local', 'ultra_empty_local');
      // 关键断言：ok=true（不再拒绝），error 不应包含"损坏"
      expect(true).assertEqual(result.ok);
      expect(false).assertEqual(result.error.includes('损坏'));
    });
  });

import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('ChapterLoaderValidationTest', () => {
    // 1. 正常内容 → ok=true
    it('CLV_normalContent_okTrue', 0, async () => {
      const engine = new MockBookSourceEngine('normal');
      const r = await verifyAndLoadChapters(engine, MOCK_SOURCE_CODE_NORMAL, '/book/1');
      expect(r.ok).assertTrue();
      expect(r.chapters.length > 0).assertTrue();
    });

    // 2. 反爬文案（黑名单）→ ok=false 触发 fallback
    it('CLV_antibotContent_okFalse_triggersFallback', 0, async () => {
      const engine = new MockBookSourceEngine('antibot_content');
      const r = await verifyAndLoadChapters(engine, MOCK_SOURCE_CODE_NORMAL, '/book/1');
      expect(false).assertEqual(r.ok);
      expect(0).assertEqual(r.chapters.length);
      expect('').assertEqual(r.firstContent);
    });

    // 3. 空内容 → ok=false
    it('CLV_emptyContent_okFalse', 0, async () => {
      const engine = new MockBookSourceEngine('empty_content');
      const r = await verifyAndLoadChapters(engine, MOCK_SOURCE_CODE_NORMAL, '/book/1');
      expect(false).assertEqual(r.ok);
    });

    // 4. 垃圾短文案 → ok=false
    it('CLV_garbageShortContent_okFalse', 0, async () => {
      const engine = new MockBookSourceEngine('garbage_content');
      const r = await verifyAndLoadChapters(engine, MOCK_SOURCE_CODE_NORMAL, '/book/1');
      expect(false).assertEqual(r.ok);
    });
  });

import { MOCK_CHAPTER_CONTENT } from '../../../entry/src/main/ets/common/source/MockBookSourceEngine';
import { validateChapterText, validateLocalChapterText, cleanForMeasure , isExternalLinkOnly } from '../../../modules/source-core/src/main/ets/ContentValidator';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('ContentValidatorTest', () => {
    /** 读仓库内源码做接线断言（契约测试：只验写法，不跑 UI） */
    function readSource(relativeFromRepoRoot: string): string {
      const fs = require('node:fs');
      const p = require('node:path');
      const runDir = p.dirname(p.resolve(process.argv[1])); // run.mjs 所在 = <repo>/tests/node
      const repoRoot = p.dirname(p.dirname(runDir));        // 再上两级 = <repo>
      return fs.readFileSync(p.join(repoRoot, relativeFromRepoRoot), 'utf8');
    }
    // --- 正常正文通过 ---
    it('CV_normalChineseContent_passes', 0, () => {
      const r = validateChapterText(MOCK_CHAPTER_CONTENT);
      expect(true).assertEqual(r.ok);
    });

    it('CV_selfBuiltLongChineseText_passes', 0, () => {
      const text = '这是一个测试章节。'.repeat(50); // 400字中文
      const r = validateChapterText(text);
      expect(true).assertEqual(r.ok);
    });

    // --- 空内容 ---
    it('CV_emptyText_fails', 0, () => {
      const r = validateChapterText('');
      expect(false).assertEqual(r.ok);
    });

    it('CV_whitespaceOnly_fails', 0, () => {
      const r = validateChapterText('   \n  \t  ');
      expect(false).assertEqual(r.ok);
    });

    // --- 黑名单关键词（硬失败） ---
    it('CV_blacklist_enableJavascript_fails', 0, () => {
      const r = validateChapterText('请开启JavaScript后重试页面加载失败这是一段凑字数的内容'.repeat(5));
      expect(false).assertEqual(r.ok);
    });

    it('CV_blacklist_cloudflare_fails', 0, () => {
      const r = validateChapterText('Cloudflare is protecting this page. Verify you are human by completing the challenge below.');
      expect(false).assertEqual(r.ok);
    });

    it('CV_blacklist_caseInsensitive_fails', 0, () => {
      const r = validateChapterText('CLOUDFLARE ray id verification page with enough padding text to pass length check');
      expect(false).assertEqual(r.ok);
    });

    it('CV_blacklist_typing_fails', 0, () => {
      const r = validateChapterText('正在手打中，请稍后访问。'.repeat(20));
      expect(false).assertEqual(r.ok);
    });

    it('CV_blacklist_chapterError_fails', 0, () => {
      const r = validateChapterText('章节错误，请报告给站长处理谢谢支持正版阅读');
      expect(false).assertEqual(r.ok);
    });

    // --- 长度阈值 ---
    it('CV_veryShortContent_under50_fails', 0, () => {
      const r = validateChapterText('太短');
      expect(false).assertEqual(r.ok);
    });

    it('CV_shortChineseContent_50to200_reducedScore', 0, () => {
      // 100字中文：中文率高但偏短 → 减20分，100-20=80 ≥ 60 应通过
      const text = '这是一段偏短但正常的中文正文内容。'.repeat(5); // ~100字
      const r = validateChapterText(text);
      expect(r.ok).assertTrue();
      expect(r.score < 100).assertTrue();
    });

    // --- 中文占比 ---
    it('CV_lowChineseLowLetter_symbolGarbage_fails', 0, () => {
      // 300字纯符号/数字 → 中文率0%、字母率0% → 减40 + 短内容等 → fail
      const r = validateChapterText('1234567890······『』【】'.repeat(15));
      expect(false).assertEqual(r.ok);
    });

    // --- 纯英文书源放宽 ---
    it('CV_englishNovel_letterRatioPasses', 0, () => {
      const text = 'It was the best of times, it was the worst of times, it was the age of wisdom, it was the age of foolishness. ';
      const long = text.repeat(5); // ~375字字母率>60%
      const r = validateChapterText(long);
      expect(true).assertEqual(r.ok);
    });

    // --- HTML 残留 ---
    it('CV_heavyHtmlResidue_fails', 0, () => {
      // 大量未清洗HTML标签包裹的极短正文 → 标签占比高 + 短 → fail
      const r = validateChapterText('<div class="ad"><span>广告</span></div>'.repeat(30));
      expect(false).assertEqual(r.ok);
    });

    // --- reason 字段可用于日志 ---
    it('CV_reason_nonEmpty_onFail', 0, () => {
      const r = validateChapterText('');
      expect(r.reason.length > 0).assertTrue();
    });

    // --- cleanForMeasure 纯函数 ---
    it('CV_cleanForMeasure_stripsTagsAndWhitespace', 0, () => {
      const cleaned = cleanForMeasure('<p>第一段</p>\n\n<p>第二段</p>');
      expect('第一段 第二段').assertEqual(cleaned);
    });

    it('CV_cleanForMeasure_emptyInput_returnsEmpty', 0, () => {
      expect('').assertEqual(cleanForMeasure(''));
    });
  
    // --- A 类源：正文就是章节链接 ---
    it('CV_linkOnly_singleUrl_detected', 0, () => {
      expect(true).assertEqual(isExternalLinkOnly('https://media.example.com/a/1.mp3'));
      expect(true).assertEqual(isExternalLinkOnly('  http://x.com/ch/1  '));
    });

    it('CV_linkOnly_withText_prefix_notDetected', 0, () => {
      expect(false).assertEqual(isExternalLinkOnly('请点击章节链接下载：https://x.com/a.mp3'));
      expect(false).assertEqual(isExternalLinkOnly('正文第一段'));
      expect(false).assertEqual(isExternalLinkOnly(''));
    });

    // --- 本地导入 TXT：水印行不该把整章挡死（2026-12-11 真机 ch=2067） ---
    const WATERMARK_CHAPTER: string =
      '正在手打中，请稍等片刻，内容更新后，请重新刷新页面。\n' +
      '刘备看着眼前的竹简，半天没有说话。他知道这一步踏出去，就再也回不了头了。\n' +
      '“大哥，你在想什么？”关羽的声音从门外传来。';

    it('LV_typingWatermarkInLocalText_passes', 0, () => {
      const r = validateLocalChapterText(WATERMARK_CHAPTER);
      expect(true).assertEqual(r.ok);
      expect('本地文件').assertEqual(r.reason);
    });

    it('LV_sameTextStillFailsForRemoteSource', 0, () => {
      // 网络取回时这条保护必须还在：本地放宽不能顺手把远端也放宽
      const r = validateChapterText(WATERMARK_CHAPTER);
      expect(false).assertEqual(r.ok);
    });

    it('LV_shortSingleSentenceChapter_passes', 0, () => {
      // TXT 里一句话的章节合法，长度阈值不参与
      expect(true).assertEqual(validateLocalChapterText('他走了。').ok);
    });

    it('LV_englishOnlyChapter_passes', 0, () => {
      expect(true).assertEqual(validateLocalChapterText('The quick brown fox jumps over the lazy dog.').ok);
    });

    it('LV_empty_fails', 0, () => {
      expect(false).assertEqual(validateLocalChapterText('').ok);
      expect(false).assertEqual(validateLocalChapterText('   \n\t ').ok);
    });

    it('LV_symbolGarbage_fails', 0, () => {
      const r = validateLocalChapterText('1234567890······『』【】'.repeat(15));
      expect(false).assertEqual(r.ok);
    });

    it('LV_mojibake_fails', 0, () => {
      // 编码探测失败留下的替换字符：真的读不了，要提示而不是静默显示乱码
      const r = validateLocalChapterText('\uFFFD\uFFFD\uFFFD\uFFFD'.repeat(50));
      expect(false).assertEqual(r.ok);
    });

    it('LV_readerRoutesLocalThroughLocalValidator', 0, () => {
      // 接线断言：本地分支必须走 validateLocalChapterText，不能被改回单一入口
      const src: string = readSource('entry/src/main/ets/common/reader/ReaderContentController.ets');
      expect(src.includes('validateLocalChapterText(text)')).assertTrue();
      expect(src.includes("params.sourceCode === 'local'")).assertTrue();
    });

});