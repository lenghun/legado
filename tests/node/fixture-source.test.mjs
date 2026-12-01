// 确定性 fixture 书源 E2E（不起服务、不联网）：source.json + 4 个 HTML 文件
// 覆盖 搜索 → 目录 → 正文 → 空章，验证规则引擎与相对 URL 解析的端到端行为。
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '..', '..');
const fixture = path.join(root, 'tests/fixtures/legado');
const read = (name) => fs.readFileSync(path.join(fixture, name), 'utf8');

const engineMod = loadEtsModule(path.join(root, 'entry/src/main/ets/common/source/ArkBookSourceEngine.ets'));
const { ArkBookSourceEngine } = engineMod;

function fixtureHttp() {
  const routes = new Map([
    ['https://fixture.local/search?q=' + encodeURIComponent('夹具'), read('search.html')],
    ['https://fixture.local/book/1', read('toc.html')],
    ['https://fixture.local/c/1', read('c1.html')],
    ['https://fixture.local/c/2', read('c2.html')],
  ]);
  const calls = [];
  const fetch = async (url) => {
    calls.push(url);
    const hit = routes.get(url);
    return hit === undefined ? '' : hit;
  };
  return { fetch, calls };
}

describe('FixtureSourceE2ETest', () => {
  const source = read('source.json');

  it('fixture_search_returnsBookWithAbsoluteUrl', 0, async () => {
    const http = fixtureHttp();
    const eng = new ArkBookSourceEngine(http.fetch);
    const books = await eng.search(source, '夹具', 1);
    expect(books.length).assertEqual(1);
    expect(books[0].name).assertEqual('夹具书');
    expect(books[0].author).assertEqual('夹具作者');
    expect(books[0].bookUrl).assertEqual('https://fixture.local/book/1');
  });

  it('fixture_toc_returnsAllChapters', 0, async () => {
    const http = fixtureHttp();
    const eng = new ArkBookSourceEngine(http.fetch);
    const chapters = await eng.chapterList(source, 'https://fixture.local/book/1');
    expect(chapters.length).assertEqual(2);
    expect(chapters[0].name).assertEqual('第1章 开端');
    expect(chapters[0].url).assertEqual('https://fixture.local/c/1');
    expect(chapters[1].url).assertEqual('https://fixture.local/c/2');
  });

  it('fixture_content_returnsText_forNormalChapter', 0, async () => {
    const http = fixtureHttp();
    const eng = new ArkBookSourceEngine(http.fetch);
    const text = await eng.chapterContent(source, 'https://fixture.local/c/1');
    expect(text.includes('夹具正文第一段')).assertTrue();
  });

  it('fixture_content_emptyChapter_returnsEmpty', 0, async () => {
    const http = fixtureHttp();
    const eng = new ArkBookSourceEngine(http.fetch);
    const text = await eng.chapterContent(source, 'https://fixture.local/c/2');
    expect(text.trim().length).assertEqual(0);
  });
});
