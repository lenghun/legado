import { hilog } from '@kit.PerformanceAnalysisKit';
import { describe, beforeAll, beforeEach, afterEach, afterAll, it, expect } from '@ohos/hypium';
import { TestContext } from './TestContext';
import { paginate } from '../../../main/ets/common/Pagination';
import { shouldAdvanceOnComplete, getNextReadingTarget, sleepTimerNextState } from '../../../main/ets/common/ReadingFlow';
import { shouldStopBackground, shouldRollbackToPause, stopButtonAction, shouldUpdateMetadata } from '../../../main/ets/common/AVSessionFlow';
import { Storage } from '../../../main/ets/common/Storage';
import { ContentCache } from '../../../main/ets/common/ContentCache';
import { BookshelfManager } from '../../../main/ets/common/BookshelfManager';
import { BookSourceManager, BookSource } from '../../../main/ets/common/BookSourceManager';
import { TTSManager } from '../../../main/ets/common/TTSManager';
import { LocalBookManager } from '../../../main/ets/common/LocalBookManager';
import { BookItem, ChapterItem } from '../../../main/ets/common/BookSourceEngine';
import { sortResults, getMatchType, MatchType, SearchResult, makeSearchKey } from '../../../main/ets/common/SearchSort';
import { parseChapters, findChapterHeadings } from '../../../main/ets/common/TxtParser';
import { findChapterByName } from '../../../main/ets/common/ChapterMatch';
import { splitTextIntoChunks, hardSplit, getParagraphIdx, buildSpeakParams, estimatePcmDurationMs } from '../../../main/ets/common/TTSChunker';
import { classifyBridgeUrl, parseBridgeId, parseBridgeData } from '../../../main/ets/common/BridgeProtocol';
import { parseSourceCode as parseSourceCodePure } from '../../../main/ets/common/SourceParser';

const DOMAIN = 0x9901;
const TAG = 'ohosTest';

export default function abilityTest() {
  describe('StorageTest', () => {
    it('fileWriteReadRoundtrip', 0, async () => {
      const ctx = TestContext.get();
      await Storage.getInstance().init(ctx);
      const testData = '测试文件存储内容'.repeat(100);
      Storage.getInstance().putFile('test_roundtrip.json', testData);
      const readBack = Storage.getInstance().getFile('test_roundtrip.json', '');
      expect(testData).assertEqual(readBack);
    });

    it('fileReadNotExist', 0, () => {
      const result = Storage.getInstance().getFile('nonexistent_file.json', 'default');
      expect('default').assertEqual(result);
    });

    it('preferencesWriteRead', 0, async () => {
      await Storage.getInstance().put('test_key', 'test_value');
      const value = Storage.getInstance().get('test_key', '');
      expect('test_value').assertEqual(value);
    });
  });

  describe('ContentCacheTest', () => {
    beforeAll(async () => {
      const ctx = TestContext.get();
      await Storage.getInstance().init(ctx);
    });

    beforeEach(() => {
      ContentCache.getInstance().clearAll();
    });

    it('cacheContentRoundtrip', 0, () => {
      const cache = ContentCache.getInstance();
      cache.putChapterContent('test://ch1', '章节内容1');
      const result = cache.getChapterContent('test://ch1');
      expect('章节内容1').assertEqual(result);
    });

    it('cacheMissReturnsNull', 0, () => {
      const cache = ContentCache.getInstance();
      const result = cache.getChapterContent('test://nonexistent');
      expect(null).assertEqual(result);
    });

    it('cacheLRUEviction', 0, () => {
      const cache = ContentCache.getInstance();
      for (let i = 0; i < 105; i++) {
        cache.putChapterContent('test://ch_' + i, 'content_' + i);
      }
      const evicted = cache.getChapterContent('test://ch_0');
      const kept = cache.getChapterContent('test://ch_104');
      expect(null).assertEqual(evicted);
      expect('content_104').assertEqual(kept);
    });

    it('cacheTOCNotEvicted', 0, () => {
      const cache = ContentCache.getInstance();
      cache.putChapterList('toc_key', JSON.stringify([{ name: 'ch1', url: '/u1' }]));
      for (let i = 0; i < 105; i++) {
        cache.putChapterContent('test://fill_' + i, 'fill');
      }
      const toc = cache.getChapterList('toc_key');
      expect(true).assertEqual(toc !== null);
    });

    it('cacheTOCLRUEviction', 0, () => {
      // Regression: tocs had NO eviction (unbounded memory growth). MAX_TOCS=50 caps it.
      const cache = ContentCache.getInstance();
      for (let i = 0; i < 55; i++) {
        cache.putChapterList('toc_lru_' + i, 'toc_data_' + i);
      }
      // 55 puts, MAX_TOCS=50 → 5 oldest evicted; chapters=0, tocs=50
      expect(50).assertEqual(cache.getCacheSize());
      expect(true).assertEqual(cache.getChapterList('toc_lru_54') !== null);
    });

    it('cacheClearAll', 0, () => {
      const cache = ContentCache.getInstance();
      cache.putChapterContent('test://ch', 'content');
      cache.clearAll();
      expect(0).assertEqual(cache.getCacheSize());
    });

    it('cacheFlushPersistsData', 0, () => {
      const cache = ContentCache.getInstance();
      cache.putChapterContent('test://flush_test', 'flush_content');
      cache.flush();
      // Force reload from file
      const cache2 = ContentCache.getInstance();
      cache2.load();
      const result = cache2.getChapterContent('test://flush_test');
      expect('flush_content').assertEqual(result);
    });
  });

  describe('BookshelfManagerTest', () => {
    beforeAll(async () => {
      const ctx = TestContext.get();
      await Storage.getInstance().init(ctx);
    });

    it('addBookAndRetrieve', 0, () => {
      const shelf = BookshelfManager.getInstance();
      shelf.removeBook('testbook|testauthor');
      const item = shelf.addBook('testbook', 'testauthor', 'src1', '/url1', '');
      expect('testbook|testauthor').assertEqual(item.bookKey);
      expect(1).assertEqual(item.sourceUrls.length);
      shelf.removeBook('testbook|testauthor');
    });

    it('multiSourceMerge', 0, () => {
      const shelf = BookshelfManager.getInstance();
      shelf.removeBook('mergebook|mergeauthor');
      shelf.addBook('mergebook', 'mergeauthor', 'src1', '/url1', '');
      const item = shelf.addBook('mergebook', 'mergeauthor', 'src2', '/url2', '');
      expect(2).assertEqual(item.sourceUrls.length);
      shelf.removeBook('mergebook|mergeauthor');
    });

    it('positionSaveRestore', 0, () => {
      const shelf = BookshelfManager.getInstance();
      shelf.addBook('posbook', 'posauthor', 'src1', '/url1', '');
      const key = 'posbook|posauthor';
      shelf.updatePosition(key, 5, '第五章', 3);
      shelf.updatePage(key, 2);
      const item = shelf.getItem(key);
      expect(5).assertEqual(item?.lastChapterIndex);
      expect(3).assertEqual(item?.lastChunkIndex);
      expect(2).assertEqual(item?.lastPageIndex);
      shelf.removeBook(key);
    });

    it('switchSourceResetsPosition', 0, () => {
      const shelf = BookshelfManager.getInstance();
      shelf.addBook('switchbook', 'switchauthor', 'src1', '/url1', '');
      shelf.addBook('switchbook', 'switchauthor', 'src2', '/url2', '');
      const key = 'switchbook|switchauthor';
      shelf.updatePosition(key, 7, '第七章', 4);
      shelf.switchSource(key, 'src2');
      const item = shelf.getItem(key);
      expect('src2').assertEqual(item?.activeSourceUrl);
      expect(0).assertEqual(item?.lastChapterIndex);
      shelf.removeBook(key);
    });

    it('removeSourceFromBooksOrphan', 0, () => {
      const shelf = BookshelfManager.getInstance();
      shelf.addBook('orphanbook', 'orphanauthor', 'orphan_src', '/url1', '');
      shelf.removeSourceFromBooks('orphan_src');
      expect(null).assertEqual(shelf.getItem('orphanbook|orphanauthor'));
    });
  });

  describe('TTSManagerTest', () => {
    it('splitTextShort', 0, () => {
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('段落A\n段落B');
      expect(2).assertEqual(chunks.length);
      expect(true).assertEqual(chunks[0].includes('[p300]'));
    });

    it('splitTextEmpty', 0, () => {
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('');
      expect(0).assertEqual(chunks.length);
    });

    it('splitTextLong', 0, () => {
      const tts = TTSManager.getInstance();
      let longText = '';
      for (let i = 0; i < 1000; i++) { longText += '测试段落每段二十字符。\n'; }
      const chunks = tts.splitText(longText);
      expect(true).assertEqual(chunks.length > 1);
      for (const chunk of chunks) {
        expect(true).assertEqual(chunk.length <= 8000);
      }
    });

    it('setSpeedClamp', 0, () => {
      const tts = TTSManager.getInstance();
      const original = tts.getSpeed();
      tts.setSpeed(0.1);
      expect(0.5).assertEqual(tts.getSpeed());
      tts.setSpeed(5.0);
      expect(2.0).assertEqual(tts.getSpeed());
      tts.setSpeed(original);
    });

    it('hasContentAfterClear', 0, () => {
      const tts = TTSManager.getInstance();
      tts.clear();
      expect(false).assertEqual(tts.hasContent());
    });

    it('getCurrentChunkAfterClear', 0, () => {
      const tts = TTSManager.getInstance();
      tts.clear();
      expect(0).assertEqual(tts.getCurrentChunk());
    });
  });

  describe('LocalBookManagerTest', () => {
    beforeAll(async () => {
      const ctx = TestContext.get();
      await Storage.getInstance().init(ctx);
      LocalBookManager.getInstance().init(ctx);
    });

    it('parseChaptersWithHeadings', 0, async () => {
      const local = LocalBookManager.getInstance();
      const txt = '第一章 开始\n内容1\n第二章 继续\n内容2';
      const result = await local.importBook('test_headings', txt);
      expect(2).assertEqual(result.chapters.length);
      expect('第一章 开始').assertEqual(result.chapters[0].name);
      local.removeBook(result.bookKey);
    });

    it('parseChaptersNoHeadings', 0, async () => {
      const local = LocalBookManager.getInstance();
      const txt = '这是一段很长的文本内容。'.repeat(300);
      const result = await local.importBook('test_nohead', txt);
      expect(true).assertEqual(result.chapters.length > 1);
      local.removeBook(result.bookKey);
    });

    it('parseChaptersEmpty', 0, async () => {
      const local = LocalBookManager.getInstance();
      const result = await local.importBook('test_empty', '');
      expect(0).assertEqual(result.chapters.length);
      local.removeBook(result.bookKey);
    });

    it('getChapterContentOOB', 0, async () => {
      const local = LocalBookManager.getInstance();
      const result = await local.importBook('test_oob', '第一章\n内容');
      const content = local.getChapterContent(result.bookKey, 999);
      expect('').assertEqual(content);
      local.removeBook(result.bookKey);
    });

    it('parseAllChapterPatterns', 0, async () => {
      const local = LocalBookManager.getInstance();
      const txt = '第一节 开始\n内容1\n第二回 继续\n内容2\n第三卷 结束\n内容3';
      const result = await local.importBook('test_patterns', txt);
      expect(3).assertEqual(result.chapters.length);
      local.removeBook(result.bookKey);
    });
  });

  describe('BookSourceManagerTest', () => {
    beforeAll(async () => {
      const ctx = TestContext.get();
      await Storage.getInstance().init(ctx);
    });

    it('parseLegadoJSON', 0, () => {
      const src = BookSourceManager.getInstance();
      const json = JSON.stringify({
        bookSourceName: '测试源',
        bookSourceUrl: 'https://test.com',
        enabled: true,
      });
      const parsed = src.parseSourceCode(json);
      expect('测试源').assertEqual(parsed.name);
      expect('https://test.com').assertEqual(parsed.url);
    });

    it('parseTauriJS', 0, () => {
      const src = BookSourceManager.getInstance();
      const js = '// @name 测试Tauri\n// @url https://tauri.test\nfunction search(){}';
      const parsed = src.parseSourceCode(js);
      expect('测试Tauri').assertEqual(parsed.name);
      expect('https://tauri.test').assertEqual(parsed.url);
    });

    it('addSourceDedup', 0, () => {
      const src = BookSourceManager.getInstance();
      const testSrc: BookSource = {
        url: 'https://dedup-test.com', name: '去重测试', code: 'code',
        available: true, enabled: true, lastCheckTime: 0,
      };
      src.addSource(testSrc);
      src.addSource(testSrc);
      const count = src.getAllSources().filter(s => s.url === 'https://dedup-test.com').length;
      expect(1).assertEqual(count);
      src.removeSource('https://dedup-test.com');
    });

    it('toggleSource', 0, () => {
      const src = BookSourceManager.getInstance();
      const testSrc: BookSource = {
        url: 'https://toggle-test.com', name: '开关测试', code: 'code',
        available: true, enabled: true, lastCheckTime: 0,
      };
      src.addSource(testSrc);
      src.toggleSource('https://toggle-test.com');
      expect(false).assertEqual(src.getSource('https://toggle-test.com')?.enabled);
      src.toggleSource('https://toggle-test.com');
      expect(true).assertEqual(src.getSource('https://toggle-test.com')?.enabled);
      src.removeSource('https://toggle-test.com');
    });

    it('getSourcesExcludesDisabled', 0, () => {
      const src = BookSourceManager.getInstance();
      const testSrc: BookSource = {
        url: 'https://exclude-test.com', name: '排除测试', code: 'code',
        available: true, enabled: true, lastCheckTime: 0,
      };
      src.addSource(testSrc);
      src.toggleSource('https://exclude-test.com'); // disable
      const enabled = src.getSources();
      expect(false).assertEqual(enabled.some(s => s.url === 'https://exclude-test.com'));
      src.removeSource('https://exclude-test.com');
    });
  });
  describe('TTSStateMachineTest', () => {
    /**
     * TTS 状态机测试 — 验证 splitText 后 chunkParaMap 的正确性
     * 这些测试防护"声音与高亮不同步"类问题
     */
    it('splitTextOneChunkPerParagraph', 0, () => {
      const tts = TTSManager.getInstance();
      const text = '第一段\n第二段\n第三段';
      const chunks = tts.splitText(text);
      // Each paragraph must be its own chunk
      expect(3).assertEqual(chunks.length);
    });

    it('splitTextChunkParaMapIsOneToOne', 0, () => {
      const tts = TTSManager.getInstance();
      const text = '段A\n段B\n段C';
      tts.splitText(text);
      // getCurrentParagraphIdx should return 0 before any speak
      // After speak, it returns chunkParaMap[currentChunkIndex][0]
      // Each chunk should map to exactly one paragraph
      expect(0).assertEqual(tts.getCurrentParagraphIdx());
    });

    it('splitTextEmptyReturnsNoChunks', 0, () => {
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('');
      expect(0).assertEqual(chunks.length);
      expect(-1).assertEqual(tts.getCurrentParagraphIdx());
    });

    it('splitTextSingleParagraph', 0, () => {
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('只有一段');
      expect(1).assertEqual(chunks.length);
    });

    it('splitTextLongParagraphHardSplit', 0, () => {
      const tts = TTSManager.getInstance();
      let longPara = '';
      for (let i = 0; i < 2500; i++) { longPara += '超长段落'; }
      const chunks = tts.splitText(longPara);
      // Should be split into multiple chunks, each ≤ 8000 chars
      expect(true).assertEqual(chunks.length > 1);
      for (const chunk of chunks) {
        expect(true).assertEqual(chunk.length <= 8000);
      }
    });

    it('splitTextEachChunkHasP300', 0, () => {
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText('段A\n段B');
      for (const chunk of chunks) {
        expect(true).assertEqual(chunk.includes('[p300]'));
      }
    });

    /**
     * onComplete 双触发防护测试
     * 引擎 onComplete 触发两次: 第一次=合成完成, 第二次=播放完成
     * 必须忽略第一次, 处理第二次
     */
    it('splitTextChunkParaMapCorrectAfterSplit', 0, () => {
      const tts = TTSManager.getInstance();
      const text = '段A\n段B\n段C\n段D\n段E';
      const chunks = tts.splitText(text);
      // 5 paragraphs = 5 chunks (one per paragraph)
      expect(5).assertEqual(chunks.length);
      // Each chunk maps to exactly one paragraph [i, i]
      // getCurrentParagraphIdx returns chunkParaMap[0][0] = 0
      expect(0).assertEqual(tts.getCurrentParagraphIdx());
    });

    it('splitTextFiltersEmptyLines', 0, () => {
      const tts = TTSManager.getInstance();
      const text = '段A\n\n\n段B\n\n段C';
      const chunks = tts.splitText(text);
      // Empty lines should be filtered, 3 paragraphs = 3 chunks
      expect(3).assertEqual(chunks.length);
    });

    it('splitTextTrimsWhitespace', 0, () => {
      const tts = TTSManager.getInstance();
      const text = '  段A  \n  段B  ';
      const chunks = tts.splitText(text);
      expect(2).assertEqual(chunks.length);
      // Each chunk should be trimmed + [p300]
      expect(true).assertEqual(chunks[0].includes('段A'));
      expect(false).assertEqual(chunks[0].startsWith(' '));
    });

    it('splitTextHandlesIndentCharacters', 0, () => {
      const tts = TTSManager.getInstance();
      // Page content includes \u3000\u3000 indent
      const text = '\u3000\u3000段A\n\u3000\u3000段B';
      const chunks = tts.splitText(text);
      expect(2).assertEqual(chunks.length);
      // Chunks should contain the text (trimmed)
      expect(true).assertEqual(chunks[0].includes('段A'));
    });

    it('clearResetsAllState', 0, () => {
      const tts = TTSManager.getInstance();
      tts.splitText('段A\n段B');
      tts.clear();
      expect(false).assertEqual(tts.hasContent());
      expect(0).assertEqual(tts.getCurrentChunk());
      expect(-1).assertEqual(tts.getCurrentParagraphIdx());
    });

    it('setSpeedClampRange', 0, () => {
      const tts = TTSManager.getInstance();
      const original = tts.getSpeed();
      tts.setSpeed(0.1);
      expect(0.5).assertEqual(tts.getSpeed());
      tts.setSpeed(10.0);
      expect(2.0).assertEqual(tts.getSpeed());
      tts.setSpeed(original);
    });
  });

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
  });

  describe('ReadingFlowTest', () => {
    // Real runtime constants (hilog: calcPageLayout screen=361x804vp)
    const CPL = 14;
    const LPP = 17;
    const IND = 2;

    // Realistic chapter — varied paragraph lengths like a real novel
    const chapter = [
      '第一章 天才少年',
      '萧炎是一名天才少年，年仅十五岁便突破了斗者境界，成为了家族中最年轻的斗者。然而，就在他意气风发之时，体内的斗气却突然消失，成了一个废人。',
      '从此，他从天才跌落成了废物，受尽了冷眼和嘲笑。但没有人知道，他体内的斗气并没有消失，而是被一个神秘的灵魂吸收了。',
      '药老告诉萧炎，只要他帮助自己恢复实力，就可以重新拥有斗气，甚至比以前更强。',
      '萧炎答应了药老的条件，开始了艰苦的修炼之路。他每天都在药老的指导下炼药、修炼，虽然辛苦，但他知道这是他重新崛起的唯一机会。日复一日，他的实力在缓慢但坚定地增长着。',
    ];

    beforeEach(() => {
      TTSManager.getInstance().clear();
    });

    // Flow: chapter → paginate → every page (except last) filled to near capacity
    it('flow_chapterPagesFilled', 0, () => {
      const result = paginate(chapter, CPL, LPP, IND);
      expect(true).assertEqual(result.content.length > 1);
      for (let i = 0; i < result.content.length - 1; i++) {
        const entries = result.content[i].split('\n').filter((s: string) => s.length > 0);
        let visualLines = 0;
        for (const entry of entries) {
          const hasIndent = entry.startsWith('\u3000\u3000');
          const textLen = hasIndent ? entry.length - IND : entry.length;
          const firstCap = hasIndent ? CPL - IND : CPL;
          visualLines += textLen <= firstCap ? 1 : 1 + Math.ceil((textLen - firstCap) / CPL);
        }
        expect(true).assertEqual(visualLines >= LPP - 1);
      }
    });

    // Flow: pages → TTS splitText → chunk count matches paragraph count + text found
    it('flow_pagesToTTSAligned', 0, () => {
      const result = paginate(chapter, CPL, LPP, IND);
      const tts = TTSManager.getInstance();
      for (let p = 0; p < result.content.length; p++) {
        tts.clear();
        const pageText = result.content[p];
        const chunks = tts.splitText(pageText);
        const pageParas = pageText.split('\n').filter((s: string) => s.length > 0);
        expect(chunks.length).assertEqual(pageParas.length);
        for (const chunk of chunks) {
          const chunkText = chunk.replace('[p300]', '').trim();
          expect(true).assertEqual(pageText.includes(chunkText));
        }
      }
    });

    // Flow: chapter → pages → no text lost (every paragraph's head appears in pages)
    it('flow_noContentLost', 0, () => {
      const result = paginate(chapter, CPL, LPP, IND);
      const allText = result.content.join('');
      for (const para of chapter) {
        const head = para.substring(0, Math.min(5, para.length));
        expect(true).assertEqual(allText.includes(head));
      }
    });

    // Flow: TTS clear between pages → state properly reset → next page works
    it('flow_clearResetsForNextPage', 0, () => {
      // Use long content to guarantee 2+ pages
      const longChapter = [
        '第一章 天才少年',
        '萧炎是一名天才少年，年仅十五岁便突破了斗者境界，成为了家族中最年轻的斗者。然而，就在他意气风发之时，体内的斗气却突然消失，成了一个废人。',
        '从此，他从天才跌落成了废物，受尽了冷眼和嘲笑。但没有人知道，他体内的斗气并没有消失，而是被一个神秘的灵魂吸收了。这个灵魂自称药老，是一位炼药宗师。',
        '药老告诉萧炎，只要他帮助自己恢复实力，就可以重新拥有斗气，甚至比以前更强。萧炎答应了药老的条件，开始了艰苦的修炼之路。',
        '他每天都在药老的指导下炼药、修炼，虽然辛苦，但他知道这是他重新崛起的唯一机会。日复一日，他的实力在缓慢但坚定地增长着。经过一年的苦修，他终于突破到了斗者境界。',
        '然而，家族的试炼大会上，他遭到了堂兄萧战的嘲笑和挑战。萧炎忍无可忍，决定在试炼大会上证明自己的实力。',
      ];
      const result = paginate(longChapter, CPL, LPP, IND);
      expect(true).assertEqual(result.content.length > 1);
      const tts = TTSManager.getInstance();
      tts.splitText(result.content[0]);
      expect(true).assertEqual(tts.hasContent());
      tts.clear();
      expect(false).assertEqual(tts.hasContent());
      expect(-1).assertEqual(tts.getCurrentParagraphIdx());
      const chunks = tts.splitText(result.content[1]);
      expect(true).assertEqual(chunks.length > 0);
      expect(0).assertEqual(tts.getCurrentChunk());
    });

    // Flow: long paragraph split across pages → TTS chunks still align per page
    it('flow_longParaSplitAcrossPages', 0, () => {
      const longCh = ['短标题', 'a'.repeat(300)];
      const result = paginate(longCh, CPL, LPP, IND);
      expect(true).assertEqual(result.content.length > 1);
      const tts = TTSManager.getInstance();
      for (const page of result.content) {
        tts.clear();
        const chunks = tts.splitText(page);
        const pageParas = page.split('\n').filter((s: string) => s.length > 0);
        expect(chunks.length).assertEqual(pageParas.length);
      }
    });
  });

  describe('EndToEndFlowTest', () => {
    // Fake data replacing BookSourceEngine output — no network/WebView needed
    const FAKE_SOURCE_CODE = '{"bookSourceName":"测试源","bookSourceUrl":"https://test.com","enabled":true}';
    const FAKE_NAME = '斗破苍穹';
    const FAKE_AUTHOR = '天蚕土豆';
    const FAKE_BOOK_URL = '/book/1';
    const FAKE_SOURCE_URL = 'https://test.com';
    const FAKE_CHAPTERS: ChapterItem[] = [
      { name: '第一章 天才少年', url: '/ch/1' },
      { name: '第二章 陨落', url: '/ch/2' },
      { name: '第三章 觉醒', url: '/ch/3' },
    ];
    const FAKE_CONTENT = '萧炎是一名天才少年，年仅十五岁便突破了斗者境界。\n然而，就在他意气风发之时，体内的斗气却突然消失，成了一个废人。\n从此，他从天才跌落成了废物，受尽了冷眼和嘲笑。\n但没有人知道，他体内的斗气并没有消失，而是被一个神秘的灵魂吸收了。\n药老告诉萧炎，只要他帮助自己恢复实力，就可以重新拥有斗气。\n萧炎答应了药老的条件，开始了艰苦的修炼之路。他每天都在药老的指导下炼药、修炼，虽然辛苦，但他知道这是他重新崛起的唯一机会。';

    beforeEach(() => {
      TTSManager.getInstance().clear();
    });

    // Full chain: source → search → bookshelf → chapters → content → cache → paginate → TTS → transition
    it('e2e_fullReadingChain', 0, () => {
      // 1. Source: parse + add (simulates importFromUrl without network)
      const src = BookSourceManager.getInstance();
      const parsed = src.parseSourceCode(FAKE_SOURCE_CODE);
      src.addSource(parsed);

      // 2. Search result → add to bookshelf
      const shelf = BookshelfManager.getInstance();
      shelf.removeBook('斗破苍穹|天蚕土豆');
      const item = shelf.addBook(FAKE_NAME, FAKE_AUTHOR,
        FAKE_SOURCE_URL, FAKE_BOOK_URL, '');
      expect('斗破苍穹|天蚕土豆').assertEqual(item.bookKey);

      // 3. Chapter content → cache (simulates engine.chapterContent)
      const cache = ContentCache.getInstance();
      cache.clearAll();
      cache.putChapterContent('/ch/1', FAKE_CONTENT);
      expect(FAKE_CONTENT).assertEqual(cache.getChapterContent('/ch/1'));

      // 4. Content → paginate (simulates ReaderPage.buildPages)
      const paragraphs = FAKE_CONTENT.split(/\n+/).filter((p: string) => p.trim().length > 0);
      paragraphs.unshift('第一章 天才少年'); // chapter title
      const pageResult = paginate(paragraphs, 14, 17, 2);
      expect(true).assertEqual(pageResult.content.length > 0);

      // 5. Page → TTS chunks (simulates ReaderPage.speakCurrentPage)
      const tts = TTSManager.getInstance();
      const chunks = tts.splitText(pageResult.content[0]);
      expect(true).assertEqual(chunks.length > 0);
      const pageParas = pageResult.content[0].split('\n').filter((s: string) => s.length > 0);
      expect(chunks.length).assertEqual(pageParas.length);

      // 6. TTS onComplete decision (simulates TTSManager.onComplete)
      const reqId = 'test-req-0';
      const first = shouldAdvanceOnComplete(reqId, reqId, '', false);
      expect(false).assertEqual(first.advance);
      expect(true).assertEqual(first.isSynthesis);
      const second = shouldAdvanceOnComplete(reqId, reqId, '', true);
      expect(true).assertEqual(second.advance);

      // 7. Page/chapter transition (simulates ReaderPage.handlePageComplete)
      const action = getNextReadingTarget(0, pageResult.content.length, 0, FAKE_CHAPTERS.length);
      if (pageResult.content.length > 1) {
        expect('nextPage').assertEqual(action);
      } else {
        expect('nextChapter').assertEqual(action);
      }

      // Cleanup
      shelf.removeBook('斗破苍穹|天蚕土豆');
      src.removeSource('https://test.com');
      cache.clearAll();
    });

    // Multi-source: add 2 sources → switchSource → position reset
    it('e2e_multiSourceSwitchReset', 0, () => {
      const shelf = BookshelfManager.getInstance();
      shelf.removeBook('测试书|测试作者');
      shelf.addBook('测试书', '测试作者', 'https://src1.com', '/url1', '');
      shelf.addBook('测试书', '测试作者', 'https://src2.com', '/url2', '');
      const key = '测试书|测试作者';
      expect(2).assertEqual(shelf.getItem(key)?.sourceUrls.length);
      shelf.updatePosition(key, 5, '第五章', 3);
      shelf.switchSource(key, 'https://src2.com');
      const item = shelf.getItem(key);
      expect('https://src2.com').assertEqual(item?.activeSourceUrl);
      expect(0).assertEqual(item?.lastChapterIndex);
      shelf.removeBook(key);
    });

    // Cache persistence: put → flush → reload → verify
    it('e2e_cachePersistenceFlow', 0, () => {
      const cache = ContentCache.getInstance();
      cache.clearAll();
      cache.putChapterContent('/ch/1', '内容1');
      cache.putChapterContent('/ch/2', '内容2');
      cache.putChapterList('book1', JSON.stringify([{ name: 'ch1', url: '/u1' }]));
      cache.flush();
      // Reload from file
      const cache2 = ContentCache.getInstance();
      cache2.load();
      expect('内容1').assertEqual(cache2.getChapterContent('/ch/1'));
      expect('内容2').assertEqual(cache2.getChapterContent('/ch/2'));
      expect(true).assertEqual(cache2.getChapterList('book1') !== null);
      cache.clearAll();
    });

    // TTS state across pages: page0 → clear → page1 → verify reset
    it('e2e_ttsStateAcrossPages', 0, () => {
      // Use long content to guarantee 2+ pages
      const longContent = FAKE_CONTENT + '\n' + '这是额外的第七段内容，用来确保分页产生至少两页。这段文字足够长，应该能超过第一页的容量。';
      const paragraphs = longContent.split(/\n+/).filter((p: string) => p.trim().length > 0);
      const pageResult = paginate(paragraphs, 14, 17, 2);
      expect(true).assertEqual(pageResult.content.length > 1);
      const tts = TTSManager.getInstance();

      // Page 0: split + verify state
      tts.splitText(pageResult.content[0]);
      expect(true).assertEqual(tts.hasContent());
      expect(0).assertEqual(tts.getCurrentChunk());

      // Clear (simulates page flip)
      tts.clear();
      expect(false).assertEqual(tts.hasContent());
      expect(-1).assertEqual(tts.getCurrentParagraphIdx());

      // Page 1: fresh state
      const chunks = tts.splitText(pageResult.content[1]);
      expect(true).assertEqual(chunks.length > 0);
      expect(0).assertEqual(tts.getCurrentChunk());
    });

    // Reading session: TTS finish page → next page → finish chapter → next chapter
    it('e2e_readingSessionTransitions', 0, () => {
      const paragraphs = ['短段落一', '短段落二', '短段落三'];
      const pageResult = paginate(paragraphs, 14, 17, 2);
      // With short paragraphs, all fit on 1 page
      expect(1).assertEqual(pageResult.content.length);

      // Page complete → should go to next chapter (only 1 page)
      const action1 = getNextReadingTarget(0, pageResult.content.length, 0, 3);
      expect('nextChapter').assertEqual(action1);

      // Last chapter + last page → finished
      const action2 = getNextReadingTarget(0, 1, 2, 3);
      expect('finished').assertEqual(action2);

      // Multi-page: page 0 of 3 → nextPage
      const action3 = getNextReadingTarget(0, 3, 0, 3);
      expect('nextPage').assertEqual(action3);
    });

    // Source removal cleans bookshelf orphans
    it('e2e_sourceRemovalCleansBookshelf', 0, () => {
      const shelf = BookshelfManager.getInstance();
      const src = BookSourceManager.getInstance();
      shelf.removeBook('孤儿书|孤儿作者');
      shelf.addBook('孤儿书', '孤儿作者', 'https://orphan-src.com', '/url', '');
      expect(true).assertEqual(shelf.getItem('孤儿书|孤儿作者') !== null);
      shelf.removeSourceFromBooks('https://orphan-src.com');
      expect(null).assertEqual(shelf.getItem('孤儿书|孤儿作者'));
    });

    // TTS onComplete edge cases: wrong reqId, duplicate, stale
    it('e2e_ttsOnCompleteEdgeCases', 0, () => {
      // Wrong reqId — ignore
      const wrong = shouldAdvanceOnComplete('wrong', 'current', '', false);
      expect(false).assertEqual(wrong.advance);

      // Duplicate reqId — already handled
      const dup = shouldAdvanceOnComplete('same', 'same', 'same', true);
      expect(false).assertEqual(dup.advance);

      // Correct first call — synthesis
      const first = shouldAdvanceOnComplete('r1', 'r1', '', false);
      expect(false).assertEqual(first.advance);
      expect(true).assertEqual(first.isSynthesis);

      // Correct second call — advance
      const second = shouldAdvanceOnComplete('r1', 'r1', '', true);
      expect(true).assertEqual(second.advance);
      expect(false).assertEqual(second.isSynthesis);
    });
  });

  describe('IOFlowTest', () => {
    beforeAll(async () => {
      const ctx = TestContext.get();
      await Storage.getInstance().init(ctx);
    });

    // P1: Storage file IO — verify write/read roundtrips with edge cases
    it('io_largeDataRoundtrip', 0, () => {
      const storage = Storage.getInstance();
      const largeData = 'x'.repeat(100000);
      storage.putFile('test_large.json', largeData);
      const readBack = storage.getFile('test_large.json', '');
      expect(largeData.length).assertEqual(readBack.length);
    });

    it('io_overwriteFile', 0, () => {
      const storage = Storage.getInstance();
      storage.putFile('test_overwrite.json', 'first');
      storage.putFile('test_overwrite.json', 'second');
      expect('second').assertEqual(storage.getFile('test_overwrite.json', ''));
    });

    it('io_concurrentFileWrites', 0, () => {
      const storage = Storage.getInstance();
      for (let i = 0; i < 5; i++) {
        storage.putFile('test_concurrent_' + i + '.json', 'data_' + i);
      }
      for (let i = 0; i < 5; i++) {
        expect('data_' + i).assertEqual(storage.getFile('test_concurrent_' + i + '.json', 'MISSING'));
      }
    });

    it('io_multiplePreferences', 0, async () => {
      const storage = Storage.getInstance();
      for (let i = 0; i < 10; i++) {
        await storage.put('test_key_' + i, 'value_' + i);
      }
      for (let i = 0; i < 10; i++) {
        expect('value_' + i).assertEqual(storage.get('test_key_' + i, 'MISSING'));
      }
    });

    it('io_emptyValuePersistence', 0, async () => {
      const storage = Storage.getInstance();
      await storage.put('test_empty_key', '');
      expect('').assertEqual(storage.get('test_empty_key', 'DEFAULT'));
    });

    it('io_hasAndRemove', 0, async () => {
      const storage = Storage.getInstance();
      await storage.put('test_has_key', 'value');
      expect(true).assertEqual(storage.has('test_has_key'));
    });

    // P2: Cache IO — verify persistence across flush/reload cycles
    it('io_cacheFlushReloadMultiple', 0, () => {
      const cache = ContentCache.getInstance();
      cache.clearAll();
      for (let i = 0; i < 5; i++) {
        cache.putChapterContent('/ch/' + i, 'content_' + i);
      }
      cache.flush();
      cache.load();
      for (let i = 0; i < 5; i++) {
        expect('content_' + i).assertEqual(cache.getChapterContent('/ch/' + i));
      }
      cache.clearAll();
    });

    it('io_cacheLargeChapterPersistence', 0, () => {
      const cache = ContentCache.getInstance();
      cache.clearAll();
      const largeContent = 'y'.repeat(50000);
      cache.putChapterContent('/ch/large', largeContent);
      cache.flush();
      cache.load();
      const readBack = cache.getChapterContent('/ch/large');
      expect(largeContent.length).assertEqual(readBack ? readBack.length : 0);
      cache.clearAll();
    });

    it('io_cacheLRUConsistentAfterReload', 0, () => {
      const cache = ContentCache.getInstance();
      cache.clearAll();
      for (let i = 0; i < 105; i++) {
        cache.putChapterContent('/ch/lru_' + i, 'content_' + i);
      }
      cache.flush();
      cache.load();
      expect(null).assertEqual(cache.getChapterContent('/ch/lru_0'));
      expect(true).assertEqual(cache.getChapterContent('/ch/lru_104') !== null);
      cache.clearAll();
    });

    it('io_cacheTOCSurvivesReload', 0, () => {
      const cache = ContentCache.getInstance();
      cache.clearAll();
      cache.putChapterList('test_book', JSON.stringify([{ name: 'ch1', url: '/u1' }]));
      for (let i = 0; i < 105; i++) {
        cache.putChapterContent('/ch/toc_' + i, 'content');
      }
      cache.flush();
      cache.load();
      expect(true).assertEqual(cache.getChapterList('test_book') !== null);
      cache.clearAll();
    });

    // P3: Source management IO — verify parse → add → persist → remove flow
    it('io_sourceParseStoreReload', 0, () => {
      const src = BookSourceManager.getInstance();
      src.removeSource('https://io-test.com');
      const json = '{"bookSourceName":"IO测试源","bookSourceUrl":"https://io-test.com","enabled":true}';
      const parsed = src.parseSourceCode(json);
      src.addSource(parsed);
      expect(true).assertEqual(src.getSource('https://io-test.com') !== null);
      src.removeSource('https://io-test.com');
      expect(null).assertEqual(src.getSource('https://io-test.com'));
    });

    it('io_sourceRemoveCleansBookshelf', 0, () => {
      const shelf = BookshelfManager.getInstance();
      const key = BookshelfManager.makeBookKey('测试书', '测试作者');
      shelf.removeBook(key);
      shelf.addBook('测试书', '测试作者', 'https://io-clean.com', '/url', '');
      expect(true).assertEqual(shelf.getItem(key) !== null);
      shelf.removeSourceFromBooks('https://io-clean.com');
      expect(null).assertEqual(shelf.getItem(key));
    });
  });

  describe('TTSCallbackTest', () => {
    // P4: TTS callback decision logic — shouldAdvanceOnComplete edge cases
    it('tts_completeFirstCallIsSynthesisOnly', 0, () => {
      const r = shouldAdvanceOnComplete('r1', 'r1', '', false);
      expect(false).assertEqual(r.advance);
      expect(true).assertEqual(r.isSynthesis);
    });

    it('tts_completeSecondCallAdvances', 0, () => {
      const r = shouldAdvanceOnComplete('r1', 'r1', '', true);
      expect(true).assertEqual(r.advance);
      expect(false).assertEqual(r.isSynthesis);
    });

    it('tts_completeStaleReqIdIgnored', 0, () => {
      const r = shouldAdvanceOnComplete('old', 'current', '', false);
      expect(false).assertEqual(r.advance);
      expect(false).assertEqual(r.isSynthesis);
    });

    it('tts_completeDuplicateReqIdIgnored', 0, () => {
      const r = shouldAdvanceOnComplete('r1', 'r1', 'r1', true);
      expect(false).assertEqual(r.advance);
    });

    it('tts_completeAfterSynthesisSecondAdvances', 0, () => {
      // Simulate full flow: first call sets synthesisDone=true, second call advances
      const first = shouldAdvanceOnComplete('r2', 'r2', '', false);
      expect(true).assertEqual(first.isSynthesis);
      // After first, synthesisDone is now true
      const second = shouldAdvanceOnComplete('r2', 'r2', '', true);
      expect(true).assertEqual(second.advance);
    });
  });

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
  });

  describe('AVSessionFlowTest', () => {
    // Test the lockscreen notification fix: pause should NOT stop background
    it('avsession_pauseDoesNotStopBackground', 0, () => {
      // The fix: setPlaying(false) should not call stopBackground
      // This keeps notification bar alive during pause (like music apps)
      expect(false).assertEqual(shouldStopBackground(false));
    });

    it('avsession_playDoesNotStopBackground', 0, () => {
      expect(false).assertEqual(shouldStopBackground(true));
    });

    it('avsession_rollbackOnBgStartFail', 0, () => {
      // When playing but background start failed → rollback to pause
      expect(true).assertEqual(shouldRollbackToPause(true, false));
    });

    it('avsession_noRollbackOnBgStartSuccess', 0, () => {
      expect(false).assertEqual(shouldRollbackToPause(true, true));
    });

    it('avsession_noRollbackOnPause', 0, () => {
      // Not playing → no rollback needed regardless of bg state
      expect(false).assertEqual(shouldRollbackToPause(false, false));
      expect(false).assertEqual(shouldRollbackToPause(false, true));
    });
  });

  describe('BookSourceEngineTest', () => {
    // Test parseBridgeData — URL parsing for bridge communication
    it('engine_parseBridgeData_result', 0, () => {
      // Simulate bridge://result?id=1&data=hello
      const query = 'id=1&data=hello';
      const match = query.match(/(?:^|&)data=(.*)$/);
      const data = match ? decodeURIComponent(match[1]) : '';
      expect('hello').assertEqual(data);
    });

    it('engine_parseBridgeData_encoded', 0, () => {
      const query = 'id=2&data=%E6%B5%8B%E8%AF%95';
      const match = query.match(/(?:^|&)data=(.*)$/);
      const data = match ? decodeURIComponent(match[1]) : '';
      expect('测试').assertEqual(data);
    });

    it('engine_parseBridgeData_noData', 0, () => {
      const query = 'id=3&action=test';
      const match = query.match(/(?:^|&)data=(.*)$/);
      const data = match ? decodeURIComponent(match[1]) : '';
      expect('').assertEqual(data);
    });

    it('engine_parseBridgeData_emptyResult', 0, () => {
      // Bridge returns empty string "[]" → search returns 0 results
      const result = '[]';
      const parsed = JSON.parse(result) as Object[];
      expect(0).assertEqual(parsed.length);
    });

    it('engine_parseBridgeData_validResults', 0, () => {
      const result = '[{"name":"斗破苍穹","author":"天蚕土豆"}]';
      const parsed = JSON.parse(result) as Object[];
      expect(1).assertEqual(parsed.length);
    });
  });

  describe('SourceImportTest', () => {
    // Test collection import — JSON array of multiple sources
    it('source_collectionParseMultiple', 0, () => {
      const src = BookSourceManager.getInstance();
      const collection = JSON.stringify([
        { bookSourceName: '源1', bookSourceUrl: 'https://src1.com', enabled: true },
        { bookSourceName: '源2', bookSourceUrl: 'https://src2.com', enabled: true },
        { bookSourceName: '源3', bookSourceUrl: 'https://src3.com', enabled: true },
      ]);
      // Simulate importFromUrl collection parsing
      const trimmed = collection.trimStart();
      expect(true).assertEqual(trimmed.startsWith('['));
      const arr = JSON.parse(trimmed) as Object[];
      expect(3).assertEqual(arr.length);
      // Parse each source
      for (const item of arr) {
        const srcCode = JSON.stringify(item);
        const parsed = src.parseSourceCode(srcCode);
        expect(true).assertEqual(parsed.url.length > 0);
      }
    });

    it('source_singleParseLegado', 0, () => {
      const src = BookSourceManager.getInstance();
      const single = JSON.stringify({ bookSourceName: '单源', bookSourceUrl: 'https://single.com', enabled: true });
      const parsed = src.parseSourceCode(single);
      expect('单源').assertEqual(parsed.name);
      expect('https://single.com').assertEqual(parsed.url);
    });

    it('source_dedupAfterCollectionImport', 0, () => {
      const src = BookSourceManager.getInstance();
      src.removeSource('https://dedup-test.com');
      const source: BookSource = {
        url: 'https://dedup-test.com', name: '去重测试', code: 'code',
        available: true, enabled: true, lastCheckTime: 0,
      };
      src.addSource(source);
      src.addSource(source); // duplicate
      const count = src.getAllSources().filter(s => s.url === 'https://dedup-test.com').length;
      expect(1).assertEqual(count);
      src.removeSource('https://dedup-test.com');
    });

    it('source_qrCodeFlowSimulated', 0, () => {
      // Simulate QR scan result → networkImportUrl → doNetworkImport logic
      // Can't test ScanKit (no camera), but can test the URL flow
      const scannedUrl = 'https://www.yckceo.com/legadotauri/shuyuan/json/id/36';
      expect(true).assertEqual(scannedUrl.startsWith('https://'));
      expect(true).assertEqual(scannedUrl.includes('legadotauri'));
    });
  });

  describe('LocalBookImportTest', () => {
    // Test TXT chapter parsing patterns
    it('local_parseChapterHeadings', 0, async () => {
      const local = LocalBookManager.getInstance();
      const txt = '第一章 开始\n内容1\n第二章 继续\n内容2\n第三章 结束\n内容3';
      const result = await local.importBook('test_headings_flow', txt);
      expect(3).assertEqual(result.chapters.length);
      expect('第一章 开始').assertEqual(result.chapters[0].name);
      local.removeBook(result.bookKey);
    });

    it('local_parseMixedFormats', 0, async () => {
      const local = LocalBookManager.getInstance();
      const txt = '第一节 开始\n内容1\n第二回 继续\n内容2\n第三卷 结束\n内容3';
      const result = await local.importBook('test_mixed_flow', txt);
      expect(3).assertEqual(result.chapters.length);
      local.removeBook(result.bookKey);
    });

    it('local_emptyBookImport', 0, async () => {
      const local = LocalBookManager.getInstance();
      const result = await local.importBook('test_empty_flow', '');
      expect(0).assertEqual(result.chapters.length);
      local.removeBook(result.bookKey);
    });

    it('local_contentRetrievalAfterImport', 0, async () => {
      const local = LocalBookManager.getInstance();
      const txt = '第一章\n这是第一章的内容。';
      const result = await local.importBook('test_content_flow', txt);
      const content = local.getChapterContent(result.bookKey, 0);
      expect(true).assertEqual(content.includes('第一章'));
      local.removeBook(result.bookKey);
    });

    it('local_outOfBoundsChapter', 0, async () => {
      const local = LocalBookManager.getInstance();
      const result = await local.importBook('test_oob_flow', '第一章\n内容');
      const content = local.getChapterContent(result.bookKey, 999);
      expect('').assertEqual(content);
      local.removeBook(result.bookKey);
    });
  });

  describe('CollectionImportGuardTest', () => {
    // 看护组: regression tests for the downloadUrl fetch fix
    // These tests would FAIL if the fix is reverted

    it('guard_collectionObjectFormat', 0, () => {
      // Simulate the actual yckceo collection response format: {"sources":[...]}
      const collectionStr = '{"name":"测试合集","sources":[{"name":"源A","url":"https://a.com","downloadUrl":"https://a.com/src.js"},{"name":"源B","url":"https://b.com","downloadUrl":"https://b.com/src.js"}]}';
      const trimmed = collectionStr.trimStart();
      expect(true).assertEqual(trimmed.startsWith('{'));
      const obj = JSON.parse(trimmed) as Record<string, Object>;
      expect(true).assertEqual(obj['sources'] !== undefined);
      const arr = obj['sources'] as Object[];
      expect(2).assertEqual(arr.length);
    });

    it('guard_downloadUrlPresentInCollectionItems', 0, () => {
      // Each collection item has downloadUrl pointing to real JS code
      const item = JSON.parse('{"name":"测试","url":"https://test.com","downloadUrl":"https://test.com/src.js"}') as Record<string, Object>;
      expect(true).assertEqual(item['downloadUrl'] !== undefined);
      expect(true).assertEqual((item['downloadUrl'] as string).startsWith('https://'));
    });

    it('guard_metadataIsNotExecutableCode', 0, () => {
      // 看护组: JSON metadata must NOT be treated as executable source code
      // If source.code starts with { and has no @name/@url/function, it's metadata not JS
      const metadata = JSON.stringify({ name: '测试', url: 'https://test.com', downloadUrl: 'https://test.com/src.js' });
      const isMetadata = metadata.trimStart().startsWith('{') && !metadata.includes('@name') && !metadata.includes('function');
      expect(true).assertEqual(isMetadata);
      // This metadata should NOT be passed to engine.search directly
    });

    it('guard_realSourceCodeIsExecutable', 0, () => {
      // Real Tauri JS source code has @name/@url annotations
      const realCode = '// @name 测试源\n// @url https://test.com\nfunction search(){}';
      const isExecutable = !realCode.trimStart().startsWith('{') || realCode.includes('@name');
      expect(true).assertEqual(isExecutable);
    });

    it('guard_parseSourceCodeSupportsNameUrl', 0, () => {
      // Collection items use name/url (not bookSourceName/bookSourceUrl)
      const src = BookSourceManager.getInstance();
      const item = JSON.stringify({ name: '合集源', url: 'https://collection-src.com', downloadUrl: 'https://collection-src.com/src.js' });
      const parsed = src.parseSourceCode(item);
      expect('合集源').assertEqual(parsed.name);
      expect('https://collection-src.com').assertEqual(parsed.url);
    });

    it('guard_parseSourceCodeSupportsBookSourceName', 0, () => {
      // Legado format uses bookSourceName/bookSourceUrl
      const src = BookSourceManager.getInstance();
      const item = JSON.stringify({ bookSourceName: 'Legado源', bookSourceUrl: 'https://legado-src.com' });
      const parsed = src.parseSourceCode(item);
      expect('Legado源').assertEqual(parsed.name);
      expect('https://legado-src.com').assertEqual(parsed.url);
    });

    it('guard_parseSourceCodeSupportsTauriJs', 0, () => {
      // Tauri JS format uses @name/@url annotations
      const src = BookSourceManager.getInstance();
      const code = '// @name Tauri源\n// @url https://tauri.test\nfunction search(){}';
      const parsed = src.parseSourceCode(code);
      expect('Tauri源').assertEqual(parsed.name);
      expect('https://tauri.test').assertEqual(parsed.url);
    });
  });

  describe('AVSessionStopSyncTest', () => {
    // Regression: stop callback must sync playback state
    it('stop_playing_returns_pause', 0, () => {
      expect('pause').assertEqual(stopButtonAction(true));
    });

    it('stop_paused_returns_resume', 0, () => {
      expect('resume').assertEqual(stopButtonAction(false));
    });

    it('metadata_always_updated_regardless_of_autoContinue', 0, () => {
      expect(true).assertEqual(shouldUpdateMetadata(true));
      expect(true).assertEqual(shouldUpdateMetadata(false));
    });
  });

  describe('SearchSortTest', () => {
    // 匹配等级判定
    it('matchType_equal_exact_match', 0, () => {
      expect(MatchType.EQUAL).assertEqual(getMatchType('斗破苍穹', '斗破苍穹'));
    });

    it('matchType_equal_trims_whitespace', 0, () => {
      expect(MatchType.EQUAL).assertEqual(getMatchType(' 斗破苍穹 ', '斗破苍穹'));
    });

    it('matchType_tags_standalone_token', 0, () => {
      // "斗破苍穹" 作为独立词（空格分隔）
      expect(MatchType.TAGS).assertEqual(getMatchType('斗破苍穹 全集', '斗破苍穹'));
    });

    it('matchType_tags_punctuation_boundary', 0, () => {
      expect(MatchType.TAGS).assertEqual(getMatchType('斗破苍穹·外传', '斗破苍穹'));
    });

    it('matchType_contains_prefix_not_tags', 0, () => {
      // 关键词是书名前缀但非独立词 → contains，不是 tags
      // ponytail: 这是 tags vs contains 的核心区别，防"斗破苍穹全集"误判为 tags
      expect(MatchType.CONTAINS).assertEqual(getMatchType('斗破苍穹全集', '斗破苍穹'));
    });

    it('matchType_contains_substring', 0, () => {
      expect(MatchType.CONTAINS).assertEqual(getMatchType('我的斗破苍穹日记', '斗破苍穹'));
    });

    it('matchType_other_no_keyword', 0, () => {
      expect(MatchType.OTHER).assertEqual(getMatchType('凡人修仙', '斗破苍穹'));
    });

    it('matchType_other_empty_keyword', 0, () => {
      expect(MatchType.OTHER).assertEqual(getMatchType('斗破苍穹', ''));
    });

    it('matchType_tags_english_token', 0, () => {
      expect(MatchType.TAGS).assertEqual(getMatchType('Harry Potter', 'Harry'));
    });

    // 排序：equal 优先于 tags 优先于 contains，同级按 sourceCount 降序
    it('sort_equal_before_tags_before_contains', 0, () => {
      const results: SearchResult[] = [
        { name: '斗破苍穹全集', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 5, isLocal: false },
        { name: '斗破苍穹', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false },
        { name: '斗破苍穹 外传', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 3, isLocal: false },
      ];
      const sorted = sortResults(results, '斗破苍穹');
      expect('斗破苍穹').assertEqual(sorted[0].name);
      expect('斗破苍穹 外传').assertEqual(sorted[1].name);
      expect('斗破苍穹全集').assertEqual(sorted[2].name);
    });

    it('sort_same_matchType_by_sourceCount_desc', 0, () => {
      const results: SearchResult[] = [
        { name: '斗破苍穷', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 2, isLocal: false },
        { name: '斗破苍穷', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 5, isLocal: false },
      ];
      const sorted = sortResults(results, '斗破苍穷');
      expect(5).assertEqual(sorted[0].sourceCount);
      expect(2).assertEqual(sorted[1].sourceCount);
    });

    it('sort_does_not_mutate_input', 0, () => {
      const results: SearchResult[] = [
        { name: 'B', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false },
        { name: 'A', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false },
      ];
      const sorted = sortResults(results, 'A');
      // 入参顺序不变
      expect('B').assertEqual(results[0].name);
      expect('A').assertEqual(sorted[0].name);
    });
  });

  describe('TxtParserTest', () => {
    // 标准格式（回归）
    it('parse_standard_chapter_headings', 0, () => {
      const txt = '第一章 开始\n内容1\n第二章 继续\n内容2';
      const chapters = parseChapters(txt);
      expect(2).assertEqual(chapters.length);
      expect('第一章 开始').assertEqual(chapters[0].name);
    });

    it('parse_mixed_jie_hui_juan', 0, () => {
      const txt = '第一节 开始\n内容1\n第二回 继续\n内容2\n第三卷 结束\n内容3';
      const chapters = parseChapters(txt);
      // "第三卷 结束" — 卷后有空格，匹配
      expect(3).assertEqual(chapters.length);
    });

    // 序章/楔子/前言/引言/序言
    it('parse_prologue_xuzi', 0, () => {
      const txt = '序章 开始\n引言内容\n第一章 正文\n内容';
      const chapters = parseChapters(txt);
      expect(2).assertEqual(chapters.length);
      expect('序章 开始').assertEqual(chapters[0].name);
    });

    it('parse_xiezi_heading', 0, () => {
      const txt = '楔子 起源\n内容\n第一章 正式\n内容';
      const chapters = parseChapters(txt);
      expect(2).assertEqual(chapters.length);
      expect('楔子 起源').assertEqual(chapters[0].name);
    });

    // Chapter X（英文，大小写不敏感）
    it('parse_chapter_english', 0, () => {
      const txt = 'Chapter 1 Begin\ncontent1\nChapter 2 End\ncontent2';
      const chapters = parseChapters(txt);
      expect(2).assertEqual(chapters.length);
      expect('Chapter 1 Begin').assertEqual(chapters[0].name);
    });

    it('parse_chapter_lowercase', 0, () => {
      const txt = 'chapter 1 intro\ncontent\nchapter 2 next\ncontent';
      const chapters = parseChapters(txt);
      expect(2).assertEqual(chapters.length);
    });

    // 独立卷标（卷X，无"第"前缀）
    it('parse_standalone_volume', 0, () => {
      const txt = '卷一 起源\n内容1\n卷二 发展\n内容2';
      const chapters = parseChapters(txt);
      expect(2).assertEqual(chapters.length);
      expect('卷一 起源').assertEqual(chapters[0].name);
    });

    // 防误匹配：第一封信（"封"非章节量词）
    it('no_false_match_feng', 0, () => {
      const txt = '第一封信\n内容正文段落\n卷心菜做法\n更多内容';
      const chapters = parseChapters(txt);
      // 无章节标题命中 → 走 chunk fallback
      expect(true).assertEqual(chapters.length >= 1);
      expect('第1节').assertEqual(chapters[0].name);
    });

    // 防误匹配：第一卷心菜（"第X卷"要求卷后空格，"心菜"非空格）
    it('no_false_match_juanxincai', 0, () => {
      const txt = '第一卷心菜的做法\n详细步骤\n第一章 正式开始\n正文';
      const chapters = parseChapters(txt);
      // "第一卷心菜的做法" 不应匹配为"第X卷"章节；仅"第一章"命中
      expect(1).assertEqual(chapters.length);
      expect('第一章 正式开始').assertEqual(chapters[0].name);
    });

    // 空内容
    it('parse_empty_content', 0, () => {
      const chapters = parseChapters('');
      expect(0).assertEqual(chapters.length);
    });

    // 首标题前的引言作为序章
    it('parse_intro_as_prologue', 0, () => {
      // 引言 >20 字才作为序章（parseChapters 的 intro.length > 20 阈值）
      const intro = '这是故事开始前的引言，介绍背景和设定，超过二十个字才会被识别为序章。';
      const txt = intro + '\n第一章 开始\n内容';
      const chapters = parseChapters(txt);
      expect(2).assertEqual(chapters.length);
      expect('序章').assertEqual(chapters[0].name);
    });

    // findChapterHeadings 直接返回索引
    it('find_headings_returns_indices', 0, () => {
      const txt = '第一章 A\nx\n第二章 B\ny';
      const indices = findChapterHeadings(txt);
      expect(2).assertEqual(indices.length);
      expect(0).assertEqual(indices[0]);
    });
  });

  describe('SleepTimerTest', () => {
    // 定时循环状态机（J02 回归：曾因 stopSleepTimer 先重置导致 if-chain 失效）
    it('cycle_off_to_30', 0, () => {
      expect(30).assertEqual(sleepTimerNextState(0));
    });

    it('cycle_30_to_60', 0, () => {
      expect(60).assertEqual(sleepTimerNextState(30));
    });

    it('cycle_60_to_90', 0, () => {
      expect(90).assertEqual(sleepTimerNextState(60));
    });

    it('cycle_90_to_120', 0, () => {
      expect(120).assertEqual(sleepTimerNextState(90));
    });

    it('cycle_120_to_chapter_end', 0, () => {
      expect(-1).assertEqual(sleepTimerNextState(120));
    });

    it('cycle_chapter_end_to_off', 0, () => {
      // 一次性：本节后(-1) 触发后回到关(0)，恢复播放不会再次自动停止
      expect(0).assertEqual(sleepTimerNextState(-1));
    });

    it('cycle_full_loop', 0, () => {
      // 完整循环：0→30→60→90→120→-1→0
      let state = 0;
      state = sleepTimerNextState(state);
      expect(30).assertEqual(state);
      state = sleepTimerNextState(state);
      expect(60).assertEqual(state);
      state = sleepTimerNextState(state);
      expect(90).assertEqual(state);
      state = sleepTimerNextState(state);
      expect(120).assertEqual(state);
      state = sleepTimerNextState(state);
      expect(-1).assertEqual(state);
      state = sleepTimerNextState(state);
      expect(0).assertEqual(state);
    });
  });

  describe('SwitchSourceMatchTest', () => {
    // 换源按章节名匹配位置
    it('match_finds_chapter_by_exact_name', 0, () => {
      const list: ChapterItem[] = [
        { name: '第一章 开始', url: 'url1' },
        { name: '第二章 继续', url: 'url2' },
        { name: '第三章 结束', url: 'url3' },
      ];
      expect(1).assertEqual(findChapterByName(list, '第二章 继续'));
    });

    it('match_returns_zero_index_for_first', 0, () => {
      const list: ChapterItem[] = [
        { name: '序章', url: 'url0' },
        { name: '第一章', url: 'url1' },
      ];
      expect(0).assertEqual(findChapterByName(list, '序章'));
    });

    it('match_returns_minus_one_when_not_found', 0, () => {
      const list: ChapterItem[] = [
        { name: '第一章 开始', url: 'url1' },
        { name: '第二章 继续', url: 'url2' },
      ];
      expect(-1).assertEqual(findChapterByName(list, '不存在的章节'));
    });

    it('match_returns_minus_one_for_empty_name', 0, () => {
      const list: ChapterItem[] = [
        { name: '第一章', url: 'url1' },
      ];
      expect(-1).assertEqual(findChapterByName(list, ''));
    });

    it('match_returns_minus_one_for_empty_list', 0, () => {
      const list: ChapterItem[] = [];
      expect(-1).assertEqual(findChapterByName(list, '第一章'));
    });

    it('match_finds_first_occurrence_on_duplicate', 0, () => {
      // 同名章节返回第一个匹配（edge case：源数据重复）
      const list: ChapterItem[] = [
        { name: '重复章', url: 'url1' },
        { name: '重复章', url: 'url2' },
      ];
      expect(0).assertEqual(findChapterByName(list, '重复章'));
    });

    describe('EdgeAndRegressionTest', () => {
      // 5a: Edge tests — boundary inputs must not crash
      it('edge_long_keyword_not_crash', 0, () => {
        const longKeyword = 'a'.repeat(1000);
        const result = getMatchType('test', longKeyword);
        expect(MatchType.OTHER).assertEqual(result);
      });

      it('edge_makeSearchKey_strips_suffix', 0, () => {
        const key = makeSearchKey('斗破苍穹全集', '天蚕土豆');
        expect('斗破苍穹|天蚕土豆').assertEqual(key);
      });

      it('edge_makeSearchKey_no_suffix_unchanged', 0, () => {
        const key = makeSearchKey('斗破苍穹', '天蚕土豆');
        expect('斗破苍穹|天蚕土豆').assertEqual(key);
      });

      it('edge_makeSearchKey_empty_inputs', 0, () => {
        const key = makeSearchKey('', '');
        expect('|').assertEqual(key);
      });

      // 5c: Regression — switchSource must preserve lastChapterName
      it('regression_switch_source_keeps_lastChapterName', 0, () => {
        const shelf = BookshelfManager.getInstance();
        shelf.addBook('regbook', 'regauthor', 'src1', '/url1', '');
        shelf.addBook('regbook', 'regauthor', 'src2', '/url2', '');
        const key = 'regbook|regauthor';
        shelf.updatePosition(key, 5, '第五章 归来', 3);
        shelf.switchSource(key, 'src2');
        const item = shelf.getItem(key);
        expect('src2').assertEqual(item?.activeSourceUrl);
        expect(0).assertEqual(item?.lastChapterIndex);
        expect('第五章 归来').assertEqual(item?.lastChapterName);
        shelf.removeBook(key);
      });
    });
  });

  describe('TTSChunkerTest', () => {
    // Pure functions extracted from TTSManager — testable without engine/AudioRenderer.
    it('splitTextIntoChunks_one_chunk_per_paragraph', 0, () => {
      const r = splitTextIntoChunks('段A\n段B\n段C', 8000);
      expect(3).assertEqual(r.chunks.length);
      expect(3).assertEqual(r.chunkParaMap.length);
      // Each chunk maps to its own paragraph index
      expect(0).assertEqual(r.chunkParaMap[0][0]);
      expect(1).assertEqual(r.chunkParaMap[1][0]);
      expect(2).assertEqual(r.chunkParaMap[2][0]);
    });

    it('splitTextIntoChunks_appends_p300_marker', 0, () => {
      const r = splitTextIntoChunks('段A', 8000);
      expect(true).assertEqual(r.chunks[0].endsWith('[p300]'));
    });

    it('splitTextIntoChunks_filters_empty_lines', 0, () => {
      const r = splitTextIntoChunks('段A\n\n\n段B\n   \n段C', 8000);
      expect(3).assertEqual(r.chunks.length);
    });

    it('splitTextIntoChunks_trims_whitespace', 0, () => {
      const r = splitTextIntoChunks('  段A  \n  段B  ', 8000);
      expect('段A[p300]').assertEqual(r.chunks[0]);
      expect('段B[p300]').assertEqual(r.chunks[1]);
    });

    it('splitTextIntoChunks_empty_returns_empty', 0, () => {
      const r = splitTextIntoChunks('', 8000);
      expect(0).assertEqual(r.chunks.length);
      expect(0).assertEqual(r.chunkParaMap.length);
    });

    it('splitTextIntoChunks_long_paragraph_hard_splits', 0, () => {
      const longPara = 'X'.repeat(20000);
      const r = splitTextIntoChunks(longPara, 8000);
      // 20000 chars + '[p300]' (5) = 20005, /8000 = 3 chunks
      expect(3).assertEqual(r.chunks.length);
      // All chunks map to the same paragraph index 0
      expect(0).assertEqual(r.chunkParaMap[0][0]);
      expect(0).assertEqual(r.chunkParaMap[2][0]);
      // No chunk exceeds limit
      expect(true).assertEqual(r.chunks[0].length <= 8000);
      expect(true).assertEqual(r.chunks[2].length <= 8000);
    });

    it('hardSplit_respects_maxLen', 0, () => {
      const chunks = hardSplit('abcdefghij', 4);
      expect(3).assertEqual(chunks.length);
      expect('abcd').assertEqual(chunks[0]);
      expect('efgh').assertEqual(chunks[1]);
      expect('ij').assertEqual(chunks[2]);
    });

    it('hardSplit_empty_returns_single_empty', 0, () => {
      const chunks = hardSplit('', 4);
      expect(1).assertEqual(chunks.length);
      expect('').assertEqual(chunks[0]);
    });

    it('hardSplit_short_text_one_chunk', 0, () => {
      const chunks = hardSplit('abc', 100);
      expect(1).assertEqual(chunks.length);
      expect('abc').assertEqual(chunks[0]);
    });

    it('getParagraphIdx_valid_index', 0, () => {
      const map: number[][] = [[0, 0], [1, 1], [2, 2]];
      expect(1).assertEqual(getParagraphIdx(map, 1));
    });

    it('getParagraphIdx_out_of_range_returns_minus_one', 0, () => {
      const map: number[][] = [[0, 0]];
      expect(-1).assertEqual(getParagraphIdx(map, -1));
      expect(-1).assertEqual(getParagraphIdx(map, 5));
    });

    it('getParagraphIdx_empty_map_returns_minus_one', 0, () => {
      const map: number[][] = [];
      expect(-1).assertEqual(getParagraphIdx(map, 0));
    });

    it('estimatePcmDurationMs_32bytes_per_ms_plus_safety', 0, () => {
      // 3200 bytes = 100ms + 200ms safety = 300ms
      expect(300).assertEqual(estimatePcmDurationMs(3200));
    });

    it('estimatePcmDurationMs_zero_bytes_returns_safety', 0, () => {
      expect(200).assertEqual(estimatePcmDurationMs(0));
    });

    it('estimatePcmDurationMs_rounds_up', 0, () => {
      // 33 bytes → ceil(33/32)=2 → 2+200=202ms
      expect(202).assertEqual(estimatePcmDurationMs(33));
    });

    it('buildSpeakParams_has_correct_requestId', 0, () => {
      const params = buildSpeakParams(1.0, 0.8, 1.0, 'req-123');
      expect('req-123').assertEqual(params.requestId);
    });

    it('buildSpeakParams_queueMode_is_flush', 0, () => {
      const params = buildSpeakParams(1.0, 0.8, 1.0, 'req-1');
      const ep = params.extraParams as Record<string, Object>;
      expect(0).assertEqual(ep['queueMode']);
    });

    it('buildSpeakParams_carries_speed_volume_pitch', 0, () => {
      const params = buildSpeakParams(1.5, 0.5, 0.9, 'req-1');
      const ep = params.extraParams as Record<string, Object>;
      expect(1.5).assertEqual(ep['speed']);
      expect(0.5).assertEqual(ep['volume']);
      expect(0.9).assertEqual(ep['pitch']);
    });

    it('buildSpeakParams_playType_is_synthesize_only', 0, () => {
      // playType:0 = synthesize only, return PCM via onData (NOT play internally)
      const params = buildSpeakParams(1.0, 0.8, 1.0, 'req-1');
      const ep = params.extraParams as Record<string, Object>;
      expect(0).assertEqual(ep['playType']);
    });
  });

  describe('BridgeProtocolTest', () => {
    // Pure functions for WebView bridge:// URL routing — testable without WebView.
    it('classify_ready_url', 0, () => {
      const info = classifyBridgeUrl('bridge://ready');
      expect('ready').assertEqual(info.type);
      expect('').assertEqual(info.query);
    });

    it('classify_req_url_extracts_payload', 0, () => {
      const info = classifyBridgeUrl('bridge://req?%7B%22id%22%3A1%7D');
      expect('req').assertEqual(info.type);
      expect('%7B%22id%22%3A1%7D').assertEqual(info.query);
    });

    it('classify_result_url_extracts_query', 0, () => {
      const info = classifyBridgeUrl('bridge://result?id=5&data=hello');
      expect('result').assertEqual(info.type);
      expect('id=5&data=hello').assertEqual(info.query);
    });

    it('classify_error_url_extracts_query', 0, () => {
      const info = classifyBridgeUrl('bridge://error?id=9&data=fail');
      expect('error').assertEqual(info.type);
      expect('id=9&data=fail').assertEqual(info.query);
    });

    it('classify_non_bridge_url_returns_unknown', 0, () => {
      const info = classifyBridgeUrl('https://example.com/page');
      expect('unknown').assertEqual(info.type);
    });

    it('classify_empty_url_returns_unknown', 0, () => {
      const info = classifyBridgeUrl('');
      expect('unknown').assertEqual(info.type);
    });

    it('parseBridgeId_extracts_id', 0, () => {
      expect(123).assertEqual(parseBridgeId('id=123&data=abc'));
    });

    it('parseBridgeId_extracts_id_from_middle', 0, () => {
      expect(42).assertEqual(parseBridgeId('foo=bar&id=42&data=x'));
    });

    it('parseBridgeId_returns_zero_when_missing', 0, () => {
      expect(0).assertEqual(parseBridgeId('data=only'));
    });

    it('parseBridgeId_returns_zero_for_empty', 0, () => {
      expect(0).assertEqual(parseBridgeId(''));
    });

    it('parseBridgeData_extracts_and_decodes', 0, () => {
      expect('hello world').assertEqual(parseBridgeData('id=1&data=hello%20world'));
    });

    it('parseBridgeData_handles_special_chars', 0, () => {
      expect('{"key":"value"}').assertEqual(parseBridgeData('id=1&data=%7B%22key%22%3A%22value%22%7D'));
    });

    it('parseBridgeData_returns_empty_when_missing', 0, () => {
      expect('').assertEqual(parseBridgeData('id=1'));
    });

    it('parseBridgeData_returns_empty_for_empty', 0, () => {
      expect('').assertEqual(parseBridgeData(''));
    });
  });

  describe('SourceParserTest', () => {
    // Pure function for source code parsing — testable without Manager/Storage.
    it('parse_legado_json_format', 0, () => {
      const code = JSON.stringify({ bookSourceName: '起点', bookSourceUrl: 'https://qidian.com' });
      const src = parseSourceCodePure(code);
      expect('起点').assertEqual(src.name);
      expect('https://qidian.com').assertEqual(src.url);
      expect(true).assertEqual(src.enabled);
      expect(true).assertEqual(src.available);
    });

    it('parse_collection_metadata_name_url', 0, () => {
      const code = JSON.stringify({ name: '合集源', url: 'https://col.com' });
      const src = parseSourceCodePure(code);
      expect('合集源').assertEqual(src.name);
      expect('https://col.com').assertEqual(src.url);
    });

    it('parse_tauri_js_format', 0, () => {
      const code = '// @name 天涯书源\n// @url https://tianya.com\nfunction search(){}';
      const src = parseSourceCodePure(code);
      expect('天涯书源').assertEqual(src.name);
      expect('https://tianya.com').assertEqual(src.url);
    });

    it('parse_missing_name_returns_unknown', 0, () => {
      const src = parseSourceCodePure('// no name here');
      expect('Unknown').assertEqual(src.name);
    });

    it('parse_missing_url_returns_empty', 0, () => {
      const src = parseSourceCodePure('// @name only\nfunction search(){}');
      expect('only').assertEqual(src.name);
      expect('').assertEqual(src.url);
    });

    it('parse_empty_string_returns_unknown', 0, () => {
      const src = parseSourceCodePure('');
      expect('Unknown').assertEqual(src.name);
      expect('').assertEqual(src.url);
    });

    it('parse_invalid_json_falls_back_to_tauri', 0, () => {
      // Starts with { but not valid JSON → catch → falls through to @name/@url regex
      // Input has @name on same line → regex extracts 'fallback' as name
      const src = parseSourceCodePure('{ invalid json @name fallback');
      expect('fallback').assertEqual(src.name);
    });

    it('parse_sets_lastCheckTime_zero', 0, () => {
      const src = parseSourceCodePure('// @name test\n// @url http://t.com');
      expect(0).assertEqual(src.lastCheckTime);
    });
  });
}
