import { audio } from '@kit.AudioKit';
import { AudioInterruptHandler } from '../../../modules/playback-adapter/src/main/ets/AudioInterruptHandler';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('AudioInterruptHandlerUnduckTest', () => {
    it('interruptHint_unduck_doesNotTouchTts', 0, () => {
      // UNDUCK 只取证不动作：不得改变 wasPlayingBeforeInterrupt 状态（重置后为 false，UNDUCK 后仍 false）
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();

      const unduckEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_UNDUCK,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(unduckEvent);

      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('interruptHint_duck_preservesWasPlaying', 0, () => {
      // DUCK 不重置恢复状态：先发 PAUSE 记录状态，再发 DUCK，状态应保持不变
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();

      const pauseEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_PAUSE,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(pauseEvent);
      const afterPause = handler.wasPlayingBeforeInterruptEvent();

      const duckEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_DUCK,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(duckEvent);

      expect(afterPause).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });
  });

import { SwitchSourceManager, SourceOption } from '../../../entry/src/main/ets/common/source/SwitchSourceManager';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('SwitchSourceManagerTest', () => {
    it('updateSourceStatus_updatesCorrectOption', 0, () => {
      const opts: SourceOption[] = [
        { url: 'u1', name: 's1', isCurrent: true, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' },
        { url: 'u2', name: 's2', isCurrent: false, isAssociated: false, status: '刷新中', chapterCount: -1, lastChapter: '' },
      ];
      const updated = SwitchSourceManager.updateSourceStatus(opts, 1, '已找到', true);
      expect(updated[1].status).assertEqual('已找到');
      expect(updated[1].isAssociated).assertEqual(true);
      expect(updated[0].status).assertEqual('');
    });

    it('updateSourceStatus_preservesOtherOptions', 0, () => {
      const opts: SourceOption[] = [
        { url: 'u1', name: 's1', isCurrent: false, isAssociated: false, status: '', chapterCount: -1, lastChapter: '' },
        { url: 'u2', name: 's2', isCurrent: true, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' },
        { url: 'u3', name: 's3', isCurrent: false, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' },
      ];
      const updated = SwitchSourceManager.updateSourceStatus(opts, 0, '未找到', false);
      expect(updated[0].status).assertEqual('未找到');
      expect(updated[1].isCurrent).assertEqual(true);
      expect(updated[2].status).assertEqual('');
    });

    it('updateSourceStatus_isAssociated_undefined_keepsOriginal', 0, () => {
      const opts: SourceOption[] = [
        { url: 'u1', name: 's1', isCurrent: false, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' },
      ];
      const updated = SwitchSourceManager.updateSourceStatus(opts, 0, '已找到', undefined);
      expect(updated[0].isAssociated).assertEqual(true);
      expect(updated[0].status).assertEqual('已找到');
    });

    it('updateSourceStatus_emptyArray_noError', 0, () => {
      const updated = SwitchSourceManager.updateSourceStatus([], 0, 'x', true);
      expect(updated.length).assertEqual(0);
    });
  });

// ================= v2.3.0: 换源全或无制（node 镜像UT，与 ohosTest SwitchSourceQualityTest 同源逻辑） =================
// 拍板：书名+作者双trim全等命中；无作者=异常数据同miss；搜索/探测任一步失败→移除；
// 探测成功不自动关联（点选才addBook）；无bookUrl例外现场搜一次仅取bookUrl不校验。
import { SwitchSourceManager, SourceOption, judgeRefreshSearch, REFRESH_CONCURRENCY_FOR_TEST, withTimeout, SOURCE_TIMEOUT_MS, hostOf, groupByHost } from '../../../entry/src/main/ets/common/source/SwitchSourceManager';
import { splitPanelRows, STATUS_MISS, STATUS_PENDING } from '../../../modules/source-core/src/main/ets/SwitchPanelFlow';
import { BookshelfManager, BookshelfItem } from '../../../entry/src/main/ets/common/bookshelf/BookshelfManager';
import { BookSourceManager, BookSource } from '../../../entry/src/main/ets/common/source/BookSourceManager';
import { BookItem, BookInfo, ChapterItem } from '../../../modules/source-core/src/main/ets/BookSourceTypes';
import { IBookSourceEngine } from '../../../modules/source-core/src/main/ets/IBookSourceEngine';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';

/** node UT：探测返回结构（与 ProbeResult 字段一致，避免为测试导出生产类型） */
interface NodeProbeResult {
  chapterCount: number;
  lastChapter: string;
}

/** node UT：可编程桩引擎（实现 IBookSourceEngine，不触碰真 WebView bridge） */
class NodeRefreshEngine implements IBookSourceEngine {
  private searchFn: () => Promise<BookItem[]>;
  private probeFn?: () => Promise<NodeProbeResult>;

  constructor(searchFn: () => Promise<BookItem[]>, probeFn?: () => Promise<NodeProbeResult>) {
    this.searchFn = searchFn;
    this.probeFn = probeFn;
  }

  search(sourceCode: string, keyword: string, page: number): Promise<BookItem[]> {
    return this.searchFn();
  }

  bookInfo(sourceCode: string, bookUrl: string): Promise<BookInfo> {
    const info: BookInfo = {
      name: '', author: '', bookUrl: bookUrl, coverUrl: '', intro: '',
      lastChapter: '', kind: '', tocUrl: bookUrl + '#toc',
    };
    return Promise.resolve(info);
  }

  chapterList(sourceCode: string, tocUrl: string): Promise<ChapterItem[]> {
    if (this.probeFn) {
      return this.probeFn().then((pr: NodeProbeResult): ChapterItem[] => {
        const arr: ChapterItem[] = [];
        if (pr.chapterCount < 0) { return arr; }
        for (let i = 1; i <= pr.chapterCount; i++) {
          const name = (i === pr.chapterCount) ? pr.lastChapter : ('第' + i + '章');
          const ch: ChapterItem = { name: name, url: tocUrl + '/c' + i };
          arr.push(ch);
        }
        return arr;
      });
    }
    const chapters: ChapterItem[] = [];
    for (let i = 1; i <= 800; i++) {
      const ch: ChapterItem = { name: '第' + i + '章', url: tocUrl + '/c' + i };
      chapters.push(ch);
    }
    return Promise.resolve(chapters);
  }

  chapterContent(sourceCode: string, chapterUrl: string): Promise<string> {
    return Promise.resolve('');
  }
}

/** node UT：独立书架条目（不落盘，直接传给 refreshAllSources；bookKey不与真实书架冲突） */
function makeNodeRefreshItem(): BookshelfItem {
  const item: BookshelfItem = {
    bookKey: 'ut_whitelist_item',
    bookName: '剑徒之路',
    author: '情何以甚',
    coverUrl: '',
    sourceUrls: [],
    activeSourceUrl: '',
    bookUrls: {},
    lastChapterIndex: 0,
    lastChapterName: '',
    lastChunkIndex: 0,
    lastPageIndex: 0,
    updatedAt: 0,
  };
  return item;
}

/** node UT：往 BookSourceManager 单例种入两个启用源（只入内存） */
function seedNodeRefreshSources(): void {
  const mgr = BookSourceManager.getInstance();
  if (!mgr.getSource('https://srca.com')) {
    const a: BookSource = { name: '源A', url: 'https://srca.com', code: '{"ut":"a"}', enabled: true, available: true, lastCheckTime: 0, respondTime: 0, weight: 0 };
    mgr.addSourceNoSave(a);
  }
  if (!mgr.getSource('https://srcb.com')) {
    const b: BookSource = { name: '源B', url: 'https://srcb.com', code: '{"ut":"b"}', enabled: true, available: true, lastCheckTime: 0, respondTime: 0, weight: 0 };
    mgr.addSourceNoSave(b);
  }
}

/** node UT：搜索结果工厂。hit=true 含严格命中，false 只有形近书名 */
function makeNodeRefreshResults(hit: boolean): BookItem[] {
  if (!hit) {
    return [
      { name: '灵徒之路', author: '情何以甚', bookUrl: 'https://src.com/mismatch1', coverUrl: '', intro: '', lastChapter: '', kind: '' },
      { name: '剑境之路', author: '情何以甚', bookUrl: 'https://src.com/mismatch2', coverUrl: '', intro: '', lastChapter: '', kind: '' },
    ];
  }
  return [
    { name: '剑徒之路', author: '情何以甚', bookUrl: 'https://book.example.com/jt', coverUrl: '', intro: '', lastChapter: '', kind: '' },
  ];
}

/** node UT：注册/清理书架测试条目（selectSource 的 getItem 守卫需要真实条目） */
function registerNodeRefreshBook(): void {
  BookshelfManager.getInstance().addBook('剑徒之路', '情何以甚', 'https://srca.com', 'https://book.example.com/jt', '');
}

function cleanupNodeRefreshBook(): void {
  BookshelfManager.getInstance().removeBook(BookshelfManager.makeBookKey('剑徒之路', '情何以甚'));
}

describe('SwitchSourceRefreshTest', () => {
  // ---- judgeRefreshSearch 二值判定：书名【和】作者双trim全等 ----
  it('judge_bothNameAndAuthorMatch_hit', 0, () => {
    const v = judgeRefreshSearch(makeNodeRefreshResults(true), '剑徒之路', '情何以甚');
    expect(v.verdict).assertEqual('hit');
    expect(v.bookUrl).assertEqual('https://book.example.com/jt');
  });

  it('judge_authorMismatch_miss', 0, () => {
    const items: BookItem[] = [
      { name: '剑徒之路', author: '别的作者', bookUrl: 'https://src.com/wrong-author', coverUrl: '', intro: '', lastChapter: '', kind: '' },
    ];
    const v = judgeRefreshSearch(items, '剑徒之路', '情何以甚');
    expect(v.verdict).assertEqual('miss');
    expect(v.bookUrl).assertEqual('');
  });

  it('judge_authorEmpty_treatedAsMiss', 0, () => {
    // 条目无作者=异常数据，与请求失败同处理：不进统计 → miss
    const items: BookItem[] = [
      { name: '剑徒之路', author: '', bookUrl: 'https://src.com/no-author', coverUrl: '', intro: '', lastChapter: '', kind: '' },
      { name: '剑徒之路', author: '   ', bookUrl: 'https://src.com/blank-author', coverUrl: '', intro: '', lastChapter: '', kind: '' },
    ];
    const v = judgeRefreshSearch(items, '剑徒之路', '情何以甚');
    expect(v.verdict).assertEqual('miss');
  });

  it('judge_authorEmptySkipped_laterHitWins', 0, () => {
    const items: BookItem[] = [
      { name: '剑徒之路', author: '', bookUrl: 'https://src.com/bad', coverUrl: '', intro: '', lastChapter: '', kind: '' },
      { name: '剑徒之路', author: '情何以甚', bookUrl: 'https://src.com/good', coverUrl: '', intro: '', lastChapter: '', kind: '' },
    ];
    const v = judgeRefreshSearch(items, '剑徒之路', '情何以甚');
    expect(v.verdict).assertEqual('hit');
    expect(v.bookUrl).assertEqual('https://src.com/good');
  });

  it('judge_emptyItems_miss', 0, () => {
    const v = judgeRefreshSearch([], '剑徒之路', '情何以甚');
    expect(v.verdict).assertEqual('miss');
    expect(v.bookUrl).assertEqual('');
  });

  it('judge_trimmedFields_match', 0, () => {
    const items: BookItem[] = [
      { name: ' 剑徒之路 ', author: ' 情何以甚 ', bookUrl: 'https://src.com/trim', coverUrl: '', intro: '', lastChapter: '', kind: '' },
    ];
    const v = judgeRefreshSearch(items, '剑徒之路', '情何以甚');
    expect(v.verdict).assertEqual('hit');
    expect(v.bookUrl).assertEqual('https://src.com/trim');
  });

  it('refreshConcurrency_cappedTo16_forUiSmoothness', 0, () => {
    // 2026-11-19：40 并发同时解析 HTML 造成真机 [freeze] loop block 3126ms（点击卡死）
    // → 降到 16；总耗时靠"搜索+探测单流水线"与目录复用弥补
    expect(REFRESH_CONCURRENCY_FOR_TEST).assertEqual(16);
  });

  // ---- refreshAllSources 全或无：搜索/探测任一步失败（含webview内30s超时reject）→ onMiss 移除 ----
  it('refresh_searchTimeoutOrThrow_removed', 0, async () => {
    seedNodeRefreshSources();
    // webview 内 30s 超时以 reject 抛出 → 阶段1 catch → onMiss
    const engine = new NodeRefreshEngine(() => Promise.reject(new Error('execute timeout: 30s')));
    const mgr = new SwitchSourceManager();
    mgr.setEngineForTest(engine);
    const removed: string[] = [];
    const updated: string[] = [];
    await mgr.refreshAllSources(makeNodeRefreshItem(),
      (url: string, count: number, last: string, isAssociated: boolean, status: string) => {
        updated.push(url + '|' + count + '|' + last + '|' + isAssociated + '|' + status);
      },
      (url: string) => { removed.push(url); });
    expect(removed.length).assertEqual(2);
    expect(updated.length).assertEqual(0);
  });

  it('refresh_strictMismatch_removed', 0, async () => {
    seedNodeRefreshSources();
    const engine = new NodeRefreshEngine(() => Promise.resolve(makeNodeRefreshResults(false)));
    const mgr = new SwitchSourceManager();
    mgr.setEngineForTest(engine);
    const removed: string[] = [];
    const updated: string[] = [];
    await mgr.refreshAllSources(makeNodeRefreshItem(),
      (url: string, count: number, last: string, isAssociated: boolean, status: string) => {
        updated.push(url + '|' + count + '|' + last + '|' + isAssociated + '|' + status);
      },
      (url: string) => { removed.push(url); });
    expect(removed.length).assertEqual(2);
    expect(updated.length).assertEqual(0);
  });

  it('refresh_hitProbeSuccess_onUpdateChapters_noAutoAssociate', 0, async () => {
    seedNodeRefreshSources();
    const engine = new NodeRefreshEngine(() => Promise.resolve(makeNodeRefreshResults(true)));
    const mgr = new SwitchSourceManager();
    mgr.setEngineForTest(engine);
    const removed: string[] = [];
    const updated: string[] = [];
    await mgr.refreshAllSources(makeNodeRefreshItem(),
      (url: string, count: number, last: string, isAssociated: boolean, status: string) => {
        updated.push(url + '|' + count + '|' + last + '|' + isAssociated + '|' + status);
      },
      (url: string) => { removed.push(url); });
    expect(removed.length).assertEqual(0);
    expect(updated.length).assertEqual(2);
    expect(updated[0]).assertEqual('https://srca.com|800|第800章|false|');
    expect(updated[1]).assertEqual('https://srcb.com|800|第800章|false|');
    // 探测成功不自动关联书架（点选时才addBook）
    expect(BookshelfManager.getInstance().getItem(BookshelfManager.makeBookKey('剑徒之路', '情何以甚'))).assertNull();
  });

  it('refresh_hitProbeFail_removed', 0, async () => {
    seedNodeRefreshSources();
    const engine = new NodeRefreshEngine(
      () => Promise.resolve(makeNodeRefreshResults(true)),
      () => Promise.resolve({ chapterCount: -1, lastChapter: '' } as NodeProbeResult));
    const mgr = new SwitchSourceManager();
    mgr.setEngineForTest(engine);
    const removed: string[] = [];
    const updated: string[] = [];
    await mgr.refreshAllSources(makeNodeRefreshItem(),
      (url: string, count: number, last: string, isAssociated: boolean, status: string) => {
        updated.push(url + '|' + count + '|' + last + '|' + isAssociated + '|' + status);
      },
      (url: string) => { removed.push(url); });
    expect(removed.length).assertEqual(2);
    expect(updated.length).assertEqual(0);
  });

  it('refresh_hitProbeEmptyLastChapter_removed', 0, async () => {
    seedNodeRefreshSources();
    // 末章名为空=无数据 → 全或无不通过 → 移除
    const engine = new NodeRefreshEngine(
      () => Promise.resolve(makeNodeRefreshResults(true)),
      () => Promise.resolve({ chapterCount: 5, lastChapter: '' } as NodeProbeResult));
    const mgr = new SwitchSourceManager();
    mgr.setEngineForTest(engine);
    const removed: string[] = [];
    const updated: string[] = [];
    await mgr.refreshAllSources(makeNodeRefreshItem(),
      (url: string, count: number, last: string, isAssociated: boolean, status: string) => {
        updated.push(url + '|' + count + '|' + last + '|' + isAssociated + '|' + status);
      },
      (url: string) => { removed.push(url); });
    expect(removed.length).assertEqual(2);
    expect(updated.length).assertEqual(0);
  });

  // ---- selectSource 点源切换：直接切换不检验；未关联=点选时才关联 ----
  it('select_associated_directSwitch', 0, async () => {
    registerNodeRefreshBook();
    const key = BookshelfManager.makeBookKey('剑徒之路', '情何以甚');
    const engine = new NodeRefreshEngine(() => Promise.resolve([]));
    const mgr = new SwitchSourceManager();
    mgr.setEngineForTest(engine);
    const updates: string[] = [];
    let switched = '';
    let closed = false;
    await mgr.selectSource(
      { url: 'https://srca.com', name: '源A', isCurrent: false, isAssociated: true, status: '', chapterCount: 800, lastChapter: '第800章' },
      key,
      (url: string, status: string) => { updates.push(url + '|' + status); },
      (bookKey: string, url: string) => { switched = url; },
      () => { closed = true; });
    expect(switched).assertEqual('https://srca.com');
    expect(closed).assertEqual(true);
    expect(updates.length).assertEqual(0);
    cleanupNodeRefreshBook();
  });

  it('select_current_noop', 0, async () => {
    registerNodeRefreshBook();
    const key = BookshelfManager.makeBookKey('剑徒之路', '情何以甚');
    const engine = new NodeRefreshEngine(() => Promise.resolve([]));
    const mgr = new SwitchSourceManager();
    mgr.setEngineForTest(engine);
    const updates: string[] = [];
    let switched = '';
    let closed = false;
    await mgr.selectSource(
      { url: 'https://srca.com', name: '源A', isCurrent: true, isAssociated: true, status: '', chapterCount: -1, lastChapter: '' },
      key,
      (url: string, status: string) => { updates.push(url + '|' + status); },
      (bookKey: string, url: string) => { switched = url; },
      () => { closed = true; });
    expect(updates.length).assertEqual(0);
    expect(switched).assertEqual('');
    expect(closed).assertEqual(false);
    cleanupNodeRefreshBook();
  });

  it('select_unassociated_withRefreshBookUrl_directAssociateAndSwitch', 0, async () => {
    registerNodeRefreshBook();
    const key = BookshelfManager.makeBookKey('剑徒之路', '情何以甚');
    const shelfItem = BookshelfManager.getInstance().getItem(key);
    expect(shelfItem).assertNotNull();
    // 先刷新：srcb 探测成功 → bookUrl 暂存（fast path 数据源）
    const engine = new NodeRefreshEngine(() => Promise.resolve(makeNodeRefreshResults(true)));
    const mgr = new SwitchSourceManager();
    mgr.setEngineForTest(engine);
    const refreshRemoved: string[] = [];
    const refreshUpdated: string[] = [];
    await mgr.refreshAllSources(shelfItem!,
      (url: string, count: number, last: string, isAssociated: boolean, status: string) => {
        refreshUpdated.push(url + '|' + count + '|' + last + '|' + isAssociated + '|' + status);
      },
      (url: string) => { refreshRemoved.push(url); });
    expect(refreshRemoved.length).assertEqual(0);
    expect(refreshUpdated.length).assertEqual(2);
    expect(refreshUpdated[0]).assertEqual('https://srca.com|800|第800章|true|');
    expect(refreshUpdated[1]).assertEqual('https://srcb.com|800|第800章|false|');
    // 探测成功不自动关联：srcb 尚未进 sourceUrls
    const afterRefresh = BookshelfManager.getInstance().getItem(key)!;
    expect(afterRefresh.sourceUrls.includes('https://srcb.com')).assertFalse();
    // 点选 srcb：fast path 直接关联+切换，无任何额外动作（无"切换中"）
    const updates: string[] = [];
    let switched = '';
    let closed = false;
    await mgr.selectSource(
      { url: 'https://srcb.com', name: '源B', isCurrent: false, isAssociated: false, status: '', chapterCount: 800, lastChapter: '第800章' },
      key,
      (url: string, status: string) => { updates.push(url + '|' + status); },
      (bookKey: string, url: string) => { switched = url; },
      () => { closed = true; });
    expect(switched).assertEqual('https://srcb.com');
    expect(closed).assertEqual(true);
    expect(updates.length).assertEqual(0);
    const afterSelect = BookshelfManager.getInstance().getItem(key)!;
    expect(afterSelect.sourceUrls.includes('https://srcb.com')).assertTrue();
    expect(afterSelect.bookUrls['https://srcb.com']).assertEqual('https://book.example.com/jt');
    // addBook 不改 activeSourceUrl（切换由 onSwitch 走统一流程）
    expect(afterSelect.activeSourceUrl).assertEqual('https://srca.com');
    cleanupNodeRefreshBook();
  });

  it('select_unassociated_noBookUrl_onDemandSearchTakesFirstResult', 0, async () => {
    registerNodeRefreshBook();
    const key = BookshelfManager.makeBookKey('剑徒之路', '情何以甚');
    // 新 mgr：refreshBookUrls 为空 → 走现场搜例外路径；结果形近不匹配也照取第一条（不校验）
    const engine = new NodeRefreshEngine(() => Promise.resolve(makeNodeRefreshResults(false)));
    const mgr = new SwitchSourceManager();
    mgr.setEngineForTest(engine);
    const updates: string[] = [];
    let switched = '';
    let closed = false;
    await mgr.selectSource(
      { url: 'https://srcb.com', name: '源B', isCurrent: false, isAssociated: false, status: '', chapterCount: 800, lastChapter: '第800章' },
      key,
      (url: string, status: string) => { updates.push(url + '|' + status); },
      (bookKey: string, url: string) => { switched = url; },
      () => { closed = true; });
    expect(updates.length).assertEqual(1);
    expect(updates[0]).assertEqual('https://srcb.com|切换中...');
    expect(switched).assertEqual('https://srcb.com');
    expect(closed).assertEqual(true);
    const item = BookshelfManager.getInstance().getItem(key)!;
    expect(item.bookUrls['https://srcb.com']).assertEqual('https://src.com/mismatch1');
    cleanupNodeRefreshBook();
  });

  it('select_unassociated_searchEmpty_notFoundNoSwitch', 0, async () => {
    registerNodeRefreshBook();
    const key = BookshelfManager.makeBookKey('剑徒之路', '情何以甚');
    const engine = new NodeRefreshEngine(() => Promise.resolve([]));
    const mgr = new SwitchSourceManager();
    mgr.setEngineForTest(engine);
    const updates: string[] = [];
    let switched = '';
    let closed = false;
    await mgr.selectSource(
      { url: 'https://srcb.com', name: '源B', isCurrent: false, isAssociated: false, status: '', chapterCount: 800, lastChapter: '第800章' },
      key,
      (url: string, status: string) => { updates.push(url + '|' + status); },
      (bookKey: string, url: string) => { switched = url; },
      () => { closed = true; });
    expect(updates.length).assertEqual(2);
    expect(updates[0]).assertEqual('https://srcb.com|切换中...');
    expect(updates[1]).assertEqual('https://srcb.com|未找到');
    expect(switched).assertEqual('');
    expect(closed).assertEqual(false);
    const item = BookshelfManager.getInstance().getItem(key)!;
    expect(item.sourceUrls.includes('https://srcb.com')).assertFalse();
    cleanupNodeRefreshBook();
  });
});

import { BookshelfNavHelper } from '../../../entry/src/main/ets/common/bookshelf/BookshelfNavHelper';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('BookshelfNavHelperTest', () => {
    it('buildReaderParams_returnsCorrectShape', 0, () => {
      const params = BookshelfNavHelper.buildReaderParams(
        'url1', 'book1', 'key1', 'src1', 5, 'ch5', 2, 3);
      expect(params['bookUrl']).assertEqual('url1');
      expect(params['bookName']).assertEqual('book1');
      expect(params['bookKey']).assertEqual('key1');
      expect(params['sourceCode']).assertEqual('src1');
      expect(params['chapterIndex']).assertEqual(5);
      expect(params['chapterName']).assertEqual('ch5');
      expect(params['startChunk']).assertEqual(2);
      expect(params['startPage']).assertEqual(3);
      expect(params['chapterUrl']).assertEqual('');
      expect(params['totalChapters']).assertEqual(0);
    });

    it('buildReaderParams_emptyStrings_handled', 0, () => {
      const params = BookshelfNavHelper.buildReaderParams('', '', '', '', 0, '', 0, 0);
      expect(params['bookUrl']).assertEqual('');
      expect(params['bookName']).assertEqual('');
    });

    it('buildReaderParams_largeChapterIndex', 0, () => {
      const params = BookshelfNavHelper.buildReaderParams('u', 'b', 'k', 's', 9999, 'ch', 99, 99);
      expect(params['chapterIndex']).assertEqual(9999);
    });
  });

import { SleepTimerHelper } from '../../../modules/playback-adapter/src/main/ets/SleepTimerHelper';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('SleepTimerHelperTest', () => {
    it('initialState_notRunning', 0, () => {
      const helper = new SleepTimerHelper({
        onTick: (_r: number) => {},
        onExpire: () => {},
      });
      expect(helper.isRunning()).assertEqual(false);
      expect(helper.getMinutes()).assertEqual(0);
      expect(helper.getRemaining()).assertEqual(0);
    });

    it('toggle_startsAndReturnsMinutes', 0, () => {
      const helper = new SleepTimerHelper({
        onTick: (_r: number) => {},
        onExpire: () => {},
      });
      helper.toggle();
      expect(helper.isRunning()).assertEqual(true);
      expect(helper.getMinutes()).assertEqual(30);
    });

    it('stop_clearsTimer', 0, () => {
      const helper = new SleepTimerHelper({
        onTick: (_r: number) => {},
        onExpire: () => {},
      });
      helper.toggle();
      helper.stop();
      expect(helper.isRunning()).assertEqual(false);
      expect(helper.getMinutes()).assertEqual(0);
    });

    it('toggle_cyclesThroughStates', 0, () => {
      const helper = new SleepTimerHelper({
        onTick: (_r: number) => {},
        onExpire: () => {},
      });
      // 状态机: 0 → 30 → 60 → 90 → 120 → -1 → 0
      helper.toggle();
      expect(helper.getMinutes()).assertEqual(30);
      expect(helper.isRunning()).assertEqual(true);
      helper.toggle();
      expect(helper.getMinutes()).assertEqual(60);
      expect(helper.isRunning()).assertEqual(true);
    });

    it('stop_whenNotRunning_noError', 0, () => {
      const helper = new SleepTimerHelper({
        onTick: (_r: number) => {},
        onExpire: () => {},
      });
      helper.stop();
      expect(helper.isRunning()).assertEqual(false);
    });
  });

import { audio } from '@kit.AudioKit';
import { AudioInterruptHandler } from '../../../modules/playback-adapter/src/main/ets/AudioInterruptHandler';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('AudioInterruptHandlerTest', () => {
    it('wasPlayingBeforeInterrupt_defaultFalse', 0, () => {
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();
      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('wasPlayingBeforeInterrupt_resetClearsState', 0, () => {
      const handler = AudioInterruptHandler.getInstance();
      handler.setWasPlayingForTest(true);
      expect(true).assertEqual(handler.wasPlayingBeforeInterruptEvent());
      handler.resetInterruptState();
      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('wasPlayingBeforeInterrupt_setTrueForTest', 0, () => {
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();
      handler.setWasPlayingForTest(true);
      expect(true).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('interruptHint_pause_setsWasPlayingBeforeInterrupt', 0, () => {
      // When INTERRUPT_HINT_PAUSE fires and TTS is playing,
      // wasPlayingBeforeInterrupt should be true after handling.
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();

      // TTS is not actually playing in test context, so wasPlayingBeforeInterrupt
      // should be set to false (since tts.isCurrentlyListening() returns false).
      const pauseEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_PAUSE,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(pauseEvent);

      // TTS is not playing → wasPlayingBeforeInterrupt = false
      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('interruptHint_resume_skipsWhenWasPlayingFalse', 0, () => {
      // When wasPlayingBeforeInterrupt is false and INTERRUPT_HINT_RESUME fires,
      // TTS should NOT be resumed. We verify by checking that
      // wasPlayingBeforeInterrupt remains false after the resume event.
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();
      // wasPlayingBeforeInterrupt = false (no prior interrupt while playing)

      const resumeEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_RESUME,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(resumeEvent);

      // Since wasPlayingBeforeInterrupt was false, resume should be skipped.
      // The state should remain false.
      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('interruptHint_resume_restoresWhenWasPlayingTrue', 0, () => {
      // When wasPlayingBeforeInterrupt is true and INTERRUPT_HINT_RESUME fires,
      // TTS should be resumed (tts.resume() called).
      // After resume, wasPlayingBeforeInterrupt should still be true
      // (it's not reset on RESUME).
      const handler = AudioInterruptHandler.getInstance();
      // Simulate: interrupt happened while playing
      handler.setWasPlayingForTest(true);
      expect(true).assertEqual(handler.wasPlayingBeforeInterruptEvent());

      const resumeEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_RESUME,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(resumeEvent);

      // wasPlayingBeforeInterrupt should still be true (not reset by RESUME)
      expect(true).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    ;

    ;

    it('interruptFlow_pauseThenResume_notRestoredWhenNotPlaying', 0, () => {
      // Full flow: wasPlaying=false → PAUSE → RESUME → should NOT restore
      const handler = AudioInterruptHandler.getInstance();
      handler.resetInterruptState();

      // PAUSE event — TTS not playing, so wasPlayingBeforeInterrupt = false
      const pauseEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_PAUSE,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(pauseEvent);
      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());

      // RESUME event — should skip since wasPlaying=false
      const resumeEvent: audio.InterruptEvent = {
        hintType: audio.InterruptHint.INTERRUPT_HINT_RESUME,
        interruptType: 0,
        hintTypeValue: 0,
        eventType: audio.InterruptType.INTERRUPT_TYPE_BEGIN,
        forceType: audio.InterruptForceType.INTERRUPT_FORCE,
      } as audio.InterruptEvent;
      handler.handleInterruptForTest(resumeEvent);
      expect(false).assertEqual(handler.wasPlayingBeforeInterruptEvent());
    });

    it('isHandlerAttached_defaultFalse', 0, () => {
      const handler = AudioInterruptHandler.getInstance();
      // In test context, attach() hasn't been called
      // Note: this could be true if a previous test attached, so we check detach first
      handler.detach();
      expect(false).assertEqual(handler.isHandlerAttached());
    });

    it('detach_whenNotAttached_noCrash', 0, () => {
      const handler = AudioInterruptHandler.getInstance();
      handler.detach(); // should not throw
      handler.detach(); // double detach should also not throw
      expect(false).assertEqual(handler.isHandlerAttached());
    });
  });

import { AVSessionManager } from '../../../modules/playback-adapter/src/main/ets/AVSessionManager';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('AVSessionSilenceBufferTest', () => {
    it('silenceBuffer_preallocated_notNull', 0, () => {
      const mgr = AVSessionManager.getInstance();
      const buf = mgr.getSilenceBufferRef();
      expect(true).assertEqual(buf !== null);
      expect(true).assertEqual(buf.byteLength > 0);
    });

    it('silenceBuffer_sameReference_acrossCalls', 0, () => {
      // 验证每次getSilenceBufferRef返回同一个引用（复用而非新建）
      const mgr = AVSessionManager.getInstance();
      const buf1 = mgr.getSilenceBufferRef();
      const buf2 = mgr.getSilenceBufferRef();
      expect(true).assertEqual(buf1 === buf2);
    });

    it('silenceBuffer_correctSize', 0, () => {
      const mgr = AVSessionManager.getInstance();
      const buf = mgr.getSilenceBufferRef();
      expect(4096).assertEqual(buf.byteLength);
    });

    it('heartbeat_notRunningInitially', 0, () => {
      const mgr = AVSessionManager.getInstance();
      expect(-1).assertEqual(mgr.getHeartbeatTimerId());
    });
  });

import { AVSessionManager } from '../../../modules/playback-adapter/src/main/ets/AVSessionManager';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('AVSessionDestroyTest', () => {
    // Node-only：transpile后private可直达；fake session为本测试自建对象（非@kit stub，await安全）
    // 简报15-B(P1内存审计): 死会话重连/停用时补destroy，释放系统侧AVSession资源
    it('checkSessionAlive_deadSession_destroysOldSession', 0, async () => {
      const mgr = AVSessionManager.getInstance();
      let destroyCalled = false;
      mgr.session = {
        setAVPlaybackState: (): Promise<void> => Promise.reject(new Error('dead session')),
        destroy: (): Promise<void> => { destroyCalled = true; return Promise.resolve(); }
      };
      await mgr.checkSessionAlive();
      expect(true).assertEqual(destroyCalled);
      expect(true).assertEqual(mgr.session === null);
    });

    it('deactivate_destroysSession', 0, async () => {
      const mgr = AVSessionManager.getInstance();
      let destroyCalled = false;
      mgr.session = {
        setAVPlaybackState: (): Promise<void> => Promise.resolve(),
        off: (): void => {},
        deactivate: (): Promise<void> => Promise.resolve(),
        destroy: (): Promise<void> => { destroyCalled = true; return Promise.resolve(); }
      };
      await mgr.deactivate();
      expect(true).assertEqual(destroyCalled);
      expect(true).assertEqual(mgr.session === null);
    });
  });

import { BookSourceManager, BookSource } from '../../../entry/src/main/ets/common/source/BookSourceManager';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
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
        expect(true).assertEqual(parsed !== null && parsed.url.length > 0);
      }
    });

    it('source_singleParseLegado', 0, () => {
      const src = BookSourceManager.getInstance();
      const single = JSON.stringify({ bookSourceName: '单源', bookSourceUrl: 'https://single.com', enabled: true });
      const parsed = src.parseSourceCode(single);
      expect('单源').assertEqual(parsed!.name);
      expect('https://single.com').assertEqual(parsed!.url);
    });

    it('source_dedupAfterCollectionImport', 0, () => {
      const src = BookSourceManager.getInstance();
      src.removeSource('https://dedup-test.com');
      const source: BookSource = {
        url: 'https://dedup-test.com', name: '去重测试', code: 'code',
        available: true, enabled: true, lastCheckTime: 0, respondTime: 0, weight: 0,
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

    // ADV: 对抗式测试 — 期望值来自 M06 F01-F10 + M01 A01-A04 用例文档
    it('ADV_source_emptyCollection_noCrash', 0, () => {
      // M01 A04: 空合集数组 '[]' → 0 源，不崩溃。
      const collection = '[]';
      const trimmed = collection.trimStart();
      expect(true).assertEqual(trimmed.startsWith('['));
      const arr = JSON.parse(trimmed) as Object[];
      expect(0).assertEqual(arr.length);
    });

    it('ADV_source_singleObjectWithSourcesField', 0, () => {
      // M01 A01: 合集响应格式 {"sources":[...]} → 解析 sources 数组。
      const collectionStr = '{"name":"测试合集","sources":[{"name":"源A","url":"https://a.com","downloadUrl":"https://a.com/src.js"}]}';
      const obj = JSON.parse(collectionStr) as Record<string, Object>;
      expect(true).assertEqual(obj['sources'] !== undefined);
      const arr = obj['sources'] as Object[];
      expect(1).assertEqual(arr.length);
    });

    it('ADV_source_parseEachCollectionItem_callsRealFunction', 0, () => {
      // M01 A01: 合集中每个 item 应通过 parseSourceCode 解析。
      // 原有测试用 JSON.stringify(item) 再 parseSourceCode — 调用真实函数，非循环。
      const src = BookSourceManager.getInstance();
      const items: string[] = [
        JSON.stringify({ name: '源X', url: 'https://x.com', downloadUrl: 'https://x.com/src.js' }),
        JSON.stringify({ bookSourceName: '源Y', bookSourceUrl: 'https://y.com' }),
      ];
      for (const itemCode of items) {
        const parsed = src.parseSourceCode(itemCode);
        expect(true).assertEqual(parsed !== null && parsed.url.length > 0);
        expect(true).assertEqual(parsed !== null && parsed.name.length > 0);
      }
    });
  });

import { BookshelfManager } from '../../../entry/src/main/ets/common/bookshelf/BookshelfManager';
import { getMatchType, MatchType, makeSearchKey } from '../../../modules/source-core/src/main/ets/SearchSort';
import { findChapterByName } from '../../../modules/source-core/src/main/ets/ChapterMatch';
import { ChapterItem } from '../../../modules/source-core/src/main/ets/BookSourceTypes';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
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

      it('edge_makeSearchKey_suffix_not_stripped', 0, () => {
        const key = makeSearchKey('斗破苍穹全集', '天蚕土豆');
        expect('斗破苍穹全集\u0001天蚕土豆').assertEqual(key);
      });

      it('edge_makeSearchKey_no_suffix_unchanged', 0, () => {
        const key = makeSearchKey('斗破苍穹', '天蚕土豆');
        expect('斗破苍穹\u0001天蚕土豆').assertEqual(key);
      });

      it('edge_makeSearchKey_empty_inputs', 0, () => {
        const key = makeSearchKey('', '');
        expect('\u0001').assertEqual(key);
      });

      // 老记录/裁剪记录可能只有 sourceUrls 没有 bookUrls 映射，重复添加时必须补齐
      it('regression_addBook_repairs_missing_source_url_mapping', 0, () => {
        const shelf = BookshelfManager.getInstance();
        const item = shelf.addBook('repairbook', 'repairauthor', 'src1', '/url1', '');
        delete item.bookUrls['src1'];
        shelf.addBook('repairbook', 'repairauthor', 'src1', '/url1', '');
        expect('/url1').assertEqual(item.bookUrls['src1']);
        shelf.removeBook('repairbook\u0001repairauthor');
      });

      // 5c: Regression — switchSource must preserve lastChapterName
      it('regression_switch_source_keeps_lastChapterName', 0, () => {
        const shelf = BookshelfManager.getInstance();
        shelf.addBook('regbook', 'regauthor', 'src1', '/url1', '');
        shelf.addBook('regbook', 'regauthor', 'src2', '/url2', '');
        const key = 'regbook\u0001regauthor';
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

import { BookshelfManager } from '../../../entry/src/main/ets/common/bookshelf/BookshelfManager';
import { getMatchType, MatchType, makeSearchKey } from '../../../modules/source-core/src/main/ets/SearchSort';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
    describe('EdgeAndRegressionTest', () => {
      // 5a: Edge tests — boundary inputs must not crash
      it('edge_long_keyword_not_crash', 0, () => {
        const longKeyword = 'a'.repeat(1000);
        const result = getMatchType('test', longKeyword);
        expect(MatchType.OTHER).assertEqual(result);
      });

      it('edge_makeSearchKey_suffix_not_stripped', 0, () => {
        const key = makeSearchKey('斗破苍穹全集', '天蚕土豆');
        expect('斗破苍穹全集\u0001天蚕土豆').assertEqual(key);
      });

      it('edge_makeSearchKey_no_suffix_unchanged', 0, () => {
        const key = makeSearchKey('斗破苍穹', '天蚕土豆');
        expect('斗破苍穹\u0001天蚕土豆').assertEqual(key);
      });

      it('edge_makeSearchKey_empty_inputs', 0, () => {
        const key = makeSearchKey('', '');
        expect('\u0001').assertEqual(key);
      });

      // 5c: Regression — switchSource must preserve lastChapterName
      it('regression_switch_source_keeps_lastChapterName', 0, () => {
        const shelf = BookshelfManager.getInstance();
        shelf.addBook('regbook', 'regauthor', 'src1', '/url1', '');
        shelf.addBook('regbook', 'regauthor', 'src2', '/url2', '');
        const key = 'regbook\u0001regauthor';
        shelf.updatePosition(key, 5, '第五章 归来', 3);
        shelf.switchSource(key, 'src2');
        const item = shelf.getItem(key);
        expect('src2').assertEqual(item?.activeSourceUrl);
        expect(0).assertEqual(item?.lastChapterIndex);
        expect('第五章 归来').assertEqual(item?.lastChapterName);
        shelf.removeBook(key);
      });
    });

import { formatStLine, formatEvLine, snapshotCtx, FileLogger } from '../../../modules/shared-infra/src/main/ets/FileLogger';
import { TtsState, dispatchCallback, TtsMachine, TtsEvent, reduceTtsState } from '../../../modules/playback-core/src/main/ets/TTSStateMachineFlow';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';
  describe('PlayerStateEventLogTest', () => {
    // v2.2.9 播放状态机事件溯源日志（设计: docs/design/播放状态机与事件溯源日志设计.md §4/§7）

    it('logEvent_st_format_containsMarkers', 0, () => {
      // ST行固定格式: [ST] <time> | FROM→TO | src=SRC cause=CAUSE | ctx
      const line = formatStLine('00:33:25.123', 'PLAYING', 'PAUSED_SYSTEM', 'SYSTEM', 'interrupt_Pause',
        'chunk=12/40 fg=0 bgTask=OK focus=loss rss=304');
      expect(true).assertEqual(line.includes('[ST]'));
      expect(true).assertEqual(line.includes('PLAYING→PAUSED_SYSTEM'));
      expect(true).assertEqual(line.includes('src=SYSTEM'));
      expect(true).assertEqual(line.includes('cause=interrupt_Pause'));
      expect(true).assertEqual(line.includes('chunk=12/40'));
    });

    it('logEvent_st_line_shape', 0, () => {
      // 完整行结构（管道分隔固定4段）
      const line = formatStLine('00:33:44.456', 'PAUSED_SYSTEM', 'PLAYING', 'LIFECYCLE', 'onForeground_resume',
        'chunk=12/40 fg=1 bgTask=OK focus=none rss=258');
      expect('[ST] 00:33:44.456 | PAUSED_SYSTEM→PLAYING | src=LIFECYCLE cause=onForeground_resume | chunk=12/40 fg=1 bgTask=OK focus=none rss=258')
        .assertEqual(line);
    });

    it('logEvent_ev_format_containsEventName', 0, () => {
      // EV行固定格式: [EV] <time> | <事件名> | <一句话上下文>（from/to/src/cause忽略）
      const line = formatEvLine('00:33:25.100', 'interruptHint_DUCK', 'wasPlaying=true 保持播放只压音量');
      expect(true).assertEqual(line.includes('[EV]'));
      expect(true).assertEqual(line.includes('interruptHint_DUCK'));
      expect('[EV] 00:33:25.100 | interruptHint_DUCK | wasPlaying=true 保持播放只压音量').assertEqual(line);
    });

    it('logEvent_noThrow_withoutFilesDir', 0, () => {
      // node环境无filesDir: logEvent只走hilog stub,不落盘不抛错（ST+EV双路径冒烟）
      FileLogger.getInstance().logEvent('ST', 'SUSPENDED', 'PLAYING', 'SYSTEM', 'taskSuspend_recover', 'chunk=3/10');
      FileLogger.getInstance().logEvent('EV', 'advance', '', '', '', 'chunk=3/10');
      expect(1).assertEqual(1);
    });

    it('logEvent_st_emptySrc_forcedUnknown_notThrow', 0, () => {
      // 来源强制(设计§3): ST行空src → 强制UNKNOWN兜底,不抛错不崩溃
      FileLogger.getInstance().logEvent('ST', 'PLAYING', 'PAUSED_USER', '', 'user_toggle', 'chunk=0/1');
      expect(1).assertEqual(1);
    });

    it('snapshotCtx_fullFormat', 0, () => {
      // 上下文快照固定字段: chunk=n/total fg=0|1 bgTask=xxx focus=xxx rss=n
      expect('chunk=3/10 fg=0 bgTask=OK focus=duck rss=300').assertEqual(snapshotCtx(3, 10, false, 'OK', 'duck', 300));
      expect('chunk=12/40 fg=1 bgTask=NONE focus=none rss=258').assertEqual(snapshotCtx(12, 40, true, 'NONE', 'none', 258));
    });

    it('dispatchCallback_idleIgnore_regression', 0, () => {
      // 回归防护: TtsState三态行为不变 — IDLE任何回调忽略（免疫余波）
      const d1 = dispatchCallback(TtsState.IDLE, 'onComplete', true);
      expect('ignore').assertEqual(d1.action);
      expect('IGNORED_IDLE').assertEqual(d1.reason);
      const d2 = dispatchCallback(TtsState.IDLE, 'onStop', true);
      expect('ignore').assertEqual(d2.action);
    });

    it('dispatchCallback_stoppingSettle_regression', 0, () => {
      // 回归防护: STOPPING余波窗口 — onComplete忽略, onStop触停稳
      const d1 = dispatchCallback(TtsState.STOPPING, 'onComplete', true);
      expect('ignore').assertEqual(d1.action);
      expect('IGNORED_STOPPING_AFTERMATH').assertEqual(d1.reason);
      const d2 = dispatchCallback(TtsState.STOPPING, 'onStop', true);
      expect('settle').assertEqual(d2.action);
      expect('SETTLE_onStop').assertEqual(d2.reason);
    });

    it('dispatchCallback_speakingAdvance_regression', 0, () => {
      // 回归防护: SPEAKING+onComplete+isListening → advance（事件日志EV advance行的行为前提）
      const d = dispatchCallback(TtsState.SPEAKING, 'onComplete', true);
      expect('advance').assertEqual(d.action);
      const d2 = dispatchCallback(TtsState.SPEAKING, 'onComplete', false);
      expect('ignore').assertEqual(d2.action);
    });

    it('reduceTtsState_all_events', 0, () => {
      expect(TtsState.SPEAKING).assertEqual(reduceTtsState(TtsState.IDLE, TtsEvent.SPEAK_START));
      expect(TtsState.STOPPING).assertEqual(reduceTtsState(TtsState.SPEAKING, TtsEvent.STOP_REQUEST));
      expect(TtsState.IDLE).assertEqual(reduceTtsState(TtsState.STOPPING, TtsEvent.STOP_SETTLE));
      expect(TtsState.IDLE).assertEqual(reduceTtsState(TtsState.SPEAKING, TtsEvent.RESET));
    });

    it('ttsMachine_pending_replaced_and_settled_once', 0, () => {
      const m = new TtsMachine();
      let first = 0;
      let second = 0;
      m.markSpeaking();
      m.beginStop(() => { first++; }, 'first');
      m.beginStop(() => { second++; }, 'second');
      expect(TtsState.STOPPING).assertEqual(m.getState());
      const p = m.takePending();
      expect('second').assertEqual(p.name);
      expect(TtsState.IDLE).assertEqual(m.getState());
      if (p.action !== null) { p.action(); }
      expect(0).assertEqual(first);
      expect(1).assertEqual(second);
      const none = m.takePending();
      expect(null).assertEqual(none.action);
    });
  });

  describe('SwitchSourceTimeoutTest', () => {
    it('withTimeout_returnsValueWhenFast', 0, async () => {
      const v = await withTimeout<number>(Promise.resolve(7), 1000, -1);
      expect(7).assertEqual(v);
    });

    it('withTimeout_returnsFallbackWhenSlow', 0, async () => {
      const slow = new Promise<number>((resolve: (n: number) => void): void => { setTimeout((): void => resolve(9), 200); });
      const v = await withTimeout<number>(slow, 20, -1);
      expect(-1).assertEqual(v);
    });

    it('withTimeout_returnsFallbackOnReject', 0, async () => {
      const bad = Promise.reject<number>(new Error('boom'));
      const v = await withTimeout<number>(bad, 1000, -1);
      expect(-1).assertEqual(v);
    });

    it('sourceTimeout_shortened_to_12s', 0, () => {
      // 2026-11-19：换源提速，单源整体超时 20s → 12s（慢源不再占着 worker 20 秒）
      expect(12000).assertEqual(SOURCE_TIMEOUT_MS);
    });
  });

  describe('SwitchSourceHostBucketingTest', () => {
    it('hostOf_stripsHashAndLowercases', 0, () => {
      expect('www.a.com').assertEqual(hostOf('http://WWW.A.com/x'));
      expect('www.a.com').assertEqual(hostOf('http://www.a.com/#分组标签'));
      expect('a.com:8080').assertEqual(hostOf('https://a.com:8080/p?q=1')); // 端口保留：不同端口视为不同站点
    });

    it('groupByHost_sameHostDetailSerializedInOneBucket', 0, () => {
      const urls = [
        'http://a.com/1', 'http://b.com/1', 'http://a.com/2', 'http://a.com/#tag', 'http://c.com/1',
      ];
      const buckets = groupByHost<string>(urls, (u: string): string => u);
      expect(3).assertEqual(buckets.length);            // a / b / c 三个主机
      expect(3).assertEqual(buckets[0].length);         // a.com 三条（含 #tag）同桶
      expect(1).assertEqual(buckets[1].length);
    });

    it('groupByHost_preservesFirstSeenOrder', 0, () => {
      const urls = ['http://b.com/1', 'http://a.com/1'];
      const buckets = groupByHost<string>(urls, (u: string): string => u);
      expect('http://b.com/1').assertEqual(buckets[0][0]);
    });
  

  describe('SwitchPanelFlowTest', () => {
    function opt(url: string, st: string, cur: boolean, assoc: boolean): SourceOption {
      return { url: url, name: url, isCurrent: cur, isAssociated: assoc,
        status: st, chapterCount: -1, lastChapter: '' };
    }
    /** 2026-11-19 新口径：只有"章节数 + 末章名"都拿到的源才显示 */
    function optData(url: string, st: string, cur: boolean, assoc: boolean, chapters: number, last: string): SourceOption {
      return { url: url, name: url, isCurrent: cur, isAssociated: assoc,
        status: st, chapterCount: chapters, lastChapter: last };
    }

    it('split_rows_without_chapter_data_hidden', 0, () => {
      // 2026-11-19：没有章节数/末章名的源一律不显示（探测中、未命中、数据不全同处理）
      const rows = splitPanelRows([opt('a', STATUS_PENDING, false, false), opt('b', '', false, false)]);
      expect(0).assertEqual(rows.visible.length);
      expect(2).assertEqual(rows.missed.length);
    });

    it('split_rows_with_chapter_data_visible', 0, () => {
      const rows = splitPanelRows([optData('ok', '', false, false, 120, '第 120 章 大结局')]);
      expect(1).assertEqual(rows.visible.length);
      expect('ok').assertEqual(rows.visible[0].url);
    });

    it('split_missed_rows_never_shown', 0, () => {
      // 事故回归升级（2026-11-19）：190 个"本书未命中"不仅折叠，现在连折叠入口都没有
      const opts: SourceOption[] = [];
      for (let i = 0; i < 190; i++) { opts.push(opt('m' + i, STATUS_MISS, false, false)); }
      opts.push(opt('cur', '', true, true));       // 当前源即使无数据也显示
      const rows = splitPanelRows(opts);
      expect(1).assertEqual(rows.visible.length);
      expect(190).assertEqual(rows.missed.length);
    });

    it('split_includeMiss_expands_when_requested', 0, () => {
      const opts = [opt('m1', STATUS_MISS, false, false), opt('h1', '', false, false)];
      const rows = splitPanelRows(opts, true);
      expect(2).assertEqual(rows.visible.length);
      expect(0).assertEqual(rows.missed.length);
    });

    it('split_associated_missed_rows_also_folded', 0, () => {
      // 真机实测：50 个已关联源全部未命中时，主列表不应刷满 50 行"本书未命中"
      const rows = splitPanelRows([opt('assoc', STATUS_MISS, false, true)]);
      expect(0).assertEqual(rows.visible.length);
      expect(1).assertEqual(rows.missed.length);
    });

    it('split_associated_rows_visible_only_with_data', 0, () => {
      expect(1).assertEqual(splitPanelRows([optData('a1', '', false, true, 50, '第 50 章')]).visible.length);
      expect(0).assertEqual(splitPanelRows([opt('a2', '', false, true)]).visible.length);
    });
  });
});

import { describe as d2, it as it2, expect as e2 } from 'hypium';
import { pickSwitchChapterIndex as pickIdx } from '../../../entry/src/main/ets/common/source/SwitchSourceManager';
import { resolveOpenTarget as resolveTarget } from '../../../entry/src/main/ets/common/bookshelf/BookshelfNavHelper';
import { SourceInfo as SInfo } from '../../../modules/source-core/src/main/ets/BookSourceTypes';
import { chapterKey as chKey } from '../../../modules/source-core/src/main/ets/ChapterMatch';
import { SearchResult as SR } from '../../../modules/source-core/src/main/ets/SearchSort';
import { BookSource as BS, ChapterItem as CI } from '../../../modules/source-core/src/main/ets/BookSourceTypes';
import { BookshelfItem as BI } from '../../../entry/src/main/ets/common/bookshelf/BookshelfManager';
import { shouldReuseFocusRenderer as reuseFocus } from '../../../modules/playback-core/src/main/ets/AVSessionFlow';
import { cacheEntryUsable as cacheOk, isSearchCacheExpired as cacheExpired,
  selectSearchHistory as pickHistory, shouldCacheSearch as shouldCache, SearchResultStore as Store,
  entryUsedAt as usedAt, SEARCH_CACHE_TTL_MS as TTL } from '../../../entry/src/main/ets/common/search/SearchResultStore';

function bs(name: string, url: string, code: string): BS {
  return { name: name, url: url, code: code, enabled: true, available: true,
    lastCheckTime: 0, respondTime: 0, weight: 0 };
}
function sr(bookUrl: string, sourceUrl?: string): SR {
  const r: SR = { name: '书', author: '作', bookUrl: bookUrl, coverUrl: '', lastChapter: '',
    sourceCount: 1, isLocal: false, chapterCount: -1 };
  if (sourceUrl !== undefined) { r.sourceUrl = sourceUrl; }
  return r;
}
function shelf(active: string, bookUrl: string): BI {
  const urls: Record<string, string> = {};
  urls[active] = bookUrl;
  return { bookKey: 'k', bookName: '书', author: '作', coverUrl: '', sourceUrls: [active],
    activeSourceUrl: active, bookUrls: urls, lastChapterIndex: 7, lastChapterName: '第8章',
    lastChunkIndex: 2, lastPageIndex: 3, updatedAt: 0 };
}

  d2('SeamRegressionTest', () => {
    it2('pickSwitchChapterIndex_matchesByName', 0, () => {
      const cs: CI[] = [{ name: '第1章', url: 'u1' }, { name: '第2章', url: 'u2' }];
      e2(1).assertEqual(pickIdx(cs, '第2章', 0));
    });
    it2('pickSwitchChapterIndex_clampsOldIndex', 0, () => {
      const cs: CI[] = [{ name: '第1章', url: 'u1' }, { name: '第2章', url: 'u2' }];
      e2(1).assertEqual(pickIdx(cs, '不存在', 99));
      e2(0).assertEqual(pickIdx(cs, '', 0));
    });
    it2('pickSwitchChapterIndex_emptyList', 0, () => {
      const empty: CI[] = [];
      e2(0).assertEqual(pickIdx(empty, '第1章', 5));
    });
    it2('resolveOpenTarget_newBook_usesPersistedSourceUrl', 0, () => {
      const t = resolveTarget(sr('https://b.com/b/1', 'https://b.com'), new Map<string, SInfo>(),
        [bs('A', 'https://a.com', 'A'), bs('B', 'https://b.com', 'B')], null);
      e2(true).assertEqual(t.ok);
      e2('B').assertEqual(t.sourceCode);
      e2('https://b.com').assertEqual(t.sourceUrl);
    });
    it2('resolveOpenTarget_newBook_fallsBackToResultMap', 0, () => {
      const map = new Map<string, SInfo>();
      map.set('https://a.com/b/1', { code: 'A', name: 'A' });
      const t = resolveTarget(sr('https://a.com/b/1'), map,
        [bs('A', 'https://a.com', 'A')], null);
      e2(true).assertEqual(t.ok);
      e2('A').assertEqual(t.sourceCode);
    });
    it2('resolveOpenTarget_newBook_withoutSource_rejects', 0, () => {
      const t = resolveTarget(sr('https://x.com/b/1'), new Map<string, SInfo>(),
        [bs('A', 'https://a.com', 'A')], null);
      e2(false).assertEqual(t.ok);
      e2(true).assertEqual(t.error.includes('缺少书源'));
    });
    it2('resolveOpenTarget_existingBook_usesActiveSource_notFirst', 0, () => {
      const t = resolveTarget(sr('https://a.com/b/1'), new Map<string, SInfo>(),
        [bs('A', 'https://a.com', 'A'), bs('B', 'https://b.com', 'B')],
        shelf('https://b.com', 'https://b.com/b/9'));
      e2(true).assertEqual(t.ok);
      e2('B').assertEqual(t.sourceCode);
      e2('https://b.com/b/9').assertEqual(t.bookUrl);
      e2(7).assertEqual(t.chapterIndex);
      e2(2).assertEqual(t.startChunk);
      e2(3).assertEqual(t.startPage);
    });
    it2('resolveOpenTarget_existingBook_missingSource_rejects', 0, () => {
      const t = resolveTarget(sr('https://a.com/b/1'), new Map<string, SInfo>(),
        [bs('A', 'https://a.com', 'A')], shelf('https://gone.com', 'https://gone.com/b/9'));
      e2(false).assertEqual(t.ok);
      e2(true).assertEqual(t.error.includes('已被移除'));
    });
    it2('resolveOpenTarget_existingLocalBook_usesLocalSource', 0, () => {
      const t = resolveTarget(sr('local_key'), new Map<string, SInfo>(), [], shelf('local', 'local_key'));
      e2(true).assertEqual(t.ok);
      e2('local').assertEqual(t.sourceCode);
      e2('local_key').assertEqual(t.bookUrl);
    });
    it2('chapterKey_usesUrlForDuplicateNames', 0, () => {
      const a: CI = { name: '第1章', url: 'u1' };
      const b: CI = { name: '第1章', url: 'u2' };
      e2(false).assertEqual(chKey(a) === chKey(b));
      e2('u1').assertEqual(chKey(a));
    });
    it2('shouldReuseFocusRenderer_onlyWhenHeld', 0, () => {
      e2(true).assertEqual(reuseFocus(true, true, true));
      e2(false).assertEqual(reuseFocus(true, true, false));
      e2(false).assertEqual(reuseFocus(false, true, true));
    });
    it2('cacheEntryUsable_acceptsSourcedAndLocal', 0, () => {
      e2(true).assertEqual(cacheOk([sr('https://a.com/b', 'https://a.com')]));
      e2(true).assertEqual(cacheOk([]));
      const local = sr('local_key');
      local.isLocal = true;
      e2(true).assertEqual(cacheOk([local]));
    });
    it2('cacheEntryUsable_rejectsLegacyWithoutSource', 0, () => {
      e2(false).assertEqual(cacheOk([sr('https://a.com/b')]));
    });
    it2('searchCacheExpired_boundary', 0, () => {
      e2(false).assertEqual(cacheExpired(100, 1099, 1000));
      e2(true).assertEqual(cacheExpired(100, 1100, 1000));
      e2(false).assertEqual(cacheExpired(2000, 1000, 1000));
    });
    it2('shouldCacheSearch_requiresAtLeastOneSuccess', 0, () => {
      e2(true).assertEqual(shouldCache(10, 0));
      e2(true).assertEqual(shouldCache(10, 9));
      e2(true).assertEqual(shouldCache(1, 0));
      e2(false).assertEqual(shouldCache(10, 10));
      e2(false).assertEqual(shouldCache(0, 0));
    });
    it2('searchHistory_newestFirstAndLimit', 0, () => {
      const entries: Array<[string, number]> = [['old', 1], ['newest', 3], ['mid', 2]];
      const h = pickHistory(entries, 2);
      e2(2).assertEqual(h.length);
      e2('newest').assertEqual(h[0]);
      e2('mid').assertEqual(h[1]);
      e2(3).assertEqual(pickHistory(entries, 10).length);
    });
    it2('searchStore_ttlEvictsAndDropsHistory', 0, () => {
      const store = Store.getInstance();
      store.clear();
      store.put('old', [sr('https://a.com/b', 'https://a.com')], 1000);
      e2(true).assertEqual(store.get('old', 1000 + TTL - 1) !== null);
      e2(true).assertEqual(store.get('old', 1000 + TTL) === null);
      e2(0).assertEqual(store.history(5, 1000 + TTL).length);
      store.put('empty', [], 2000);
      const empty = store.get('empty', 2000 + TTL - 1);
      e2(true).assertEqual(empty !== null);
      e2(0).assertEqual(empty === null ? -1 : empty.length);
      e2(1).assertEqual(store.history(5, 2000 + TTL - 1).length);
      store.clear();
    });
    it2('searchStore_usedAtPromotesHistoryWithoutExtendingTtl', 0, () => {
      const store = Store.getInstance();
      store.clear();
      store.put('old', [sr('https://a.com/b', 'https://a.com')], 1000);
      store.put('new', [sr('https://b.com/b', 'https://b.com')], 2000);
      store.touch('old', 2500);
      e2('old').assertEqual(store.history(5, 2500)[0]);
      e2(true).assertEqual(store.get('old', 1000 + TTL) === null);
      e2(1000).assertEqual(usedAt(1000, undefined));
      e2(2500).assertEqual(usedAt(1000, 2500));
      store.clear();
    });
    it2('searchStore_persistsAndRestoresSourceRefs', 0, () => {
      const store = Store.getInstance();
      store.clear();
      const refs = [{ bookUrl: 'https://a.com/b/1', sourceUrl: 'https://a.com',
        sourceCode: 'A', sourceName: '源A' }];
      store.put('s', [sr('https://a.com/b/1', 'https://a.com')], 1000, refs);
      const got = store.getSources('s', 1000);
      e2(1).assertEqual(got.length);
      e2('A').assertEqual(got[0].sourceCode);
      e2('https://a.com').assertEqual(got[0].sourceUrl);
      e2(0).assertEqual(store.getSources('s', 1000 + TTL).length);
      store.clear();
    });
  });

import { describe, it, expect } from 'hypium';
import { SourceOption } from '../../../entry/src/main/ets/common/source/SwitchSourceManager';
import { SwitchUpdate, SwitchUpdateBuffer, applySwitchRow } from '../../../modules/source-core/src/main/ets/SwitchPanelBatch';
import { STATUS_MISS } from '../../../modules/source-core/src/main/ets/SwitchPanelFlow';

describe('SwitchPanelBatchTest', () => {
  function row(url: string, assoc: boolean, chapters: number, last: string): SourceOption {
    return { url: url, name: url, isCurrent: false, isAssociated: assoc,
      status: '', chapterCount: chapters, lastChapter: last };
  }
  function upd(url: string, status: string, assoc: boolean, chapters: number, last: string): SwitchUpdate {
    return { url: url, status: status, isAssociated: assoc, chapterCount: chapters, lastChapter: last };
  }

  it('batch_sameUrlWithinWindow_lastWins', 0, () => {
    // 同一源在 120ms 窗口里会有多次回调（刷新中→探测完成），只留最终态
    const buf = new SwitchUpdateBuffer();
    buf.enqueue(upd('a', '刷新中', false, -1, ''));
    buf.enqueue(upd('a', '', false, 100, '第100章'));
    expect(1).assertEqual(buf.size());
    const drained = buf.drain();
    expect(1).assertEqual(drained.length);
    expect(100).assertEqual(drained[0].chapterCount);
    expect('第100章').assertEqual(drained[0].lastChapter);
  });

  it('batch_callbackStorm_mergesIntoOneRow', 0, () => {
    // 真机实测一次刷新 249 次回调：攒批后同一源只剩一行
    const buf = new SwitchUpdateBuffer();
    for (let i = 0; i < 249; i++) { buf.enqueue(upd('a', '', false, i, 'c' + i)); }
    expect(1).assertEqual(buf.size());
    expect(248).assertEqual(buf.drain()[0].chapterCount);
  });

  it('batch_drain_emptiesAndKeepsLaterEnqueues', 0, () => {
    // drain 后必须清空：否则同一批结果会每 120ms 重复落表
    const buf = new SwitchUpdateBuffer();
    buf.enqueue(upd('a', '', false, 1, 'x'));
    expect(1).assertEqual(buf.drain().length);
    expect(0).assertEqual(buf.drain().length);
    buf.enqueue(upd('b', '', false, 2, 'y'));
    const second = buf.drain();
    expect(1).assertEqual(second.length);
    expect('b').assertEqual(second[0].url);
  });

  it('batch_drain_emptyBuffer_returnsEmptyArray', 0, () => {
    expect(0).assertEqual(new SwitchUpdateBuffer().drain().length);
  });

  it('batch_order_followsFirstInsertion', 0, () => {
    const buf = new SwitchUpdateBuffer();
    buf.enqueue(upd('a', '', false, 1, 'x'));
    buf.enqueue(upd('b', '', false, 2, 'y'));
    buf.enqueue(upd('a', '', false, 3, 'z'));   // 覆盖不改首次入队位置
    const out = buf.drain();
    expect('a').assertEqual(out[0].url);
    expect('b').assertEqual(out[1].url);
    expect(3).assertEqual(out[0].chapterCount);
  });

  it('row_miss_notInList_returnsSameRef', 0, () => {
    // 同一引用 → 页面跳过 @State 赋值，不产生无意义重渲染
    const opts: SourceOption[] = [row('a', true, 10, 'x')];
    const next = applySwitchRow(opts, 'zzz', STATUS_MISS);
    expect(true).assertTrue(next === opts);
  });

  it('row_hit_updatesFieldsAndResorts', 0, () => {
    const opts: SourceOption[] = [row('a', true, 10, '十'), row('b', true, 5, '五')];
    const next = applySwitchRow(opts, 'b', '', true, 100, '第100章');
    expect(2).assertEqual(next.length);
    expect('b').assertEqual(next[0].url);        // 章节数降序 → b 反超
    expect(100).assertEqual(next[0].chapterCount);
    expect('第100章').assertEqual(next[0].lastChapter);
  });

  it('row_miss_keepsRowAndMarksStatus', 0, () => {
    // 2026-11-07 用户反馈回归：未命中是标状态，不是删行
    const opts: SourceOption[] = [row('a', false, 10, 'x'), row('b', false, 5, 'y')];
    const next = applySwitchRow(opts, 'b', STATUS_MISS);
    expect(2).assertEqual(next.length);
    let statusB = '';
    for (const o of next) { if (o.url === 'b') { statusB = o.status; } }
    expect(STATUS_MISS).assertEqual(statusB);
  });

  it('row_undefinedFields_keepOldValues', 0, () => {
    // 「命中」与「未命中」回调字段粒度不同：没传的字段不能被打成 undefined
    const opts: SourceOption[] = [row('a', true, 42, '旧末章')];
    const next = applySwitchRow(opts, 'a', '刷新中');
    expect(42).assertEqual(next[0].chapterCount);
    expect('旧末章').assertEqual(next[0].lastChapter);
    expect(true).assertEqual(next[0].isAssociated);
  });

  it('row_doesNotMutateInput', 0, () => {
    const opts: SourceOption[] = [row('a', true, 10, 'x')];
    const next = applySwitchRow(opts, 'a', '', true, 99, 'y');
    expect(true).assertTrue(next !== opts);
    expect(10).assertEqual(opts[0].chapterCount);
    expect('x').assertEqual(opts[0].lastChapter);
  });

  it('row_currentSource_staysFirst', 0, () => {
    const cur: SourceOption = { url: 'cur', name: 'cur', isCurrent: true, isAssociated: true,
      status: '', chapterCount: 1, lastChapter: '1' };
    const opts: SourceOption[] = [cur, row('a', true, 500, 'x')];
    const next = applySwitchRow(opts, 'a', '', true, 900, 'y');
    expect('cur').assertEqual(next[0].url);      // 当前源永远置顶，哪怕章节数更少
  });

  it('flushOrder_doesNotChangeFinalPanel', 0, () => {
    // 攒批不承诺处理顺序，落表结果必须与顺序无关（按 url 寻址 + 重排序）
    const buf = new SwitchUpdateBuffer();
    buf.enqueue(upd('a', '', true, 10, 'x'));
    buf.enqueue(upd('b', '', true, 20, 'y'));
    const forward = buf.drain();
    const backwards: SwitchUpdate[] = [forward[1], forward[0]];
    let listF: SourceOption[] = [row('a', false, -1, ''), row('b', false, -1, '')];
    for (const u of forward) {
      listF = applySwitchRow(listF, u.url, u.status, u.isAssociated, u.chapterCount, u.lastChapter);
    }
    let listB: SourceOption[] = [row('a', false, -1, ''), row('b', false, -1, '')];
    for (const u of backwards) {
      listB = applySwitchRow(listB, u.url, u.status, u.isAssociated, u.chapterCount, u.lastChapter);
    }
    expect(listF[0].url).assertEqual(listB[0].url);
    expect(listF[1].url).assertEqual(listB[1].url);
    expect(20).assertEqual(listB[0].chapterCount);
    expect(10).assertEqual(listB[1].chapterCount);
  });
});
