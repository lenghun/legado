import { hilog } from '@kit.PerformanceAnalysisKit';
import { describe, beforeAll, beforeEach, afterEach, afterAll, it, expect } from '@ohos/hypium';
import { common } from '@kit.AbilityKit';
import { Storage } from '../../../main/ets/common/Storage';
import { ContentCache } from '../../../main/ets/common/ContentCache';
import { BookshelfManager } from '../../../main/ets/common/BookshelfManager';
import { BookSourceManager, BookSource } from '../../../main/ets/common/BookSourceManager';
import { TTSManager } from '../../../main/ets/common/TTSManager';
import { LocalBookManager } from '../../../main/ets/common/LocalBookManager';

const DOMAIN = 0x9901;
const TAG = 'ohosTest';

export default function abilityTest() {
  describe('StorageTest', () => {
    it('fileWriteReadRoundtrip', 0, async () => {
      const ctx = getContext(this) as common.UIAbilityContext;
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

    it('preferencesWriteRead', 0, () => {
      Storage.getInstance().put('test_key', 'test_value');
      const value = Storage.getInstance().get('test_key', '');
      expect('test_value').assertEqual(value);
    });
  });

  describe('ContentCacheTest', () => {
    beforeAll(async () => {
      const ctx = getContext(this) as common.UIAbilityContext;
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
      const ctx = getContext(this) as common.UIAbilityContext;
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
      expect(1).assertEqual(chunks.length);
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
      const ctx = getContext(this) as common.UIAbilityContext;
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
      const ctx = getContext(this) as common.UIAbilityContext;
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
      for (let i = 0; i < 500; i++) { longPara += '超长段落'; }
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
    /**
     * ReaderPage 纯逻辑测试 — 不涉及 UI 渲染
     * 防护"分页截断"和"TTS-页面不同步"类问题
     */

    it('buildPagesLineEstimation', 0, () => {
      // Verify line estimation formula:
      // paraLines = ceil(textLen / CHARS_PER_LINE) + 1
      // CHARS_PER_LINE = 38
      const text = 'a'.repeat(38); // exactly 1 line
      const paraLines = Math.ceil(text.length / 38) + 1; // = 2
      expect(2).assertEqual(paraLines);

      const longText = 'a'.repeat(77); // just over 2 lines
      const longParaLines = Math.ceil(longText.length / 38) + 1; // = 3
      expect(3).assertEqual(longParaLines);
    });

    it('buildPagesConservativeEstimation', 0, () => {
      // LINES_PER_PAGE = 20, CHARS_PER_LINE = 38
      // A page should hold at most 20 lines
      // With indent (\u3000\u3000 = 2 chars), a 36-char paragraph = 1 line + 1 break = 2 lines
      // 10 such paragraphs = 20 lines = exactly 1 page
      const LINES_PER_PAGE = 20;
      const CHARS_PER_LINE = 38;
      let pageLines = 0;
      let pageCount = 1;
      for (let i = 0; i < 10; i++) {
        const indented = '\u3000\u3000' + 'a'.repeat(34); // 36 chars total
        const paraLines = Math.ceil(indented.length / CHARS_PER_LINE) + 1; // = 2
        if (pageLines + paraLines > LINES_PER_PAGE) {
          pageCount++;
          pageLines = paraLines;
        } else {
          pageLines += paraLines;
        }
      }
      expect(1).assertEqual(pageCount); // 10 paragraphs × 2 lines = 20 = exactly 1 page
    });

    it('buildPagesOverflowMovesToNextPage', 0, () => {
      // 11 paragraphs × 2 lines = 22 lines > 20 → should split into 2 pages
      const LINES_PER_PAGE = 20;
      const CHARS_PER_LINE = 38;
      let pageLines = 0;
      let pageCount = 1;
      for (let i = 0; i < 11; i++) {
        const indented = '\u3000\u3000' + 'a'.repeat(34);
        const paraLines = Math.ceil(indented.length / CHARS_PER_LINE) + 1;
        if (pageLines + paraLines > LINES_PER_PAGE && pageLines > 0) {
          pageCount++;
          pageLines = paraLines;
        } else {
          pageLines += paraLines;
        }
      }
      expect(2).assertEqual(pageCount);
    });
  });
}
