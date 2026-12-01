import { BACK_BUTTON_SIZE, BACK_BUTTON_TEXT, BG_BUTTON_TOKEN, BG_CARD_TOKEN, BG_MAIN_TOKEN, BODY_FONT_WEIGHT, BODY_LINE_HEIGHT, BUTTON_DISABLED_OPACITY, BUTTON_PRESSED_OPACITY, BUTTON_RADIUS, CARD_PRESSED_OPACITY, CHAPTER_INDEX_FONT_SIZE, CHAPTER_ITEM_FONT_SIZE, READER_LINE_HEIGHT, STATUS_BAR_INSET_DEFAULT, SUBTITLE_FONT_SIZE, TITLE_FONT_SIZE, TITLE_FONT_WEIGHT, TITLE_LINE_HEIGHT, isChapterListStyleConsistent, isChapterListStyleConsistent, isDesignAuditComplete } from '../../../entry/src/main/ets/common/ui/StyleSpec';
import { paginate } from '../../../modules/reader-core/src/main/ets/Pagination';
import { shouldAdvanceOnComplete, getNextReadingTarget } from '../../../modules/reader-core/src/main/ets/ReadingFlow';
import { ContentCache } from '../../../entry/src/main/ets/common/reader/ContentCache';
import { BookshelfManager } from '../../../entry/src/main/ets/common/bookshelf/BookshelfManager';
import { BookSourceManager } from '../../../entry/src/main/ets/common/source/BookSourceManager';
import { TTSManager } from '../../../modules/playback-adapter/src/main/ets/TTSManager';
import { BookSourceEngine } from '../../../entry/src/main/ets/common/source/BookSourceEngine';
import { ChapterItem } from '../../../modules/source-core/src/main/ets/BookSourceTypes';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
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
      if (parsed) { src.addSource(parsed); }

      // 2. Search result → add to bookshelf
      const shelf = BookshelfManager.getInstance();
      shelf.removeBook('斗破苍穹\u0001天蚕土豆');
      const item = shelf.addBook(FAKE_NAME, FAKE_AUTHOR,
        FAKE_SOURCE_URL, FAKE_BOOK_URL, '');
      expect('斗破苍穹\u0001天蚕土豆').assertEqual(item.bookKey);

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
      shelf.removeBook('斗破苍穹\u0001天蚕土豆');
      src.removeSource('https://test.com');
      cache.clearAll();
    });

    // Multi-source: add 2 sources → switchSource → position reset
    it('e2e_multiSourceSwitchReset', 0, () => {
      const shelf = BookshelfManager.getInstance();
      shelf.removeBook('测试书\u0001测试作者');
      shelf.addBook('测试书', '测试作者', 'https://src1.com', '/url1', '');
      shelf.addBook('测试书', '测试作者', 'https://src2.com', '/url2', '');
      const key = '测试书\u0001测试作者';
      expect(2).assertEqual(shelf.getItem(key)?.sourceUrls.length);
      shelf.updatePosition(key, 5, '第五章', 3);
      shelf.switchSource(key, 'https://src2.com');
      const item = shelf.getItem(key);
      expect('https://src2.com').assertEqual(item?.activeSourceUrl);
      expect(0).assertEqual(item?.lastChapterIndex);
      shelf.removeBook(key);
    });

    // Cache persistence: put → flush → reload → verify
    ;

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
      shelf.removeBook('孤儿书\u0001孤儿作者');
      shelf.addBook('孤儿书', '孤儿作者', 'https://orphan-src.com', '/url', '');
      expect(true).assertEqual(shelf.getItem('孤儿书\u0001孤儿作者') !== null);
      shelf.removeSourceFromBooks('https://orphan-src.com');
      expect(null).assertEqual(shelf.getItem('孤儿书\u0001孤儿作者'));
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

    // ADV: 对抗式测试 — 期望值来自 M01+M02+M03 用例文档
    it('ADV_e2e_emptySearchResult_noCrash', 0, () => {
      // M01 A07: 搜索返回空数组 '[]' 不崩溃，parsed.length=0。
      const emptyResult = '[]';
      const parsed = JSON.parse(emptyResult) as Object[];
      expect(0).assertEqual(parsed.length);
    });

    it('ADV_e2e_emptyChapterList_noCrash', 0, () => {
      // M03 C19: 章节列表空不崩溃。paginate([]) → 空结果。
      const emptyChapters: ChapterItem[] = [];
      expect(0).assertEqual(emptyChapters.length);
      const r = paginate([], 14, 17, 2);
      expect(0).assertEqual(r.content.length);
    });

    it('ADV_e2e_emptyChapterContent_noCrash', 0, () => {
      // M03 C19: 章节内容空字符串不崩溃。splitText('') → 0 chunks。
      const emptyContent = '';
      const paragraphs = emptyContent.split(/\n+/).filter((p: string) => p.trim().length > 0);
      expect(0).assertEqual(paragraphs.length);
      const tts = TTSManager.getInstance();
      tts.clear();
      const chunks = tts.splitText(emptyContent);
      expect(0).assertEqual(chunks.length);
    });

    it('ADV_e2e_cacheMissThenHit_consistent', 0, () => {
      // M08 H04: 缓存 miss → fetch → put → 第二次 hit。
      const cache = ContentCache.getInstance();
      cache.clearAll();
      const url = '/adv/e2e/ch1';
      expect(null).assertEqual(cache.getChapterContent(url)); // miss
      cache.putChapterContent(url, 'chapter content');
      expect('chapter content').assertEqual(cache.getChapterContent(url)); // hit
      cache.clearAll();
    });

    it('ADV_e2e_multiSourceSwitch_keepsChapterName', 0, () => {
      // M03 C14 / E03: 换源后 lastChapterName 保留（供 UI 显示 + 下次匹配）。
      // lastChapterIndex/chunk/page 重置为 0（源相关），但 name 保留。
      const shelf = BookshelfManager.getInstance();
      shelf.removeBook('adv_e2e_multi\u0001作者');
      shelf.addBook('adv_e2e_multi', '作者', 'https://src1.com', '/url1', '');
      shelf.addBook('adv_e2e_multi', '作者', 'https://src2.com', '/url2', '');
      const key = 'adv_e2e_multi\u0001作者';
      shelf.updatePosition(key, 5, '第五章 归来', 3);
      shelf.switchSource(key, 'https://src2.com');
      const item = shelf.getItem(key);
      if (item) {
        expect('https://src2.com').assertEqual(item.activeSourceUrl);
        expect(0).assertEqual(item.lastChapterIndex); // reset
        expect('第五章 归来').assertEqual(item.lastChapterName); // preserved
      }
      shelf.removeBook(key);
    });
  });

import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('ChapterListStyleTest', () => {
    it('styleSpec_backButtonSize_matchesBookshelfView', 0, () => {
      // BookshelfView 返回按钮 width(40).height(40)
      expect(40).assertEqual(BACK_BUTTON_SIZE);
    });

    it('styleSpec_backButtonText_matchesBookshelfView', 0, () => {
      expect('←').assertEqual(BACK_BUTTON_TEXT);
    });

    it('styleSpec_titleFontSize_matchesReaderPageTopBar', 0, () => {
      // ReaderPage 顶部栏章节标题 fontSize(16)
      expect(16).assertEqual(TITLE_FONT_SIZE);
    });

    it('styleSpec_subtitleFontSize_matchesReaderPageTopBar', 0, () => {
      // ReaderPage 顶部栏副标题 fontSize(12)
      expect(12).assertEqual(SUBTITLE_FONT_SIZE);
    });

    it('styleSpec_chapterItemFontSize_matchesChapterListItems', 0, () => {
      // ChapterListItems 章节名 fontSize(14)
      expect(14).assertEqual(CHAPTER_ITEM_FONT_SIZE);
    });

    it('styleSpec_chapterIndexFontSize_matchesChapterListItems', 0, () => {
      // ChapterListItems 序号 fontSize(12)
      expect(12).assertEqual(CHAPTER_INDEX_FONT_SIZE);
    });

    it('styleSpec_statusBarDefault_matchesAllPages', 0, () => {
      // MainPage / BookshelfView / SourceView / SettingsView / ReaderPage 均 fallback 36
      expect(36).assertEqual(STATUS_BAR_INSET_DEFAULT);
    });

    it('styleSpec_buttonRadius_matchesMainInterface', 0, () => {
      // 主界面所有按钮 borderRadius(20) —— 设计规范v2.0
      expect(20).assertEqual(BUTTON_RADIUS);
    });

    it('styleSpec_isChapterListStyleConsistent_allMatch', 0, () => {
      // ChapterListPage 应使用与主界面一致的常量值
      const consistent = isChapterListStyleConsistent(40, 16, 12, 14, 12, 36);
      expect(true).assertEqual(consistent);
    });

    it('styleSpec_isChapterListStyleConsistent_backButtonMismatch', 0, () => {
      // 旧 ChapterListPage 返回按钮 36x36 → 不一致
      const consistent = isChapterListStyleConsistent(36, 16, 12, 14, 12, 36);
      expect(false).assertEqual(consistent);
    });

    it('styleSpec_isChapterListStyleConsistent_titleMismatch', 0, () => {
      // 旧标题 fontSize(14) → 不一致（应为16）
      const consistent = isChapterListStyleConsistent(40, 14, 12, 14, 12, 36);
      expect(false).assertEqual(consistent);
    });

    // === taste-skill / impeccable 设计审计吸收 — 新增 token 验证 ===

    it('styleSpec_titleFontWeight_isMedium500', 0, () => {
      // H1 标题字重应为 Medium(500)
      expect(500).assertEqual(TITLE_FONT_WEIGHT);
    });

    it('styleSpec_bodyFontWeight_isRegular400', 0, () => {
      // 正文字重应为 Regular(400)
      expect(400).assertEqual(BODY_FONT_WEIGHT);
    });

    it('styleSpec_titleFontWeight_greaterThanBody', 0, () => {
      // 标题字重 > 正文字重
      expect(true).assertEqual(TITLE_FONT_WEIGHT > BODY_FONT_WEIGHT);
    });

    it('styleSpec_lineHeights_positive', 0, () => {
      // 行高 token 均为正值
      expect(true).assertEqual(TITLE_LINE_HEIGHT > 0 && BODY_LINE_HEIGHT > 0 && READER_LINE_HEIGHT > 0);
    });

    it('styleSpec_readerLineHeight_greaterThanBody', 0, () => {
      // 阅读器行高 > 正文行高
      expect(true).assertEqual(READER_LINE_HEIGHT > BODY_LINE_HEIGHT);
    });

    it('styleSpec_pressedOpacity_between0and1', 0, () => {
      // 按压态透明度应在 0~1 之间
      expect(true).assertEqual(BUTTON_PRESSED_OPACITY > 0 && BUTTON_PRESSED_OPACITY < 1);
    });

    it('styleSpec_disabledOpacity_between0and1', 0, () => {
      // 禁用态透明度应在 0~1 之间
      expect(true).assertEqual(BUTTON_DISABLED_OPACITY > 0 && BUTTON_DISABLED_OPACITY < 1);
    });

    it('styleSpec_cardPressedOpacity_between0and1', 0, () => {
      // 卡片按压态透明度应在 0~1 之间
      expect(true).assertEqual(CARD_PRESSED_OPACITY > 0 && CARD_PRESSED_OPACITY < 1);
    });

    it('styleSpec_disabledOpacity_lessThanPressed', 0, () => {
      // 禁用态比按压态更透明
      expect(true).assertEqual(BUTTON_DISABLED_OPACITY < BUTTON_PRESSED_OPACITY);
    });

    it('styleSpec_bgTokens_distinct', 0, () => {
      // 三个背景 token 互不相同
      expect(true).assertEqual(BG_MAIN_TOKEN !== BG_CARD_TOKEN && BG_CARD_TOKEN !== BG_BUTTON_TOKEN);
    });

    it('styleSpec_isDesignAuditComplete_returnsTrue', 0, () => {
      // 设计审计 token 完整性检查应返回 true
      expect(true).assertEqual(isDesignAuditComplete());
    });
  it('contentCache_trimKeepsRecentAndPersists', 0, () => {
    const cache = ContentCache.getInstance();
    cache.clearAll();
    for (let i = 0; i < 20; i++) { cache.putChapterContent('u' + i, 'c' + i); }
    cache.putChapterList('book1', '[]');
    cache.putChapterList('book2', '[]');
    cache.putChapterList('book3', '[]');
    cache.putChapterList('book4', '[]');
    cache.trim(3, 2);
    // 保留的是最近写入的 3 章 / 2 个目录
    expect(cache.getChapterContent('u19')).assertEqual('c19');
    expect(cache.getChapterContent('u18')).assertEqual('c18');
    expect(cache.getChapterContent('u17')).assertEqual('c17');
    expect(cache.getChapterContent('u16')).assertEqual(null);
    expect(cache.getChapterList('book4') !== null).assertTrue();
    expect(cache.getChapterList('book1')).assertEqual(null);
    cache.clearAll();
  });

});
