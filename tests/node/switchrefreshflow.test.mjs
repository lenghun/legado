// switchsplit SwitchRefreshFlow — 可注入流水线：命中 / 两类 miss 与进度 / stored 优先 / 桶内串行
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(here, '..', '..');
const FLOW = path.join(ROOT, 'modules/source-core/src/main/ets/SwitchRefreshFlow.ets');

function loadFlow() {
  if (!fs.existsSync(FLOW)) return null;
  return loadEtsModule(FLOW);
}

const tick = () => new Promise((resolve) => setTimeout(resolve, 0));

function item() {
  return {
    bookKey: 'bk1',
    bookName: '书名',
    author: '作者',
    activeSourceUrl: 's-a',
    sourceUrls: ['s-a'],
  };
}

function source(name) {
  return { url: 's-' + name, name: name, code: 'code-' + name };
}

function probeOk(count, last) {
  return { chapterCount: count, lastChapter: last, contentBlocked: false };
}

function makeSink(rec) {
  return {
    update: (url, chapterCount, lastChapter, isAssociated, status) => {
      rec.push('update:' + url + ':' + chapterCount + ':' + status + ':' + isAssociated);
    },
    miss: (url) => { rec.push('miss:' + url); },
    progress: (done, removed, total) => { rec.push('progress:' + done + '/' + removed + '/' + total); },
  };
}

describe('SwitchRefreshFlow', () => {
  it('switchsplit_refresh_hitUpdatesAndReportsProgress', 0, async () => {
    const m = loadFlow();
    expect(m !== null).assertTrue();
    const rec = [];
    const ports = {
      searchBook: async (s) => 'bu-' + s.name,
      probeSource: async (s) => (s.name === 'b'
        ? { chapterCount: 7, lastChapter: '末章', contentBlocked: true } // 正文规则拿不到：行状态要带标记
        : probeOk(12, '末章')),
      storedBookUrl: () => '',
      onHitBookUrl: (url, bookUrl) => { rec.push('hit:' + url + '=' + bookUrl); },
      yieldToUi: async () => {},
      log: () => {},
    };
    await m.runSwitchRefreshPipeline(item(), [[source('a'), source('b')]], 1, ports, makeSink(rec));

    expect(rec).toEqual([
      'hit:s-a=bu-a', 'update:s-a:12::true', 'progress:1/0/2',
      'hit:s-b=bu-b', 'update:s-b:7:正文不可用:false', 'progress:2/0/2',
    ]);
  });

  it('switchsplit_refresh_searchMissAndProbeMissReportExactlyOnce', 0, async () => {
    const m = loadFlow();
    expect(m !== null).assertTrue();
    const rec = [];
    const ports = {
      searchBook: async (s) => (s.name === 'a' ? '' : 'bu-' + s.name),
      probeSource: async () => probeOk(-1, ''),
      storedBookUrl: () => '',
      onHitBookUrl: (url, bookUrl) => { rec.push('hit:' + url + '=' + bookUrl); },
      yieldToUi: async () => {},
      log: () => {},
    };
    await m.runSwitchRefreshPipeline(item(), [[source('a'), source('b')]], 1, ports, makeSink(rec));

    // 可用判定：章节数 >= 0 且末章名 trim 后非空（探测失败与空末章都算不可用）
    expect(m.isProbeUsable(probeOk(0, '章'))).assertTrue();
    expect(m.isProbeUsable(probeOk(-1, '章'))).assertFalse();
    expect(m.isProbeUsable(probeOk(3, '   '))).assertFalse();
    // 搜索 miss 与探测失败共用 miss + 进度出口，每源恰好一次
    expect(rec).toEqual([
      'miss:s-a', 'progress:1/1/2',
      'miss:s-b', 'progress:2/2/2',
    ]);
  });

  it('switchsplit_refresh_storedBookUrlWinsOverSearchHit', 0, async () => {
    const m = loadFlow();
    expect(m !== null).assertTrue();
    const rec = [];
    let probedWith = '';
    const ports = {
      searchBook: async () => 'bu-searched',
      probeSource: async (s, bookUrl) => { probedWith = bookUrl; return probeOk(3, '尾章'); },
      storedBookUrl: () => 'bu-stored',
      onHitBookUrl: (url, bookUrl) => { rec.push('hit:' + url + '=' + bookUrl); },
      yieldToUi: async () => {},
      log: () => {},
    };
    await m.runSwitchRefreshPipeline(item(), [[source('a')]], 1, ports, makeSink(rec));

    expect(probedWith).assertEqual('bu-stored');
    expect(rec[0]).assertEqual('hit:s-a=bu-stored');
  });

  it('switchsplit_refresh_sameBucketSerializedOtherBucketParallel', 0, async () => {
    const m = loadFlow();
    expect(m !== null).assertTrue();
    const rec = [];
    const pending = new Map();
    const ports = {
      searchBook: async (s) => 'bu-' + s.name,
      probeSource: (s) => {
        rec.push('start:' + s.name);
        return new Promise((resolve) => {
          pending.set(s.name, () => { rec.push('end:' + s.name); resolve(probeOk(5, '章')); });
        });
      },
      storedBookUrl: () => '',
      onHitBookUrl: () => {},
      yieldToUi: async () => {},
      log: () => {},
    };
    const buckets = [[source('a'), source('b')], [source('c')]];
    const sink = { update: () => {}, miss: () => {}, progress: () => {} };
    const done = m.runSwitchRefreshPipeline(item(), buckets, 2, ports, sink);

    await tick();
    await tick();
    // 同桶串行：a 未结束前 b 不得开始；异桶 c 并行起步
    expect(rec).toEqual(['start:a', 'start:c']);
    pending.get('a')();
    await tick();
    await tick();
    expect(rec).toEqual(['start:a', 'start:c', 'end:a', 'start:b']);
    pending.get('b')();
    pending.get('c')();
    await done;
  });
});
