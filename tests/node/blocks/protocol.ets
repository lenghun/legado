import { verifyAndLoadChapters } from '../../../entry/src/main/ets/common/ChapterLoader';
import { findChapterByName } from '../../../entry/src/main/ets/common/ChapterMatch';
import { getMatchType } from '../../../entry/src/main/ets/common/SearchSort';
import { hardSplit } from '../../../entry/src/main/ets/common/TTSChunker';
import { paginate } from '../../../entry/src/main/ets/common/Pagination';
import { sleepTimerNextState } from '../../../entry/src/main/ets/common/ReadingFlow';
import { sortResults } from '../../../entry/src/main/ets/common/SearchSort';
import { classifyBridgeUrl, parseBridgeId, parseBridgeData } from '../../../entry/src/main/ets/common/BridgeProtocol';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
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
      expect('other').assertEqual(info.type);
    });

    it('classify_empty_url_returns_unknown', 0, () => {
      const info = classifyBridgeUrl('');
      expect('other').assertEqual(info.type);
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

import { parseChapters, findChapterHeadings } from '../../../entry/src/main/ets/common/TxtParser';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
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

import { extractBookNameFromUri } from '../../../entry/src/main/ets/common/LocalBookImport';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('LocalBookImportNameTest', () => {
    it('extractBookNameFromUri_chineseFilename_decoded', 0, () => {
      // 模拟 picker 返回的 URI：文件名"记录随笔.txt"被编码为 %E8%AE%B0%E5%BD%95%E9%9A%8F%E7%AC%94.txt
      const uri = 'file://docs/storage/CurrentUser/%E8%AE%B0%E5%BD%95%E9%9A%8F%E7%AC%94.txt';
      const name = extractBookNameFromUri(uri);
      expect('记录随笔').assertEqual(name);
    });

    it('extractBookNameFromUri_plainAscii_noChange', 0, () => {
      const uri = 'file://docs/storage/test.txt';
      const name = extractBookNameFromUri(uri);
      expect('test').assertEqual(name);
    });

    it('extractBookNameFromUri_mixedChineseAscii_decoded', 0, () => {
      // "剑来.txt" → %E5%89%91%E6%9D%A5.txt
      const uri = 'file://docs/storage/%E5%89%91%E6%9D%A5.txt';
      const name = extractBookNameFromUri(uri);
      expect('剑来').assertEqual(name);
    });

    it('extractBookNameFromUri_noExtension_decoded', 0, () => {
      const uri = 'file://docs/storage/%E6%B5%8B%E8%AF%95';
      const name = extractBookNameFromUri(uri);
      expect('测试').assertEqual(name);
    });

    it('extractBookNameFromUri_emptyUri_returnsUnknown', 0, () => {
      expect('未知').assertEqual(extractBookNameFromUri(''));
    });

    it('extractBookNameFromUri_uppercaseTxtExtension_stripped', 0, () => {
      const uri = 'file://docs/storage/%E8%AE%B0%E5%BD%95.TXT';
      const name = extractBookNameFromUri(uri);
      expect('记录').assertEqual(name);
    });

    it('extractBookNameFromUri_malformedPercent_fallbackToRaw', 0, () => {
      // %ZZ 不是合法 percent-encoding — decodeURI 抛异常后回退到原文。
      const uri = 'file://docs/storage/%ZZtest.txt';
      const name = extractBookNameFromUri(uri);
      expect('%ZZtest').assertEqual(name);
    });

    it('extractBookNameFromUri_bomEncodedFilename_decoded', 0, () => {
      // BOM (U+FEFF) 编码的文件名：URI 中包含 %EF%BB%BF (UTF-8 BOM) 前缀，
      // 解码后应正确显示中文名，BOM 前缀应被视为文件名的一部分而非特殊字符。
      // BOM 头 %EF%BB%BF + "测试.txt" 的 percent-encoding
      const uri = 'file://docs/storage/%EF%BB%BF%E6%B5%8B%E8%AF%95.txt';
      const name = extractBookNameFromUri(uri);
      // BOM 字符 U+FEFF 会保留在解码结果中，但文件名主体应正确显示
      expect('\uFEFF测试').assertEqual(name);
    });

    it('extractBookNameFromUri_extraLongChineseFilename_decoded', 0, () => {
      // 超长中文文件名（200+ 字符）：构造 210 个"测"字，
      // percent-encode 后拼入 URI，解码后应完整显示 210 个"测"字。
      const longName = '测'.repeat(210);
      const encoded = encodeURIComponent(longName) + '.txt';
      const uri = 'file://docs/storage/' + encoded;
      const name = extractBookNameFromUri(uri);
      expect(longName).assertEqual(name);
    });
  });

import { LocalBookManager } from '../../../entry/src/main/ets/common/LocalBookManager';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('LocalBookCacheEvictionTest', () => {
    // Node-only套件：transpile后private可直达（同TTSStartWatchdogTest先例）
    // 简报15-A(P1内存审计): 导入不灌全文缓存 + 换书清他书缓存
    it('importBook_noChapterCacheFill', 0, async () => {
      const lbm = LocalBookManager.getInstance();
      lbm.chapterCache.clear();
      const r = await lbm.importBook('缓存审计测试书', '第一章 起\n正文甲\n第二章 承\n正文乙');
      // 前置自检：确实解析出了章节（保证断言有效性）
      expect(true).assertEqual(r.chapters.length > 0);
      // 导入切章后已写盘持久化——内存Map不应含全文
      expect(0).assertEqual(lbm.chapterCache.size);
    });

    it('getChapterContent_miss_evictsOtherBooks', 0, () => {
      const lbm = LocalBookManager.getInstance();
      lbm.chapterCache.clear();
      lbm.chapterCache.set('bookA/0', '旧书章0');
      lbm.chapterCache.set('bookA/1', '旧书章1');
      lbm.getChapterContent('bookB', 0);
      // 换书阅读：miss路径应清掉非当前书的缓存键（fileIo stub返回Proxy非字符串→断言键不断言值）
      expect(false).assertEqual(lbm.chapterCache.has('bookA/0'));
      expect(false).assertEqual(lbm.chapterCache.has('bookA/1'));
    });

    it('getChapterContentAsync_miss_evictsOtherBooks', 0, () => {
      const lbm = LocalBookManager.getInstance();
      lbm.chapterCache.clear();
      lbm.chapterCache.set('bookA/0', '旧书章0');
      // 注意：不能 await —— readTextSync stub 返回 Proxy（thenable），
      // async方法 return Proxy 会导致 promise 永不 settle（Node harness 已知陷阱）。
      // 驱逐逻辑在 miss 路径同步执行，无需等待；断言键而非值。
      lbm.getChapterContentAsync('bookC', 0);
      expect(false).assertEqual(lbm.chapterCache.has('bookA/0'));
    });
  });

import { handleQRScanResult, extractUrlFromScanResult } from '../../../entry/src/main/ets/common/QRImport';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('QRImportTest', () => {
    it('handleQRScanResult_validUrl_returnsImport', 0, () => {
      expect('import').assertEqual(handleQRScanResult('https://example.com/source.json'));
    });

    it('handleQRScanResult_emptyString_returnsEmpty', 0, () => {
      expect('empty').assertEqual(handleQRScanResult(''));
    });

    it('handleQRScanResult_whitespaceOnly_returnsEmpty', 0, () => {
      expect('empty').assertEqual(handleQRScanResult('   '));
    });

    it('extractUrlFromScanResult_normalUrl_returnsUrl', 0, () => {
      const url = 'https://example.com/source.json';
      expect(url).assertEqual(extractUrlFromScanResult(url));
    });

    it('extractUrlFromScanResult_urlWithWhitespace_trimmed', 0, () => {
      expect('https://example.com/source.json').assertEqual(extractUrlFromScanResult('  https://example.com/source.json  '));
    });

    it('extractUrlFromScanResult_empty_returnsEmpty', 0, () => {
      expect('').assertEqual(extractUrlFromScanResult(''));
    });

    it('extractUrlFromScanResult_mockScanResult_correctUrl', 0, () => {
      // 模拟 scanBarcode.startScanForResult 返回的 originalValue
      const mockScanResult = 'https://api.example.com/booksource/collection.json';
      expect(mockScanResult).assertEqual(extractUrlFromScanResult(mockScanResult));
    });
  });

import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('MutationTest', () => {

    // === sortResults 不变式 ===

    // 不变式：结果长度 = 输入长度
    it('MUT_sortResults_length_equals_input', 0, () => {
      const results: SearchResult[] = [
        { name: '斗破苍穹', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 3, isLocal: false, chapterCount: -1 },
        { name: '斗破苍穹全集', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1 },
        { name: '凡人修仙', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 5, isLocal: false, chapterCount: -1 },
      ];
      const sorted = sortResults(results, '斗破苍穹');
      expect(sorted.length).assertEqual(results.length);
    });

    // M1 变异：升序变降序 → matchType 非递增不变式失败
    it('MUT_sortResults_matchType_non_decreasing', 0, () => {
      const results: SearchResult[] = [
        { name: '斗破苍穹全集', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1 },
        { name: '斗破苍穹', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 3, isLocal: false, chapterCount: -1 },
        { name: '斗破苍穹 外传', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 2, isLocal: false, chapterCount: -1 },
        { name: '凡人修仙', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 5, isLocal: false, chapterCount: -1 },
      ];
      const sorted = sortResults(results, '斗破苍穹');
      // 排序后 matchType 应非递减（equal(0) → tags(1) → contains(2) → other(3)）
      for (let i = 1; i < sorted.length; i++) {
        const prev = getMatchType(sorted[i - 1].name, '斗破苍穹');
        const curr = getMatchType(sorted[i].name, '斗破苍穹');
        expect(true).assertEqual(curr >= prev);
      }
    });

    // M2 变异：不拷贝入参直接 sort → 入参被修改
    it('MUT_sortResults_does_not_mutate_input', 0, () => {
      const results: SearchResult[] = [
        { name: 'B', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 1, isLocal: false, chapterCount: -1 },
        { name: 'A', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 2, isLocal: false, chapterCount: -1 },
        { name: 'C', author: '', bookUrl: '', coverUrl: '', lastChapter: '', sourceCount: 3, isLocal: false, chapterCount: -1 },
      ];
      const originalNames: string[] = [];
      for (const r of results) { originalNames.push(r.name); }
      sortResults(results, 'A');
      for (let i = 0; i < results.length; i++) {
        expect(originalNames[i]).assertEqual(results[i].name);
      }
    });

    // === paginate 不变式 ===

    // M3 (splitPos -1) + M4 (不加换行符) → 内容丢失
    it('MUT_paginate_content_preserved', 0, () => {
      const paragraphs = ['第一段内容', '第二段比较长的内容用来测试分页', '第三段'];
      let inputChars = 0;
      for (const p of paragraphs) { inputChars += p.length; }
      const result = paginate(paragraphs, 14, 17, 2);
      const pageChars = result.content.join('').length;
      expect(true).assertEqual(pageChars >= inputChars);
    });

    // 不变式：paraStart 长度 = content 长度
    it('MUT_paginate_paraStart_length_equals_content', 0, () => {
      const paragraphs = ['短段', '比较长的段落内容用来测试', 'a'.repeat(300), '尾段'];
      const result = paginate(paragraphs, 14, 17, 2);
      expect(result.paraStart.length).assertEqual(result.content.length);
    });

    // === hardSplit 不变式 ===

    // M5 变异：maxLen+1 → 每块超限
    it('MUT_hardSplit_each_chunk_within_maxLen', 0, () => {
      const text = 'a'.repeat(100);
      const maxLen = 30;
      const chunks = hardSplit(text, maxLen);
      for (const chunk of chunks) {
        expect(true).assertEqual(chunk.length <= maxLen);
      }
    });

    it('MUT_hardSplit_boundary_exact_division', 0, () => {
      const chunks = hardSplit('abcdef', 2);
      expect(3).assertEqual(chunks.length);
      for (const chunk of chunks) {
        expect(true).assertEqual(chunk.length <= 2);
      }
    });

    // === findChapterByName 不变式 ===

    // M6 变异：返回 i+1 → 最后一个匹配返回 length（越界）
    it('MUT_findChapterByName_result_in_bounds', 0, () => {
      const list: ChapterItem[] = [
        { name: '第一章', url: '/u1' },
        { name: '第二章', url: '/u2' },
        { name: '第三章', url: '/u3' },
      ];
      const idx1 = findChapterByName(list, '第一章');
      const idx3 = findChapterByName(list, '第三章');
      const idxNotFound = findChapterByName(list, '不存在');
      const idxEmpty = findChapterByName(list, '');
      expect(true).assertEqual(idx1 >= 0 && idx1 < list.length);
      expect(true).assertEqual(idx3 >= 0 && idx3 < list.length);
      expect(-1).assertEqual(idxNotFound);
      expect(-1).assertEqual(idxEmpty);
    });

    it('MUT_findChapterByName_empty_list_safe', 0, () => {
      const list: ChapterItem[] = [];
      const result = findChapterByName(list, 'test');
      expect(true).assertEqual(result === -1 || result < list.length);
    });

    // === sleepTimerNextState 不变式 ===

    // M7 变异：30 改为 15 → 循环不匹配 → 无法回到 0
    it('MUT_sleepTimerNextState_six_steps_return_to_zero', 0, () => {
      let state = 0;
      for (let i = 0; i < 6; i++) {
        state = sleepTimerNextState(state);
      }
      expect(0).assertEqual(state);
    });

    it('MUT_sleepTimerNextState_cycle_values_valid', 0, () => {
      const validValues: number[] = [0, 30, 60, 90, 120, -1];
      let state = 0;
      for (let i = 0; i < 7; i++) {
        state = sleepTimerNextState(state);
        expect(true).assertEqual(validValues.includes(state));
      }
    });
  });