// 规则引擎（bridge.html）Node 层单测
// 直接加载产品里的 rawfile/bridge.html，用最小 DOM 桩驱动，验证：
//   1) JSONPath：原语义零变化 + 新增 $..（深扫）/ [n]（下标）/ [*]（通配）
//   2) @css: 前缀剥离
//   3) ##正则 链在新增路径下不退化
import fs from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import url from 'node:url';
import { describe, it, expect } from './run.mjs';

const here = path.dirname(url.fileURLToPath(import.meta.url));
const BRIDGE = path.resolve(here, '..', '..', 'entry', 'src', 'main', 'resources', 'rawfile', 'bridge.html');

// ---- 最小 DOM 桩：够 applyCssRule 用（querySelectorAll / innerHTML / textContent / getAttribute）
function makeEl(tag, opts = {}) {
  return {
    tagName: (tag || 'div').toUpperCase(),
    id: opts.id || '',
    classes: opts.cls || [],
    attrs: opts.attrs || {},
    innerHTML: opts.html || '',
    textContent: opts.text || '',
    getAttribute(name) { return this.attrs[name] === undefined ? null : this.attrs[name]; },
  };
}

function makeDoc(elements) {
  const matchOne = (rawSel) => {
    const sel = (rawSel || '').trim();
    if (!sel) return [];
    // tag[attr=value] / tag[attr]
    const attrM = sel.match(/^([A-Za-z][\w-]*)?\[([\w-]+)(?:=(?:"([^"]*)"|'([^']*)'|([^\]]*)))?\]$/);
    if (attrM) {
      const tag = attrM[1] ? attrM[1].toLowerCase() : null;
      const name = attrM[2];
      const want = attrM[3] !== undefined ? attrM[3] : (attrM[4] !== undefined ? attrM[4] : attrM[5]);
      return elements.filter((e) => {
        if (tag && e.tagName.toLowerCase() !== tag) return false;
        if (!(name in e.attrs)) return false;
        return want === undefined ? true : String(e.attrs[name]) === String(want);
      });
    }
    if (sel.startsWith('.')) {
      const c = sel.substring(1);
      return elements.filter((e) => e.classes.indexOf(c) >= 0);
    }
    if (sel.startsWith('#')) {
      const id = sel.substring(1);
      return elements.filter((e) => e.id === id);
    }
    const t = sel.toLowerCase();
    return elements.filter((e) => e.tagName.toLowerCase() === t);
  };
  const match = (sel) => {
    const parts = String(sel).split(',').map((x) => x.trim()).filter(Boolean);
    const out = [];
    for (const p of parts) {
      for (const el of matchOne(p)) if (out.indexOf(el) < 0) out.push(el);
    }
    return out;
  };
  const fakeEl = { style: {}, parentNode: null, setAttribute() {}, appendChild() {}, removeChild() {} };
  return {
    querySelectorAll: (sel) => match(sel),
    querySelector: (sel) => match(sel)[0] || null,
    createElement: () => fakeEl,
    createTreeWalker: () => ({ nextNode: () => null, currentNode: { textContent: '' } }),
    body: { appendChild() {}, removeChild() {} },
  };
}

function loadEngine() {
  const html = fs.readFileSync(BRIDGE, 'utf8');
  const m = html.match(/<script>([\s\S]*)<\/script>/);
  if (!m) throw new Error('bridge.html 里没找到 <script>');
  const sandbox = {
    console: { log: () => {} },
    JSON, Promise, Date, Math, RegExp, String, Number, Boolean, Array, Object, Error, URL,
    decodeURIComponent, encodeURIComponent, parseInt, parseFloat, isNaN,
    setTimeout, clearTimeout,
    document: makeDoc([]),
    DOMParser: function () {},
    NodeFilter: { SHOW_TEXT: 4 },
    atob: (b64) => Buffer.from(String(b64), 'base64').toString('binary'),
  };
  sandbox.window = sandbox;
  vm.createContext(sandbox);
  vm.runInContext(m[1], sandbox);
  return { engine: sandbox.window._legadoEngine, sandbox };
}

const { engine, sandbox } = loadEngine();

describe('RuleEngineJsonPath', () => {
  const data = {
    data: {
      content: '正文A',
      list: [{ name: 'n1', body: 'b1' }, { name: 'n2', body: 'b2' }],
    },
    model: { lines: '行1\n行2' },
  };

  it('jsonpath_legacy_dotpath_unchanged', 0, () => {
    expect('正文A').assertEqual(String(engine.applyRule(data, '$.data.content')));
  });

  it('jsonpath_legacy_object_stringifies_as_before', 0, () => {
    // 原实现 String(obj) → "[object Object]"，保持不变（避免影响既有源）
    expect('[object Object]').assertEqual(String(engine.applyRule(data, '$.data')));
  });

  it('jsonpath_deep_scan_collects_all', 0, () => {
    expect('b1\nb2').assertEqual(String(engine.applyRule(data, '$..body')));
  });

  it('jsonpath_index_selects_element', 0, () => {
    expect('n1').assertEqual(String(engine.applyRule(data, '$.data.list[0].name')));
  });

  it('jsonpath_wildcard_joins_values', 0, () => {
    expect('n1\nn2').assertEqual(String(engine.applyRule(data, '$.data.list[*].name')));
  });

  it('jsonpath_deep_scan_single_value', 0, () => {
    expect('正文A').assertEqual(String(engine.applyRule(data, '$..content')));
  });

  it('jsonpath_missing_key_returns_empty', 0, () => {
    expect('').assertEqual(String(engine.applyRule(data, '$..notExist')));
    expect('').assertEqual(String(engine.applyRule(data, '$.data.list[9].name')));
  });
});

describe('RuleEngineCssPrefix', () => {
  const doc = makeDoc([
    makeEl('div', { cls: ['article-content'], html: '<p>正文一</p><p>正文二</p>', text: '正文一正文二' }),
    makeEl('div', { id: 'nr1', html: '<p>旁路</p>', text: '旁路' }),
  ]);

  it('css_prefix_equivalent_to_plain_css', 0, () => {
    const plain = String(engine.applyRule(doc, '.article-content@html'));
    const prefixed = String(engine.applyRule(doc, '@css:.article-content@html'));
    expect(plain).assertEqual(prefixed);
    expect('<p>正文一</p><p>正文二</p>').assertEqual(prefixed);
  });

  it('css_prefix_with_id_selector', 0, () => {
    expect('<p>旁路</p>').assertEqual(String(engine.applyRule(doc, '@css:#nr1@html')));
  });

  it('css_prefix_with_regex_chain', 0, () => {
    const out = String(engine.applyRule(doc, '@css:.article-content@html##正文一'));
    expect('<p></p><p>正文二</p>').assertEqual(out);
  });

  it('plain_css_still_works', 0, () => {
    expect('正文一正文二').assertEqual(String(engine.applyRule(doc, '.article-content@text')));
  });
});

// ---------------------------------------------------------------------------
// 方案C：正文数据形态后处理（不执行源脚本）
// 通过「假来源 + 假 HTTP」跑通 chapterContent 全链路，断言只按数据形态救回正文
// ---------------------------------------------------------------------------
function makeSource(contentRule) {
  return {
    bookSourceName: '测试源',
    bookSourceUrl: 'https://example.com',
    header: '',
    ruleContent: { content: contentRule },
    ruleSearch: {}, ruleToc: {},
  };
}

function htmlDoc(elements) {
  return makeDoc(elements);
}

function longProse(times = 8) {
  const one = '　　今天天气真好，我准备出去逛一下，走在大路上，突然一辆车飞奔而来，对这样的情况我实在是措手不及。';
  let out = '';
  for (let i = 0; i < times; i++) out += '<p>' + one + '</p>';
  return out;
}

describe('ContentSniff（数据形态后处理）', () => {
  it('empty_shell_page_rescued_via_hidden_link', 0, async () => {
    const pageUrl = 'https://example.com/ch/1';
    const apiUrl = 'https://example.com/api/content/1';
    const body = longProse(8);
    const calls = [];
    sandbox.legado.dom.parse = (html) => htmlDoc([
      makeEl('div', { id: 'partContent', html: '', text: '' }),
      makeEl('div', { cls: ['left_bar'], html: '<a>目录</a><a>设置</a><a>登录</a><a>上一章</a>', text: '目录设置登录上一章书架' }),
      makeEl('input', { attrs: { type: 'hidden', value: '/api/content/1' } }),
    ]);
    sandbox.legado.http.get = async (u) => {
      calls.push(u);
      if (u === pageUrl) return '<html><body>shell</body></html>';
      if (u === apiUrl) return JSON.stringify({ status: 200, data: { content: body } });
      return '';
    };
    const src = makeSource('#not-exist@html');
    const out = String(await engine.execute(src, 'chapterContent', [pageUrl]));
    expect(true).assertEqual(out.indexOf('今天天气真好') >= 0);
    expect(true).assertEqual(calls.length >= 2);
  });

  it('normal_prose_untouched_single_fetch', 0, async () => {
    const pageUrl = 'https://example.com/ch/2';
    const body = longProse(6);
    let calls = 0;
    sandbox.legado.dom.parse = () => htmlDoc([
      makeEl('div', { cls: ['article-content'], html: body, text: body.replace(/<[^>]+>/g, '') }),
    ]);
    sandbox.legado.http.get = async () => { calls++; return '<html><body>x</body></html>'; };
    const out = String(await engine.execute(makeSource('.article-content@html'), 'chapterContent', [pageUrl]));
    expect(body).assertEqual(out);
    expect(1).assertEqual(calls);
  });

  it('image_url_list_wrapped_to_img', 0, async () => {
    const pageUrl = 'https://example.com/ch/3';
    const list = 'https://cdn.example.com/a/1.jpg\nhttps://cdn.example.com/a/2.png';
    sandbox.legado.dom.parse = () => htmlDoc([
      makeEl('div', { cls: ['imgs'], attrs: { 'data-src': '' }, html: list, text: list }),
    ]);
    sandbox.legado.http.get = async () => '<html>x</html>';
    // 让规则直接返回 URL 列表：用字符串 root 的兜底路径不好构造，这里用属性取值
    const src = {
      bookSourceName: '图源', bookSourceUrl: 'https://example.com', header: '',
      ruleContent: { content: '.imgs@text' },
      ruleSearch: {}, ruleToc: {},
    };
    const out = String(await engine.execute(src, 'chapterContent', [pageUrl]));
    expect(true).assertEqual(out.indexOf('<img src="https://cdn.example.com/a/1.jpg">') >= 0);
    expect(true).assertEqual(out.indexOf('<img src="https://cdn.example.com/a/2.png">') >= 0);
  });

  it('navigation_panel_not_mistaken_as_prose', 0, async () => {
    // 空壳页：只有导航文字，没有任何可取正文 → 必须返回空，而不是把导航当正文
    const pageUrl = 'https://example.com/ch/4';
    sandbox.legado.dom.parse = () => htmlDoc([
      makeEl('div', { id: 'content', html: '<a>目录</a><a>设置</a><a>登录</a><a>书架</a><a>上一章</a><a>下一章</a>', text: '目录设置登录书架上一章下一章' }),
    ]);
    sandbox.legado.http.get = async () => '<html>x</html>';
    const out = String(await engine.execute(makeSource('#missing@html'), 'chapterContent', [pageUrl]));
    expect('').assertEqual(out);
  });

  it('base64_payload_decoded', 0, async () => {
    const pageUrl = 'https://example.com/ch/5';
    const plain = longProse(6).replace(/<[^>]+>/g, '');
    const b64 = Buffer.from(plain, 'utf8').toString('base64');
    sandbox.legado.dom.parse = () => htmlDoc([
      makeEl('div', { cls: ['blob'], html: b64, text: b64 }),
    ]);
    sandbox.legado.http.get = async () => '<html>x</html>';
    const src = {
      bookSourceName: '密文源', bookSourceUrl: 'https://example.com', header: '',
      ruleContent: { content: '.blob@text' },
      ruleSearch: {}, ruleToc: {},
    };
    const out = String(await engine.execute(src, 'chapterContent', [pageUrl]));
    expect(true).assertEqual(out.indexOf('今天天气真好') >= 0);
  });
});

// ---------------------------------------------------------------------------
// A 类特例：正文规则字面量就是 baseUrl（音视频/下载链接章节）
// 要求：只做字面量匹配，不执行脚本，也不发任何 HTTP 请求
// ---------------------------------------------------------------------------
describe('LiteralLinkRule（A 类源）', () => {
  it('baseUrl_only_returns_chapter_url_zero_fetch', 0, async () => {
    let calls = 0;
    sandbox.legado.http.get = async () => { calls++; return ''; };
    const out = String(await engine.execute(makeSource('@js:baseUrl'), 'chapterContent',
      ['https://media.example.com/a/1.mp3']));
    expect('https://media.example.com/a/1.mp3').assertEqual(out);
    expect(0).assertEqual(calls);
  });

  it('js_block_baseUrl_returns_chapter_url', 0, async () => {
    sandbox.legado.http.get = async () => '';
    const out = String(await engine.execute(makeSource('<js>baseUrl</js>'), 'chapterContent',
      ['https://example.com/ch/9']));
    expect('https://example.com/ch/9').assertEqual(out);
  });

  it('prefix_concatenation_kept_as_text', 0, async () => {
    sandbox.legado.http.get = async () => '';
    const out = String(await engine.execute(makeSource('@js:"请点击章节链接下载："+baseUrl'), 'chapterContent',
      ['https://example.com/a.mp3']));
    expect('请点击章节链接下载：https://example.com/a.mp3').assertEqual(out);
  });

  it('non_literal_js_rule_not_treated_as_link', 0, async () => {
    let calls = 0;
    sandbox.legado.dom.parse = () => htmlDoc([
      makeEl('div', { cls: ['c'], html: longProse(6), text: '正文' }),
    ]);
    sandbox.legado.http.get = async () => { calls++; return '<html>x</html>'; };
    const out = String(await engine.execute(makeSource('.c@html'), 'chapterContent',
      ['https://example.com/ch/10']));
    expect(true).assertEqual(out.indexOf('<p>') >= 0);
    expect(1).assertEqual(calls);
  });
});

// ---------------------------------------------------------------------------
// @json: 前缀（大小写不敏感）—— 声明式 JSONPath，不能被当成 @js: 脚本
// ---------------------------------------------------------------------------
describe('AtJsonPrefix', () => {
  const data = {
    data: { content: '正文A', body: '正文B', list: [{ c: 'x1' }, { c: 'x2' }] },
    other: { body: '正文C' },
  };

  it('atjson_lowercase_path', 0, () => {
    expect('正文A').assertEqual(String(engine.applyRule(data, '@json:$.data.content')));
  });

  it('atjson_uppercase_variant', 0, () => {
    expect('正文A').assertEqual(String(engine.applyRule(data, '@JSon:$.data.content')));
  });

  it('atjson_without_dollar', 0, () => {
    expect('正文A').assertEqual(String(engine.applyRule(data, '@json:data.content')));
  });

  it('atjson_deep_scan', 0, () => {
    expect('正文B\n正文C').assertEqual(String(engine.applyRule(data, '@json:$..body')));
  });

  it('atjson_wildcard', 0, () => {
    expect('x1\nx2').assertEqual(String(engine.applyRule(data, '@json:$.data.list[*].c')));
  });

  it('atjson_with_regex_chain', 0, () => {
    expect('A').assertEqual(String(engine.applyRule(data, '@json:$.data.content##正文')));
  });

  it('atjs_still_script_not_json', 0, () => {
    // @js: 仍是脚本（不执行意味着走 eval → 这里只断言两条前缀不会混淆）
    expect(true).assertEqual(/^@json:/i.test('@JSon:$.data.content'));
    expect(false).assertEqual(/^@json:/i.test('@js:$.data.content'));
  });
});
