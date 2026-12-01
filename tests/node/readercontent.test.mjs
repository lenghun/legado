// ReaderContentController 的编排行为：不依赖 ArkUI struct，直接 mock host
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const mod = loadEtsModule(path.join(here, '..', '..', 'entry/src/main/ets/common/reader/ReaderContentController.ets'));
const { ReaderContentController } = mod;
const { BookshelfManager } = loadEtsModule(path.join(here, '..', '..', 'entry/src/main/ets/common/bookshelf/BookshelfManager.ets'));

function makeHost() {
  const ui = {
    content: '', paragraphs: [], loading: false, errorMsg: '', statusMsg: '', isListening: false,
    isAutoSkipping: false, currentIdx: 0, currentPage: 0, savedPage: 0, listLoading: false, showSwitchPanel: false,
    sourceOptions: [], switchRefreshing: false, switchProbeDone: 0, switchProbeTotal: 0,
  };
  const params = {
    chapterIndex: 0, chapterName: '', chapterUrl: '', bookUrl: 'b', bookName: '书', bookKey: 'k', sourceCode: 'src',
    totalChapters: 3, chapterList: [{ name: 'c0', url: 'u0' }, { name: 'c1', url: 'u1' }, { name: 'c2', url: 'u2' }],
    startChunk: 0, startPage: 0,
  };
  const state = { autoContinue: false, emptySkipCount: 0, chapterText: '这是用于验证阅读状态的正文。' };
  const calls = [];
  const timerCallbacks = {};
  const host = {
    ui: () => ui,
    readerParams: () => params,
    readerControls: () => ({
      loadChapterList: async () => ({ ok: true, chapters: params.chapterList, sourceCode: params.sourceCode, bookUrl: params.bookUrl }),
      readChapterText: async () => state.chapterText,
    }),
    isPageAlive: () => true,
    getAutoContinue: () => state.autoContinue,
    setAutoContinue: (v) => { state.autoContinue = v; calls.push(['auto', v]); },
    getEmptySkipCount: () => state.emptySkipCount,
    setEmptySkipCount: (v) => { state.emptySkipCount = v; },
    setChapter: (idx) => { calls.push(['setChapter', idx]); },
    loadContentNow: () => { calls.push(['load']); },
    completePageNow: () => { calls.push(['complete']); },
    buildPagesAndSetPage: (savedPage) => { ui.currentPage = savedPage; },
    preloadAdjacentNow: () => {},
    updateAVSessionNow: () => {},
    speakChapterNow: () => {},
    stopPlaybackBeforeLoad: () => {},
    getSwitchBatch: () => ({ enqueue: () => {}, drain: () => [] }),
    getTimers: () => ({ has: () => false, after: (key, _ms, fn) => { timerCallbacks[key] = fn; } }),
  };
  return { host, ui, params, state, calls, runTimer: (key) => timerCallbacks[key]() };
}

describe('ReaderContentControllerTest', () => {
  it('reader_nextChapter_advancesOnlyInsideBounds', 0, () => {
    const { host, calls } = makeHost();
    const c = new ReaderContentController(host);
    c.loadContent = async () => { calls.push(['load']); };
    try { c.nextChapter(); } catch (e) { console.log('NEXT_ERR', e && e.message ? e.message : String(e)); throw e; }
    expect(calls.some((x) => x[0] === 'setChapter' && x[1] === 1)).assertTrue();
    expect(calls.some((x) => x[0] === 'load')).assertTrue();
    host.ui().currentIdx = 2;
    calls.length = 0;
    c.nextChapter();
    expect(calls.length).assertEqual(0);
  });

  it('reader_loadChapterList_updatesParamsAndLoads', 0, async () => {
    const { host, params, calls } = makeHost();
    const c = new ReaderContentController(host);
    c.loadContent = async () => { calls.push(['load']); };
    try { await c.loadChapterList(); } catch (e) { console.log('LIST_ERR', e && e.message ? e.message : String(e)); throw e; }
    expect(params.totalChapters).assertEqual(3);
    expect(calls.some((x) => x[0] === 'load')).assertTrue();
    expect(host.ui().listLoading).assertFalse();
  });

  it('reader_emptyChapter_autoSkipUsesPageCompletion', 0, async () => {
    const { host, state, calls, runTimer } = makeHost();
    state.autoContinue = true;
    state.chapterText = '';
    const c = new ReaderContentController(host);
    await c.loadContent();
    expect(state.emptySkipCount).assertEqual(1);
    expect(calls.some((x) => x[0] === 'complete')).assertFalse();
    calls.length = 0;
    runTimer('pageComplete');
    expect(calls.some((x) => x[0] === 'complete')).assertTrue();
    expect(calls.some((x) => x[0] === 'load')).assertFalse();
  });

  it('reader_loadContent_restoresSavedPageInBookmark', 0, async () => {
    const { host, params } = makeHost();
    const shelf = BookshelfManager.getInstance();
    const key = BookshelfManager.makeBookKey('ReaderContent回归', '测试');
    shelf.removeBook(key);
    shelf.addBook('ReaderContent回归', '测试', 'src', 'b', '');
    params.bookKey = key;
    host.ui().savedPage = 2;
    try {
      await new ReaderContentController(host).loadContent();
      expect(shelf.getItem(key).lastPageIndex).assertEqual(2);
    } finally {
      shelf.removeBook(key);
    }
  });
});
