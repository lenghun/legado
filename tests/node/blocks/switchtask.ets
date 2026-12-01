// ================= 换源任务缓存 node UT（设计: docs/design/换源当日任务缓存机制-2026-10-24.md，简报 _briefs/8_switchtask.md + 9_switchtask2.md） =================
// 覆盖：键格式（无日期段=永不过期）/解析完整性校验；manager 复用分支（done零检索/attach不重跑/重启残留重跑/边算边存/fast-path恢复）；
// 手动"缓存刷新"（任务在跑忽略/刷新期间旧文件不动+不广播/跑完原子替换+整表重铺/二次刷新忽略/刷新期间重开面板显示旧结果）
import { SwitchTaskStore, SwitchTaskRecord, SwitchTaskSourceEntry, SwitchTaskIo,
  parseSwitchTaskRecord, makeSwitchTaskKey, switchTaskBookHash } from '../../../entry/src/main/ets/common/source/SwitchTaskStore';
import { SwitchSourceManager, BatchTaskListener } from '../../../entry/src/main/ets/common/source/SwitchSourceManager';
import { BookSourceManager, BookSource } from '../../../entry/src/main/ets/common/source/BookSourceManager';
import { BookshelfManager, BookshelfItem } from '../../../entry/src/main/ets/common/bookshelf/BookshelfManager';
import { BookItem, BookInfo, ChapterItem } from '../../../modules/source-core/src/main/ets/BookSourceTypes';
import { IBookSourceEngine } from '../../../modules/source-core/src/main/ets/IBookSourceEngine';
import { describe, it, expect } from 'hypium';

const TASK_A = 'https://task-a.com';
const TASK_B = 'https://task-b.com';
const TASK_C = 'https://task-c.com';
const TASK_KEY = '剑徒之路\u0001情何以甚';

/** 内存IO（implements SwitchTaskIo，setTaskStoreForTest 注入） */
class MemorySwitchTaskIo implements SwitchTaskIo {
  files: Map<string, string> = new Map();
  /** 落盘次数（拆分后用于钉住「首跑每源写 / 手动刷新只在终态写」的接线，读内容看不出节奏） */
  writes: number = 0;

  read(key: string): string {
    const v = this.files.get(key);
    return v === undefined ? '' : v;
  }

  write(key: string, data: string): void {
    this.writes++;
    this.files.set(key, data);
  }
}

/** 可控引擎：gated=true 时 search 挂起待 release(code)/releaseAll()；probe 可按 code 门控（releaseProbe） */
class TaskEngine implements IBookSourceEngine {
  searchCalls: number = 0;
  searchCallsByCode: Map<string, number> = new Map();
  probeCalls: number = 0; // bookInfo 调用计数（等待"门控探测已挂起"的稳定窗口用）
  /** 每次探测实际用的 bookUrl（钉「书架已存 bookUrl 优先于本次搜索命中值」这条接线） */
  probeBookUrls: string[] = [];
  private gated: boolean;
  private results: Map<string, BookItem[]> = new Map();
  private pending: Array<{ code: string; resolve: (v: BookItem[]) => void }> = [];
  private gatedProbes: Map<string, Array<() => void>> = new Map();

  constructor(gated: boolean) {
    this.gated = gated;
  }

  setResult(code: string, items: BookItem[]): void {
    this.results.set(code, items);
  }

  /** 本引擎对某源的 search 次数（其他套件常驻源不计入，断言只关心自己的源） */
  callsOf(code: string): number {
    const n = this.searchCallsByCode.get(code);
    return n === undefined ? 0 : n;
  }

  gateProbe(code: string): void {
    this.gatedProbes.set(code, []);
  }

  releaseProbe(code: string): void {
    const arr = this.gatedProbes.get(code);
    if (arr !== undefined) {
      this.gatedProbes.set(code, []);
      for (const fn of arr) { fn(); }
    }
  }

  search(sourceCode: string, keyword: string, page: number): Promise<BookItem[]> {
    this.searchCalls++;
    const prev = this.searchCallsByCode.get(sourceCode);
    this.searchCallsByCode.set(sourceCode, prev === undefined ? 1 : prev + 1);
    const r = this.results.get(sourceCode);
    const items = r === undefined ? [] : r;
    if (!this.gated) { return Promise.resolve(items); }
    return new Promise<BookItem[]>((resolve) => {
      this.pending.push({ code: sourceCode, resolve: resolve });
    });
  }

  release(code: string): void {
    const r = this.results.get(code);
    const items = r === undefined ? [] : r;
    const keep: Array<{ code: string; resolve: (v: BookItem[]) => void }> = [];
    for (const p of this.pending) {
      if (p.code === code) { p.resolve(items); } else { keep.push(p); }
    }
    this.pending = keep;
  }

  /** 解除全部挂起搜索（含其他套件常驻源），各自按预设结果 resolve */
  releaseAll(): void {
    const all = this.pending;
    this.pending = [];
    for (const p of all) {
      const r = this.results.get(p.code);
      p.resolve(r === undefined ? [] : r);
    }
  }

  private makeInfo(bookUrl: string): BookInfo {
    const info: BookInfo = { name: '', author: '', bookUrl: bookUrl, coverUrl: '', intro: '', lastChapter: '', kind: '', tocUrl: bookUrl + '#toc' };
    return info;
  }

  bookInfo(sourceCode: string, bookUrl: string): Promise<BookInfo> {
    this.probeCalls++;
    this.probeBookUrls.push(bookUrl);
    return new Promise<BookInfo>((resolve) => {
      const gated = this.gatedProbes.get(sourceCode);
      if (gated !== undefined) {
        gated.push((): void => { resolve(this.makeInfo(bookUrl)); });
      } else {
        resolve(this.makeInfo(bookUrl));
      }
    });
  }

  chapterList(sourceCode: string, tocUrl: string): Promise<ChapterItem[]> {
    const chapters: ChapterItem[] = [];
    for (let i = 1; i <= 800; i++) {
      const name = (i === 800) ? '第800章' : ('第' + i + '章');
      const ch: ChapterItem = { name: name, url: tocUrl + '/c' + i };
      chapters.push(ch);
    }
    return Promise.resolve(chapters);
  }

  chapterContent(sourceCode: string, chapterUrl: string): Promise<string> {
    return Promise.resolve('');
  }
}

function makeSwitchTaskItem(): BookshelfItem {
  const item: BookshelfItem = {
    bookKey: TASK_KEY,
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

function seedTaskSources(): void {
  const mgr = BookSourceManager.getInstance();
  if (!mgr.getSource(TASK_A)) {
    const a: BookSource = { name: '任务源A', url: TASK_A, code: 'code-a', enabled: true, available: true, lastCheckTime: 0, respondTime: 0, weight: 0 };
    mgr.addSourceNoSave(a);
  }
  if (!mgr.getSource(TASK_B)) {
    const b: BookSource = { name: '任务源B', url: TASK_B, code: 'code-b', enabled: true, available: true, lastCheckTime: 0, respondTime: 0, weight: 0 };
    mgr.addSourceNoSave(b);
  }
  if (!mgr.getSource(TASK_C)) {
    const c: BookSource = { name: '任务源C', url: TASK_C, code: 'code-c', enabled: true, available: true, lastCheckTime: 0, respondTime: 0, weight: 0 };
    mgr.addSourceNoSave(c);
  }
}

function cleanupTaskSources(): void {
  const mgr = BookSourceManager.getInstance();
  mgr.removeSource(TASK_A);
  mgr.removeSource(TASK_B);
  mgr.removeSource(TASK_C);
}

function taskHitResults(): BookItem[] {
  const b: BookItem = { name: '剑徒之路', author: '情何以甚', bookUrl: 'https://task.example.com/jt', coverUrl: '', intro: '', lastChapter: '', kind: '' };
  return [b];
}

function taskMismatchResults(): BookItem[] {
  const b: BookItem = { name: '剑徒之路', author: '别人', bookUrl: 'https://task.example.com/x', coverUrl: '', intro: '', lastChapter: '', kind: '' };
  return [b];
}

function makeEntry(url: string, name: string): SwitchTaskSourceEntry {
  const e = new SwitchTaskSourceEntry();
  e.url = url;
  e.name = name;
  e.bookUrl = 'https://task.example.com/jt';
  e.chapterCount = 800;
  e.lastChapter = '第800章';
  return e;
}

/** 微任务轮询等待（全链路皆 microtask，无真实定时器） */
async function waitUntil(cond: () => boolean): Promise<void> {
  for (let i = 0; i < 5000; i++) {
    if (cond()) return;
    await Promise.resolve();
  }
}

/** 收集 onUpdate 回调为字符串（断言用） */
function mkUpCollector(arr: string[]): (url: string, count: number, last: string, isAssociated: boolean, status: string) => void {
  return (url: string, count: number, last: string, isAssociated: boolean, status: string): void => {
    arr.push(url + '|' + count + '|' + last + '|' + isAssociated + '|' + status);
  };
}

/** 空 onUpdate（刷新忽略分支断言用） */
function noopUp(url: string, count: number, last: string, isAssociated: boolean, status: string): void {}

/** 空 onMiss */
function noopMiss(url: string): void {}

describe('SwitchTaskStoreTest', () => {
  it('key_prefixHash_noDateSegment_distinguishesBook', 0, () => {
    const key = makeSwitchTaskKey('书\u0001作者');
    expect(key.startsWith('switch_task_')).assertTrue();
    expect(key).assertEqual('switch_task_' + switchTaskBookHash('书\u0001作者')); // 键=前缀+哈希，无日期段
    expect(makeSwitchTaskKey('书\u0001作者')).assertEqual(key); // 确定性
    expect(makeSwitchTaskKey('书2\u0001作者') === key).assertFalse(); // 区分书
  });

  it('parse_validDone_roundtrip_noDateField', 0, () => {
    const rec = new SwitchTaskRecord();
    rec.status = 'done';
    rec.sources = [makeEntry(TASK_A, '任务源A')];
    rec.missedUrls = [TASK_B];
    const raw = JSON.stringify(rec);
    expect(raw.includes('"date"')).assertFalse(); // 记录无日期字段：无过期判定依据（永不过期）
    const parsed = parseSwitchTaskRecord(raw);
    expect(parsed).assertNotNull();
    expect(parsed!.status).assertEqual('done');
    expect(parsed!.sources.length).assertEqual(1);
    expect(parsed!.sources[0].url).assertEqual(TASK_A);
    expect(parsed!.sources[0].name).assertEqual('任务源A');
    expect(parsed!.sources[0].bookUrl).assertEqual('https://task.example.com/jt');
    expect(parsed!.sources[0].chapterCount).assertEqual(800);
    expect(parsed!.sources[0].lastChapter).assertEqual('第800章');
    expect(parsed!.missedUrls.length).assertEqual(1);
    expect(parsed!.missedUrls[0]).assertEqual(TASK_B);
  });

  it('parse_validRunning_missedUrlsDefaultsEmpty', 0, () => {
    const raw = '{"status":"running","sources":[]}';
    const parsed = parseSwitchTaskRecord(raw);
    expect(parsed).assertNotNull();
    expect(parsed!.status).assertEqual('running');
    expect(parsed!.missedUrls.length).assertEqual(0);
  });

  it('parse_invalidVariants_returnNull', 0, () => {
    const goodSrc = { url: 'u', name: 'n', bookUrl: 'b', chapterCount: 5, lastChapter: 'l' };
    const mk = (status: string, sources?: Object, missedUrls?: Object): string =>
      JSON.stringify({ status: status, sources: sources, missedUrls: missedUrls });
    // 空串/非JSON/非对象
    expect(parseSwitchTaskRecord('')).assertNull();
    expect(parseSwitchTaskRecord('   ')).assertNull();
    expect(parseSwitchTaskRecord('garbage{')).assertNull();
    expect(parseSwitchTaskRecord('[]')).assertNull();
    expect(parseSwitchTaskRecord('null')).assertNull();
    // status 非法
    expect(parseSwitchTaskRecord(mk('pending', [goodSrc], ['m']))).assertNull();
    // sources 缺失/非数组/条目字段类型不符
    expect(parseSwitchTaskRecord(mk('done', undefined, ['m']))).assertNull();
    expect(parseSwitchTaskRecord(mk('done', 'x', ['m']))).assertNull();
    expect(parseSwitchTaskRecord(mk('done', [{ ...goodSrc, chapterCount: '5' }], ['m']))).assertNull();
    expect(parseSwitchTaskRecord(mk('done', [{ ...goodSrc, chapterCount: -1 }], ['m']))).assertNull();
    expect(parseSwitchTaskRecord(mk('done', [{ url: 'u', name: 'n', bookUrl: 'b', chapterCount: 5 }], ['m']))).assertNull();
    // missedUrls 非数组/元素非string
    expect(parseSwitchTaskRecord(mk('done', [goodSrc], 'x'))).assertNull();
    expect(parseSwitchTaskRecord(mk('done', [goodSrc], [1]))).assertNull();
    // 合法基线（对照，确保上面不是误杀）
    expect(parseSwitchTaskRecord(mk('done', [goodSrc], ['m']))).assertNotNull();
    expect(parseSwitchTaskRecord(mk('running', [goodSrc], undefined))).assertNotNull();
  });

  it('store_roundtrip_memoryIo', 0, () => {
    const io = new MemorySwitchTaskIo();
    const store = new SwitchTaskStore(io);
    expect(store.load(TASK_KEY)).assertNull(); // 无文件
    const rec = new SwitchTaskRecord();
    rec.status = 'done';
    rec.sources = [makeEntry(TASK_A, '任务源A')];
    rec.missedUrls = [];
    store.save(TASK_KEY, rec);
    const loaded = store.load(TASK_KEY);
    expect(loaded).assertNotNull();
    expect(loaded!.status).assertEqual('done');
    expect(loaded!.sources.length).assertEqual(1);
    // 坏文件 → 不完整 → null
    io.write(makeSwitchTaskKey(TASK_KEY), '{"status":"run');
    expect(store.load(TASK_KEY)).assertNull();
  });
});

describe('SwitchTaskReuseTest', () => {
  it('reuse_doneFile_neverExpires_zeroEngineCalls', 0, async () => {
    seedTaskSources();
    try {
      const store = new SwitchTaskStore(new MemorySwitchTaskIo());
      const rec = new SwitchTaskRecord();
      rec.status = 'done';
      rec.sources = [makeEntry(TASK_A, '任务源A')];
      rec.missedUrls = [TASK_B];
      store.save(TASK_KEY, rec);

      const engine = new TaskEngine(false);
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      const updated: string[] = [];
      const missed: string[] = [];
      await mgr.refreshAllSources(makeSwitchTaskItem(), mkUpCollector(updated),
        (url: string): void => { missed.push(url); });
      expect(engine.searchCalls).assertEqual(0); // 缓存done文件：零网络检索（无论多旧——记录无日期字段，无过期判定）
      expect(updated.length).assertEqual(1);
      expect(updated[0]).assertEqual(TASK_A + '|800|第800章|false|');
      expect(missed.includes(TASK_B)).assertTrue(); // 缓存固定miss
      expect(missed.includes(TASK_A)).assertFalse(); // hit源不被miss
    } finally {
      cleanupTaskSources();
    }
  });

  it('corruptFile_rerunAndPersistDone', 0, async () => {
    seedTaskSources();
    try {
      const io = new MemorySwitchTaskIo();
      const key = makeSwitchTaskKey(TASK_KEY);
      io.write(key, '{"status":"run'); // 坏文件（不完整）→ 不复用，重跑
      const store = new SwitchTaskStore(io);

      const engine = new TaskEngine(false);
      engine.setResult('code-a', taskHitResults());
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskMismatchResults());
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      const updated: string[] = [];
      const missed: string[] = [];
      await mgr.refreshAllSources(makeSwitchTaskItem(), mkUpCollector(updated),
        (url: string): void => { missed.push(url); });
      expect(engine.callsOf('code-a')).assertEqual(1); // 无有效文件 → 全量重跑（含常驻源，按源计数断言）
      expect(engine.callsOf('code-b')).assertEqual(1);
      expect(engine.callsOf('code-c')).assertEqual(1);
      expect(updated.length).assertEqual(1);
      expect(updated[0]).assertEqual(TASK_A + '|800|第800章|false|');
      expect(missed.includes(TASK_B)).assertTrue();
      expect(missed.includes(TASK_C)).assertTrue();
      const saved = parseSwitchTaskRecord(io.read(key));
      expect(saved).assertNotNull();
      expect(saved!.status).assertEqual('done'); // 落盘终态
      expect(saved!.sources.length).assertEqual(1);
      expect(saved!.sources[0].url).assertEqual(TASK_A);
      expect(saved!.missedUrls.includes(TASK_B)).assertTrue();
    } finally {
      cleanupTaskSources();
    }
  });

  it('runningTask_attach_noRerun_broadcastsToBothListeners', 0, async () => {
    seedTaskSources();
    try {
      const io = new MemorySwitchTaskIo();
      const store = new SwitchTaskStore(io);
      const engine = new TaskEngine(true); // gated：搜索挂起
      engine.setResult('code-a', taskHitResults());
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskMismatchResults());
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      const up1: string[] = [];
      const miss1: string[] = [];
      const up2: string[] = [];
      const miss2: string[] = [];
      const p1 = mgr.refreshAllSources(makeSwitchTaskItem(), mkUpCollector(up1), (url: string): void => { miss1.push(url); });
      expect(engine.callsOf('code-a')).assertEqual(1); // 任务已发起：各源搜一次
      expect(engine.callsOf('code-b')).assertEqual(1);
      expect(engine.callsOf('code-c')).assertEqual(1);
      // 任务进行中（搜索未决）→ 面板重开 = attach：replay + 挂监听，不重跑
      const p2 = mgr.refreshAllSources(makeSwitchTaskItem(), mkUpCollector(up2), (url: string): void => { miss2.push(url); });
      expect(engine.callsOf('code-a')).assertEqual(1); // attach 不新增检索
      expect(engine.callsOf('code-c')).assertEqual(1);
      engine.releaseAll(); // 解除全部挂起（含其他套件常驻源）
      await p1;
      await p2;
      expect(up1.length).assertEqual(1);
      expect(up2.length).assertEqual(1); // 广播到两个面板
      expect(up1[0]).assertEqual(TASK_A + '|800|第800章|false|');
      expect(up2[0]).assertEqual(TASK_A + '|800|第800章|false|');
      expect(miss1.includes(TASK_B)).assertTrue();
      expect(miss2.includes(TASK_B)).assertTrue();
      const saved = parseSwitchTaskRecord(io.read(makeSwitchTaskKey(TASK_KEY)));
      expect(saved).assertNotNull();
      expect(saved!.status).assertEqual('done');
    } finally {
      cleanupTaskSources();
    }
  });

  it('restart_leftoverRunningFile_rerunsFresh', 0, async () => {
    seedTaskSources();
    try {
      const io = new MemorySwitchTaskIo();
      const key = makeSwitchTaskKey(TASK_KEY);
      // 模拟重启残留：running 文件（上个进程写了一半），内存无任务
      const leftover = new SwitchTaskRecord();
      leftover.status = 'running';
      leftover.sources = [makeEntry(TASK_C, '任务源C')];
      leftover.missedUrls = [TASK_A];
      io.write(key, JSON.stringify(leftover));
      const store = new SwitchTaskStore(io);

      const engine = new TaskEngine(false);
      engine.setResult('code-a', taskHitResults());
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskMismatchResults());
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      const updated: string[] = [];
      const missed: string[] = [];
      await mgr.refreshAllSources(makeSwitchTaskItem(), mkUpCollector(updated),
        (url: string): void => { missed.push(url); });
      expect(engine.callsOf('code-a')).assertEqual(1); // 残留running无内存任务 → 保守重跑（无旧结果可保，行为同无文件）
      expect(engine.callsOf('code-b')).assertEqual(1);
      expect(engine.callsOf('code-c')).assertEqual(1);
      expect(updated.length).assertEqual(1);
      expect(updated[0]).assertEqual(TASK_A + '|800|第800章|false|');
      const saved = parseSwitchTaskRecord(io.read(key));
      expect(saved).assertNotNull();
      expect(saved!.status).assertEqual('done'); // 覆盖为终态
      expect(saved!.sources.length).assertEqual(1);
      expect(saved!.sources[0].url).assertEqual(TASK_A);
    } finally {
      cleanupTaskSources();
    }
  });

  it('persist_midFlight_runningFileHasPartialResults', 0, async () => {
    seedTaskSources();
    try {
      const io = new MemorySwitchTaskIo();
      const key = makeSwitchTaskKey(TASK_KEY);
      const store = new SwitchTaskStore(io);
      const engine = new TaskEngine(true);
      engine.setResult('code-a', taskHitResults());
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskHitResults());
      engine.gateProbe('code-c'); // C 的探测门控：制造"部分已算、任务未完"的稳定窗口
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      const updated: string[] = [];
      const missed: string[] = [];
      const p = mgr.refreshAllSources(makeSwitchTaskItem(), mkUpCollector(updated),
        (url: string): void => { missed.push(url); });
      // 初始 running 已落盘
      const init = parseSwitchTaskRecord(io.read(key));
      expect(init).assertNotNull();
      expect(init!.status).assertEqual('running');
      // 释放全部搜索（含常驻源）：A命中+探测成功、B miss 落盘；C 探测挂起 → 任务稳定停留 running
      engine.releaseAll();
      await waitUntil((): boolean => {
        const r = parseSwitchTaskRecord(io.read(key));
        return r !== null && r.status === 'running' && r.sources.length === 1 && r.missedUrls.includes(TASK_B);
      });
      expect(updated.length).assertEqual(1); // 边算边存：UI/落盘同步看到部分结果
      // 释放 C 探测 → 跑完
      engine.releaseProbe('code-c');
      await p;
      const fin = parseSwitchTaskRecord(io.read(key));
      expect(fin).assertNotNull();
      expect(fin!.status).assertEqual('done');
      expect(fin!.sources.length).assertEqual(2);
      expect(fin!.missedUrls.includes(TASK_B)).assertTrue();
      expect(updated.length).assertEqual(2);
    } finally {
      cleanupTaskSources();
    }
  });

  it('replay_restoresFastPath_selectSourceWithoutOnDemandSearch', 0, async () => {
    seedTaskSources();
    BookshelfManager.getInstance().addBook('剑徒之路', '情何以甚', TASK_B, 'https://task.example.com/b', '');
    try {
      const store = new SwitchTaskStore(new MemorySwitchTaskIo());
      const rec = new SwitchTaskRecord();
      rec.status = 'done';
      rec.sources = [makeEntry(TASK_A, '任务源A')];
      rec.missedUrls = [];
      store.save(TASK_KEY, rec);

      const engine = new TaskEngine(false);
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      const item = BookshelfManager.getInstance().getItem(TASK_KEY);
      expect(item).assertNotNull();
      await mgr.refreshAllSources(item!, noopUp, noopMiss);
      expect(engine.searchCalls).assertEqual(0); // 复用零检索
      // 点选未关联源A：replay 已恢复 fast-path bookUrl → 无"切换中"无现场搜，直接关联+切换
      const ups: string[] = [];
      let switched = '';
      let closed = false;
      await mgr.selectSource(
        { url: TASK_A, name: '任务源A', isCurrent: false, isAssociated: false, status: '', chapterCount: 800, lastChapter: '第800章' },
        TASK_KEY,
        (url: string, status: string): void => { ups.push(url + '|' + status); },
        (bookKey: string, url: string): void => { switched = url; },
        (): void => { closed = true; });
      expect(engine.searchCalls).assertEqual(0); // fast-path：零现场搜
      expect(ups.length).assertEqual(0); // 无"切换中"
      expect(switched).assertEqual(TASK_A);
      expect(closed).assertTrue();
      const after = BookshelfManager.getInstance().getItem(TASK_KEY)!;
      expect(after.bookUrls[TASK_A]).assertEqual('https://task.example.com/jt');
    } finally {
      cleanupTaskSources();
      BookshelfManager.getInstance().removeBook(BookshelfManager.makeBookKey('剑徒之路', '情何以甚'));
    }
  });
});

describe('SwitchTaskRefreshTest', () => {
  it('refresh_runningAutoTask_ignored_returnsFalse', 0, async () => {
    seedTaskSources();
    try {
      const io = new MemorySwitchTaskIo();
      const store = new SwitchTaskStore(io);
      const engine = new TaskEngine(true); // gated：搜索挂起 → 自动任务进行中
      engine.setResult('code-a', taskHitResults());
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskMismatchResults());
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      const p = mgr.refreshAllSources(makeSwitchTaskItem(), noopUp, noopMiss);
      await waitUntil((): boolean => engine.callsOf('code-a') >= 1 && engine.callsOf('code-b') >= 1 && engine.callsOf('code-c') >= 1);
      // 自动任务进行中 → 手动刷新被忽略（同书单任务实例）
      const second = await mgr.refreshTaskCache(makeSwitchTaskItem(), (): void => {}, noopUp, noopMiss);
      expect(second).assertFalse();
      expect(engine.callsOf('code-a')).assertEqual(1); // 无新增检索
      expect(engine.callsOf('code-c')).assertEqual(1);
      engine.releaseAll();
      await p;
      const saved = parseSwitchTaskRecord(io.read(makeSwitchTaskKey(TASK_KEY)));
      expect(saved).assertNotNull();
      expect(saved!.status).assertEqual('done'); // 自动任务照常完成落盘
    } finally {
      cleanupTaskSources();
    }
  });

  it('refresh_oldFileUntouchedDuringRun_atomicallyReplacedAfterDone', 0, async () => {
    seedTaskSources();
    try {
      const io = new MemorySwitchTaskIo();
      const key = makeSwitchTaskKey(TASK_KEY);
      // 旧缓存：A 命中 800 章（done）
      const oldRec = new SwitchTaskRecord();
      oldRec.status = 'done';
      oldRec.sources = [makeEntry(TASK_A, '任务源A')];
      oldRec.missedUrls = [TASK_B];
      io.write(key, JSON.stringify(oldRec));
      const store = new SwitchTaskStore(io);

      // 新一轮世界：A/B 失配、C 命中（探测门控制造"刷新进行中"稳定窗口）
      const engine = new TaskEngine(false);
      engine.setResult('code-a', taskMismatchResults());
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskHitResults());
      engine.gateProbe('code-c');
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);

      let rebuilt = 0;
      const updated: string[] = [];
      const missed: string[] = [];
      const p = mgr.refreshTaskCache(makeSwitchTaskItem(),
        (): void => { rebuilt++; },
        mkUpCollector(updated),
        (url: string): void => { missed.push(url); });
      // 搜索阶段全部完成（A/B miss 进影子），C 命中且门控探测已挂起（probeCalls≥1 保证 releaseProbe 能命中已注册的 resolver）→ 刷新任务稳定停留
      await waitUntil((): boolean => engine.callsOf('code-a') >= 1 && engine.callsOf('code-b') >= 1
        && engine.callsOf('code-c') >= 1 && engine.probeCalls >= 1);
      // 刷新期间：旧文件保持不动（仍是 A 的 done 结果）
      const mid = parseSwitchTaskRecord(io.read(key));
      expect(mid).assertNotNull();
      expect(mid!.status).assertEqual('done');
      expect(mid!.sources.length).assertEqual(1);
      expect(mid!.sources[0].url).assertEqual(TASK_A);
      expect(rebuilt).assertEqual(0); // 未触发整表重铺
      expect(updated.length).assertEqual(0); // 刷新期间不广播（界面继续显示旧结果）
      // 释放 C 探测 → 全部源跑完
      engine.releaseProbe('code-c');
      const ok = await p;
      expect(ok).assertTrue();
      // 此刻才原子替换文件：新结果 C 命中，A/B miss
      const fin = parseSwitchTaskRecord(io.read(key));
      expect(fin).assertNotNull();
      expect(fin!.status).assertEqual('done');
      expect(fin!.sources.length).assertEqual(1);
      expect(fin!.sources[0].url).assertEqual(TASK_C);
      expect(fin!.missedUrls.includes(TASK_A)).assertTrue();
      expect(fin!.missedUrls.includes(TASK_B)).assertTrue();
      // UI 回调：整表重置一次 + 新结果逐源重铺
      expect(rebuilt).assertEqual(1);
      expect(updated.length).assertEqual(1);
      expect(updated[0]).assertEqual(TASK_C + '|800|第800章|false|');
      expect(missed.includes(TASK_A)).assertTrue();
      expect(missed.includes(TASK_B)).assertTrue();
      expect(missed.includes(TASK_C)).assertFalse();
    } finally {
      cleanupTaskSources();
    }
  });

  it('refresh_inFlight_secondRefreshIgnored', 0, async () => {
    seedTaskSources();
    try {
      const io = new MemorySwitchTaskIo();
      const key = makeSwitchTaskKey(TASK_KEY);
      const oldRec = new SwitchTaskRecord();
      oldRec.status = 'done';
      oldRec.sources = [makeEntry(TASK_A, '任务源A')];
      oldRec.missedUrls = [TASK_B];
      io.write(key, JSON.stringify(oldRec));
      const store = new SwitchTaskStore(io);

      const engine = new TaskEngine(false);
      engine.setResult('code-a', taskMismatchResults());
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskHitResults());
      engine.gateProbe('code-c');
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      const p1 = mgr.refreshTaskCache(makeSwitchTaskItem(), (): void => {}, noopUp, noopMiss);
      await waitUntil((): boolean => engine.callsOf('code-c') >= 1 && engine.probeCalls >= 1);
      // 刷新进行中 → 二次刷新被忽略（同书同面板单任务实例）
      const second = await mgr.refreshTaskCache(makeSwitchTaskItem(), (): void => {}, noopUp, noopMiss);
      expect(second).assertFalse();
      expect(engine.callsOf('code-c')).assertEqual(1); // 未发起重复任务
      engine.releaseProbe('code-c');
      const first = await p1;
      expect(first).assertTrue();
    } finally {
      cleanupTaskSources();
    }
  });

  it('refresh_panelReopenDuringRun_showsOldFileResults', 0, async () => {
    seedTaskSources();
    try {
      const io = new MemorySwitchTaskIo();
      const key = makeSwitchTaskKey(TASK_KEY);
      // 旧缓存：A 命中（done）
      const oldRec = new SwitchTaskRecord();
      oldRec.status = 'done';
      oldRec.sources = [makeEntry(TASK_A, '任务源A')];
      oldRec.missedUrls = [TASK_B];
      io.write(key, JSON.stringify(oldRec));
      const store = new SwitchTaskStore(io);

      // 刷新世界：A/B miss、C 命中（探测挂起）
      const engine = new TaskEngine(false);
      engine.setResult('code-a', taskMismatchResults());
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskHitResults());
      engine.gateProbe('code-c');
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      const p = mgr.refreshTaskCache(makeSwitchTaskItem(), (): void => {}, noopUp, noopMiss);
      await waitUntil((): boolean => engine.callsOf('code-a') >= 1 && engine.callsOf('code-b') >= 1
        && engine.callsOf('code-c') >= 1 && engine.probeCalls >= 1);
      // 刷新进行中面板重开：不 attach 刷新任务、不重跑网络，直接铺旧文件结果
      const reopened: string[] = [];
      const reopenedMiss: string[] = [];
      await mgr.refreshAllSources(makeSwitchTaskItem(), mkUpCollector(reopened),
        (url: string): void => { reopenedMiss.push(url); });
      expect(engine.callsOf('code-a')).assertEqual(1); // 无新增检索
      expect(engine.callsOf('code-c')).assertEqual(1);
      expect(reopened.length).assertEqual(1); // 旧文件结果：A 800章
      expect(reopened[0]).assertEqual(TASK_A + '|800|第800章|false|');
      expect(reopenedMiss.includes(TASK_B)).assertTrue(); // 旧终态固定 miss
      expect(reopenedMiss.includes(TASK_C)).assertTrue();
      engine.releaseProbe('code-c');
      await p;
      // 刷新跑完：文件替换为新结果
      const fin = parseSwitchTaskRecord(io.read(key));
      expect(fin).assertNotNull();
      expect(fin!.sources.length).assertEqual(1);
      expect(fin!.sources[0].url).assertEqual(TASK_C);
    } finally {
      cleanupTaskSources();
    }
  });

  it('refresh_progressCallback_judgedIncrements_lastDoneEqualsTotal', 0, async () => {
    // v2.3.1简报13-C: 手动刷新跑完过程中 onProgress 依次回调 judged 递增、末次 done===total（简报10-B 语义）
    seedTaskSources();
    try {
      const io = new MemorySwitchTaskIo();
      const store = new SwitchTaskStore(io);
      const engine = new TaskEngine(false);
      engine.setResult('code-a', taskHitResults());
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskHitResults());
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);

      const dones: number[] = [];
      const removeds: number[] = [];
      const totals: number[] = [];
      const updated: string[] = [];
      const missed: string[] = [];
      const ok = await mgr.refreshTaskCache(makeSwitchTaskItem(),
        (): void => {},
        mkUpCollector(updated),
        (url: string): void => { missed.push(url); },
        (done: number, removed: number, total: number): void => {
          dones.push(done); removeds.push(removed); totals.push(total);
        });
      expect(ok).assertTrue();
      // total 动态取：单进程常驻源（stateful套件 srca/srcb）也会被本轮判定
      const total = BookSourceManager.getInstance().getSources().length;
      expect(total >= 3).assertTrue();
      expect(dones.length).assertEqual(total);
      // done 严格递增 1..total：每源恰判定一次，judged++与回调间无 await 无交错
      for (let i = 0; i < dones.length; i++) {
        expect(dones[i]).assertEqual(i + 1);
        expect(totals[i]).assertEqual(total);
        expect(removeds[i] <= dones[i]).assertTrue();
      }
      // 末次 done===total
      expect(dones[dones.length - 1]).assertEqual(total);
      // 语义佐证（跑完 replay 重铺）：A/C 命中，B 失配移除
      let hitA = false;
      let hitC = false;
      for (const u of updated) {
        if (u.indexOf(TASK_A) === 0) { hitA = true; }
        if (u.indexOf(TASK_C) === 0) { hitC = true; }
      }
      expect(hitA).assertTrue();
      expect(hitC).assertTrue();
      expect(missed.includes(TASK_B)).assertTrue();
    } finally {
      cleanupTaskSources();
    }
  });


  it('batchListener_coalesces_updates_then_flushesOnWindowAndDispose', 0, async () => {
    // 首开换源 5s 批量：窗口内只缓冲不推 UI，窗口到/dispose 一次性推
    const got: string[] = [];
    const missed: string[] = [];
    const inner = {
      onUpdate: (url: string, chapterCount: number, lastChapter: string, isAssociated: boolean, status: string): void => {
        got.push(url);
      },
      onMiss: (url: string): void => { missed.push(url); },
      onProgress: (_d: number, _r: number, _t: number): void => {},
    };
    const batch = new BatchTaskListener(inner, 40);
    batch.onUpdate('u1', 10, 'c1', false, '');
    batch.onUpdate('u2', 20, 'c2', true, '');
    batch.onMiss('m1');
    expect(0).assertEqual(got.length);      // 窗口未到：不推
    expect(0).assertEqual(missed.length);
    batch.flush();                          // 手动冲刷
    expect(2).assertEqual(got.length);
    expect(1).assertEqual(missed.length);
    batch.onUpdate('u3', 30, 'c3', false, '');
    batch.dispose();                        // dispose 兜底 flush
    expect(3).assertEqual(got.length);
    expect('u3').assertEqual(got[2]);
  });
});

// ================= 拆分后的接线（段 4 复审变异审计存活项，2026-11-26） =================
// Flow 层已被 switchsourceflow/switchrefreshflow 覆盖；这里只钉 Manager 的「谁接哪个端口/哪种落盘节奏」，
// 因为把 'auto' 写成 'refresh' 之类错误在 Flow 单测里完全看不出来。
describe('SwitchSplitWiringTest', () => {
  it('switchsplit_wiring_autoTaskPersistsEverySource', 0, async () => {
    seedTaskSources();
    try {
      const io = new MemorySwitchTaskIo();
      const store = new SwitchTaskStore(io);
      const engine = new TaskEngine(false);
      engine.setResult('code-a', taskHitResults());
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskMismatchResults());
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      const updated: string[] = [];
      const missed: string[] = [];
      // 全量跑时单例里可能还有别的 suite 留下的启用源：期望值按实际源数算，不写死 3。
      const totalSources = BookSourceManager.getInstance().getSources().length;
      await mgr.refreshAllSources(makeSwitchTaskItem(), mkUpCollector(updated),
        (url: string): void => { missed.push(url); });
      // 首跑节奏：初始 running 1 + 每源一条（hit 或 miss）+ 终态 done 1。
      // 若把 scope 误接成 'refresh'（只在满 10 条/终态写），这里会掉到 2。
      expect(io.writes).assertEqual(2 + totalSources);
      expect(updated.length).assertEqual(1);
      expect(missed.length).assertEqual(totalSources - 1);
    } finally {
      cleanupTaskSources();
    }
  });

  it('switchsplit_wiring_autoTaskMissAlsoPersistsImmediately', 0, async () => {
    seedTaskSources();
    try {
      const io = new MemorySwitchTaskIo();
      const store = new SwitchTaskStore(io);
      const engine = new TaskEngine(false);
      engine.setResult('code-a', taskMismatchResults());
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskMismatchResults());
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      await mgr.refreshAllSources(makeSwitchTaskItem(), noopUp, noopMiss);
      // 全 miss：初始 1 + 每源一条 miss + 终态 1。若 miss 不即时落盘、只剩 hit 的整记录写，会掉到 2。
      const totalSources = BookSourceManager.getInstance().getSources().length;
      expect(io.writes).assertEqual(2 + totalSources);
    } finally {
      cleanupTaskSources();
    }
  });

  it('switchsplit_wiring_manualRefreshWritesOnlyAtEndAndFiresOnHit', 0, async () => {
    seedTaskSources();
    try {
      const io = new MemorySwitchTaskIo();
      const store = new SwitchTaskStore(io);
      const engine = new TaskEngine(false);
      engine.setResult('code-a', taskHitResults());
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskMismatchResults());
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      const hits: string[] = [];
      const ok = await mgr.refreshTaskCache(makeSwitchTaskItem(), (): void => {}, noopUp, noopMiss, null,
        (url: string, bookUrl: string): void => { hits.push(url + '=' + bookUrl); });
      // 手动刷新：无初始写、每 10 条 hit 才写、终态写 1 次 → 3 源里只有 1 条 hit，落盘应为 1 次。
      // 若 scope 误接成 'auto'，每个 hit 都会写，这里会变成 4。
      expect(ok).assertTrue();
      expect(io.writes).assertEqual(1);
      // onHit 也要转给 UI（复审指出此前全仓没有断言）
      expect(hits.length).assertEqual(1);
      expect(hits[0]).assertEqual(TASK_A + '=https://task.example.com/jt');
    } finally {
      cleanupTaskSources();
    }
  });

  it('switchsplit_wiring_storedBookUrlWinsOverSearchHit', 0, async () => {
    seedTaskSources();
    BookshelfManager.getInstance().addBook('剑徒之路', '情何以甚', TASK_A, 'https://stored.example.com/a', '');
    try {
      const io = new MemorySwitchTaskIo();
      const store = new SwitchTaskStore(io);
      const engine = new TaskEngine(false);
      engine.setResult('code-a', taskHitResults()); // 搜索命中给的 bookUrl 是 book.example.com/jt
      engine.setResult('code-b', taskMismatchResults());
      engine.setResult('code-c', taskMismatchResults());
      const mgr = new SwitchSourceManager();
      mgr.setEngineForTest(engine);
      mgr.setTaskStoreForTest(store);
      await mgr.refreshAllSources(makeSwitchTaskItem(), noopUp, noopMiss);
      // 书架已存 bookUrl 必须优先（否则换源后章节地址会跳到另一个书的详情页）
      expect(engine.probeBookUrls.length > 0).assertTrue();
      expect(engine.probeBookUrls[0]).assertEqual('https://stored.example.com/a');
    } finally {
      BookshelfManager.getInstance().removeBook(TASK_KEY);
      cleanupTaskSources();
    }
  });
});