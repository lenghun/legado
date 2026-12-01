import { ArkBookSourceEngine, SourceFetch, extractAjaxUrls } from '../../../entry/src/main/ets/common/source/ArkBookSourceEngine';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';

const SOURCE_HTML = JSON.stringify({
  'bookSourceUrl': 'https://x.com',
  'searchUrl': '/s?q={{key}}',
  'header': '{"Referer":"https://x.com"}',
  'ruleSearch': {
    'bookList': '.result', 'name': '.title@text', 'author': '.author@text',
    'bookUrl': 'a@href', 'lastChapter': '.latest@text'
  },
  'ruleToc': { 'chapterList': '#list a', 'chapterName': 'text', 'chapterUrl': 'href', 'nextTocUrl': '.next@href' },
  'ruleContent': { 'content': '.content@html' }
});

const SEARCH_HTML = '<html><body>'
  + '<div class="result"><a class="title" href="/b/1">书一</a><span class="author">作者甲</span><span class="latest">第9章</span></div>'
  + '<div class="result"><a class="title" href="/b/2">书二</a><span class="author">作者乙</span><span class="latest">第3章</span></div>'
  + '</body></html>';

const TOC_HTML_1 = '<html><body><div id="list"><a href="/c/1">第1章</a><a href="/c/2">第2章</a></div>'
  + '<a class="next" href="/toc/2">下一页</a></body></html>';
const TOC_HTML_2 = '<html><body><div id="list"><a href="/c/2">第2章</a><a href="/c/3">第3章</a></div></body></html>';

const CHAP_HTML = '<html><body><div class="content"><p>正文第一段</p><p>正文第二段</p></div></body></html>';

const SOURCE_JSON = JSON.stringify({
  'bookSourceUrl': 'https://api.com',
  'searchUrl': '/search?k={{key}}',
  'ruleSearch': {
    'bookList': '$.data.list', 'name': '$.name', 'author': '$.author',
    'bookUrl': '$.url', 'lastChapter': '$.last'
  },
  'ruleToc': { 'chapterList': '$.data.chapters', 'chapterName': '$.title', 'chapterUrl': '$.link' },
  'ruleContent': { 'content': '$.data.content' }
});

const SEARCH_JSON = JSON.stringify({
  'data': {
    'list': [
      { 'name': '接口书', 'author': '接口作者', 'url': '/book/9', 'last': '第99章' }
    ]
  }
});

/** 可编程假 HTTP：按 url 精确匹配返回，未命中返回空串并记录 */
class FakeHttp {
  routes: Map<string, string> = new Map();
  calls: string[] = [];
  add(url: string, body: string): FakeHttp { this.routes.set(url, body); return this; }
  fetch: SourceFetch = async (url: string, _method: string, _body: string, _headers: string): Promise<string> => {
    this.calls.push(url);
    const hit = this.routes.get(url);
    return hit === undefined ? '' : hit;
  };
}

describe('ArkBookSourceEngine', () => {
  it('search_html_extracts_books_and_absolute_urls', 0, async () => {
    const http = new FakeHttp().add('https://x.com/s?q=' + encodeURIComponent('斗破'), SEARCH_HTML);
    const eng = new ArkBookSourceEngine(http.fetch);
    const books = await eng.search(SOURCE_HTML, '斗破', 1);
    expect(2).assertEqual(books.length);
    expect('书一').assertEqual(books[0].name);
    expect('作者甲').assertEqual(books[0].author);
    expect('https://x.com/b/1').assertEqual(books[0].bookUrl);
    expect('第9章').assertEqual(books[0].lastChapter);
  });

  it('search_json_extracts_books', 0, async () => {
    const http = new FakeHttp().add('https://api.com/search?k=' + encodeURIComponent('斗破'), SEARCH_JSON);
    const eng = new ArkBookSourceEngine(http.fetch);
    const books = await eng.search(SOURCE_JSON, '斗破', 1);
    expect(1).assertEqual(books.length);
    expect('接口书').assertEqual(books[0].name);
    expect('https://api.com/book/9').assertEqual(books[0].bookUrl);
  });

  it('chapterList_follows_nextTocUrl_and_dedupes', 0, async () => {
    const http = new FakeHttp()
      .add('https://x.com/toc', TOC_HTML_1)
      .add('https://x.com/toc/2', TOC_HTML_2);
    const eng = new ArkBookSourceEngine(http.fetch);
    const chapters = await eng.chapterList(SOURCE_HTML, 'https://x.com/toc');
    expect(3).assertEqual(chapters.length);
    expect('第3章').assertEqual(chapters[2].name);
    expect('https://x.com/c/3').assertEqual(chapters[2].url);
  });

  it('chapterContent_css_rule', 0, async () => {
    const http = new FakeHttp().add('https://x.com/c/1', CHAP_HTML);
    const eng = new ArkBookSourceEngine(http.fetch);
    const text = await eng.chapterContent(SOURCE_HTML, 'https://x.com/c/1');
    expect(true).assertEqual(text.indexOf('正文第一段') >= 0);
  });

  it('chapterContent_rescues_empty_shell_via_hidden_link', 0, async () => {
    const shell = '<html><body><div id="partContent"></div><input type="hidden" id="u" value="/api/c/1"></body></html>';
    const apiJson = JSON.stringify({ 'status': 200, 'data': { 'content': '<p>' + '填充'.repeat(60) + '</p>' } });
    const http = new FakeHttp()
      .add('https://x.com/c/1', shell)
      .add('https://x.com/api/c/1', apiJson);
    const eng = new ArkBookSourceEngine(http.fetch);
    const text = await eng.chapterContent(SOURCE_HTML, 'https://x.com/c/1');
    expect(true).assertEqual(text.indexOf('填充填充') >= 0);
  });

  it('chapterContent_rescues_common_container_when_rule_misses', 0, async () => {
    const page = '<html><body><div id="content"><p>' + '备用正文'.repeat(40) + '</p></div></body></html>';
    const http = new FakeHttp().add('https://x.com/c/9', page);
    const eng = new ArkBookSourceEngine(http.fetch);
    const text = await eng.chapterContent(SOURCE_HTML, 'https://x.com/c/9');
    expect(true).assertEqual(text.indexOf('备用正文') >= 0);
  });

  it('link_only_rule_returns_chapter_url_without_fetch', 0, async () => {
    const src = JSON.stringify({
      'bookSourceUrl': 'https://m.com',
      'ruleContent': { 'content': '@js:baseUrl' }
    });
    const http = new FakeHttp();
    const eng = new ArkBookSourceEngine(http.fetch);
    const out = await eng.chapterContent(src, 'https://m.com/a/1.mp3');
    expect('https://m.com/a/1.mp3').assertEqual(out);
    expect(0).assertEqual(http.calls.length);
  });

  it('js_content_rule_whitelisted_subset', 0, async () => {
    // ADR-005：<js> 走受限表达式求值（此处 1+1=2），危险能力仍拒绝
    const src = JSON.stringify({ 'bookSourceUrl': 'https://s.com', 'ruleContent': { 'content': '<js>1+1</js>' } });
    const http = new FakeHttp().add('https://s.com/c/1', '<html><body>no match</body></html>');
    const eng = new ArkBookSourceEngine(http.fetch);
    expect('2').assertEqual(await eng.chapterContent(src, 'https://s.com/c/1'));
    const bad = JSON.stringify({ 'bookSourceUrl': 'https://s.com', 'ruleContent': { 'content': "<js>eval('x')</js>" } });
    expect('').assertEqual(await eng.chapterContent(bad, 'https://s.com/c/1'));
  });

  it('replaceRegex_applied_after_extract', 0, async () => {
    const page = '<html><body><div class="content"><p>正文（本章完）</p></div></body></html>';
    const src = JSON.stringify({
      'bookSourceUrl': 'https://r.com',
      'ruleContent': { 'content': '.content@p@text', 'replaceRegex': '（本章完）' }
    });
    const http = new FakeHttp().add('https://r.com/c/1', page);
    const eng = new ArkBookSourceEngine(http.fetch);
    const out = await eng.chapterContent(src, 'https://r.com/c/1');
    expect('正文').assertEqual(out);
  });

  it('bookList_class_shorthand_supported', 0, async () => {
    // 旧引擎列表规则支持 class./id./tag. 简写（class.novels@li!0 这类）；新引擎必须一致
    const src = JSON.stringify({
      'bookSourceUrl': 'https://x.com#分组标签',
      'searchUrl': '/s?q={{key}}',
      'ruleSearch': { 'bookList': 'class.result@li!0', 'name': '.title@text', 'bookUrl': 'a@href' }
    });
    const page = '<html><body><ul class="result"><li><a class="title" href="/b/1">书一</a></li><li><a class="title" href="/b/2">书二</a></li></ul></body></html>';
    const http = new FakeHttp().add('https://x.com/s?q=' + encodeURIComponent('斗破'), page);
    const eng = new ArkBookSourceEngine(http.fetch);
    const books = await eng.search(src, '斗破', 1);
    expect(2).assertEqual(books.length);
    // bookSourceUrl 带 #分组标签 时，相对链接必须仍按 origin 补全
    expect('https://x.com/b/1').assertEqual(books[0].bookUrl);
  });

  it('bookInfo_extracts_tocUrl', 0, async () => {
    const page = '<html><body><h1 class="n">书名</h1><a class="toc" href="/toc">目录</a></body></html>';
    const src = JSON.stringify({
      'bookSourceUrl': 'https://b.com',
      'ruleBookInfo': { 'name': '.n@text', 'tocUrl': '.toc@href' }
    });
    const http = new FakeHttp().add('https://b.com/book/1', page);
    const eng = new ArkBookSourceEngine(http.fetch);
    const info = await eng.bookInfo(src, 'https://b.com/book/1');
    expect('书名').assertEqual(info.name);
    expect('https://b.com/toc').assertEqual(info.tocUrl);
  });
  it('search_decodes_base64_json_response', 0, async () => {
    // P6：有 API 源直接返回 base64(JSON)
    const payload = JSON.stringify({ data: { list: [{ title: '道门见闻', url: '/b/1' }] } });
    const b64 = Buffer.from(payload, 'utf8').toString('base64');
    const src = JSON.stringify({
      'bookSourceUrl': 'https://b64.com',
      'searchUrl': '/api?q={{key}}',
      'ruleSearch': { 'bookList': '$.data.list', 'name': '$.title', 'bookUrl': '$.url' }
    });
    const http = new FakeHttp().add('https://b64.com/api?q=' + encodeURIComponent('道门见闻'), b64);
    const eng = new ArkBookSourceEngine(http.fetch);
    const out = await eng.search(src, '道门见闻', 1);
    expect(1).assertEqual(out.length);
    expect('道门见闻').assertEqual(out[0].name);
  });

  it('search_falls_back_to_anchor_when_rules_empty', 0, async () => {
    // P3：name/bookUrl 规则空时，回退到条目里的 <a> 文本与 href
    const html = '<ul><li><a href="/book/9">道门见闻</a></li></ul>';
    const src = JSON.stringify({
      'bookSourceUrl': 'https://fb.com',
      'searchUrl': '/s?q={{key}}',
      'ruleSearch': { 'bookList': 'li', 'name': '.not-exist@text', 'bookUrl': '.not-exist@href' }
    });
    const http = new FakeHttp().add('https://fb.com/s?q=' + encodeURIComponent('道门见闻'), html);
    const eng = new ArkBookSourceEngine(http.fetch);
    const out = await eng.search(src, '道门见闻', 1);
    expect(1).assertEqual(out.length);
    expect('道门见闻').assertEqual(out[0].name);
    expect('https://fb.com/book/9').assertEqual(out[0].bookUrl);
  });

});

import { describe as d2, it as it2, expect as e2 } from 'hypium';
  d2('AjaxUrlExtractTest', () => {
    it2('extractAjaxUrls_doubleQuotes', 0, () => {
      const urls = extractAjaxUrls('x = java.ajax("https://a.com/1"); y = java.ajax("https://a.com/2")', 2);
      e2(2).assertEqual(urls.length);
      e2('https://a.com/1').assertEqual(urls[0]);
      e2('https://a.com/2').assertEqual(urls[1]);
    });
    it2('extractAjaxUrls_singleQuotes', 0, () => {
      const urls = extractAjaxUrls("java.ajax('https://b.com/x')", 2);
      e2(1).assertEqual(urls.length);
      e2('https://b.com/x').assertEqual(urls[0]);
    });
    it2('extractAjaxUrls_ignoresNonHttp', 0, () => {
      const urls = extractAjaxUrls("java.ajax('ftp://x') java.ajax('https://c.com/ok')", 2);
      e2(1).assertEqual(urls.length);
      e2('https://c.com/ok').assertEqual(urls[0]);
    });
    it2('extractAjaxUrls_respectsMax', 0, () => {
      const urls = extractAjaxUrls('java.ajax("https://a/1") java.ajax("https://a/2") java.ajax("https://a/3")', 2);
      e2(2).assertEqual(urls.length);
    });
  });
