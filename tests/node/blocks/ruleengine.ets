import { parseHtml, applyRule, applyJsonPath, fullUrl, parseSearchUrl, applyUrlTemplate, normalizeSelector, textContent, innerHtml, queryAll, DomNode } from '../../../modules/source-core/src/main/ets/RuleEngineCore';
import { describe, it, expect, beforeAll, beforeEach } from 'hypium';

const HTML = '<html><body>'
  + '<div class="article-content"><p>正文一</p><p>正文二</p><p>正文三</p></div>'
  + '<div id="nr1"><p>旁路</p></div>'
  + '<a class="next" href="/c/2.html">下一章</a>'
  + '<span class="author">作者甲</span>'
  + '</body></html>';

describe('RuleEngineCore', () => {
  const doc: DomNode = parseHtml(HTML);

  it('parse_and_textContent', 0, () => {
    expect(true).assertEqual(textContent(doc).indexOf('正文一') >= 0);
    expect(true).assertEqual(textContent(doc).indexOf('作者甲') >= 0);
  });

  it('css_html_extracts_inner_html', 0, () => {
    const out = applyRule(doc, '.article-content@html');
    expect('<p>正文一</p><p>正文二</p><p>正文三</p>').assertEqual(out);
  });

  it('css_text_joins_with_newline', 0, () => {
    expect('正文一\n正文二\n正文三').assertEqual(applyRule(doc, '.article-content@p@text'));
  });

  it('css_id_text', 0, () => {
    expect('旁路').assertEqual(applyRule(doc, '#nr1@text'));
  });

  it('css_index_and_skip', 0, () => {
    expect('正文二').assertEqual(applyRule(doc, '.article-content@p.1@text'));
    expect('正文二\n正文三').assertEqual(applyRule(doc, '.article-content@p!1@text'));
  });

  it('css_attr_extraction', 0, () => {
    expect('/c/2.html').assertEqual(applyRule(doc, '.next@href'));
  });

  it('css_class_shorthand', 0, () => {
    expect('作者甲').assertEqual(applyRule(doc, 'class.author@text'));
  });

  it('regex_chain_applies_after_extract', 0, () => {
    expect('正文X').assertEqual(applyRule(doc, '.article-content@p.0@text##一##X'));
  });

  it('or_fallback_takes_first_non_empty', 0, () => {
    expect('旁路').assertEqual(applyRule(doc, '#not-exist@text||#nr1@text'));
  });

  it('jsonpath_basic_deep_index_wildcard', 0, () => {
    const data: Record<string, Object> = {
      'data': { 'content': '正文A', 'list': [{ 'n': 'n1' }, { 'n': 'n2' }] },
      'other': { 'content': '正文B' }
    };
    expect('正文A').assertEqual(applyJsonPath(data, '$.data.content'));
    expect('正文A\n正文B').assertEqual(applyJsonPath(data, '$..content'));
    expect('n1').assertEqual(applyJsonPath(data, '$.data.list[0].n'));
    expect('n1\nn2').assertEqual(applyJsonPath(data, '$.data.list[*].n'));
  });

  it('atjson_prefix_and_template', 0, () => {
    const data: Record<string, Object> = { 'data': { 'content': '正文A' } };
    expect('正文A').assertEqual(applyRule(data, '@json:$.data.content'));
    // 与旧引擎一致：只有整条规则就是 {{...}} 时才走模板
    expect('正文A').assertEqual(applyRule(data, '{{$.data.content}}'));
  });

  it('pseudo_nth_of_type_not_contains', 0, () => {
    const h = '<html><body><div id="w"><p>甲</p><p>乙</p><p>丙</p></div>'
      + '<span>一</span><span>二</span><span>三</span></body></html>';
    const d2 = parseHtml(h);
    // nth-of-type：第 2 个 p
    expect('乙').assertEqual(applyRule(d2, '#w p:nth-of-type(2)@text'));
    // nth-of-type(n+2)：从第 2 个起
    expect('乙' + String.fromCharCode(10) + '丙').assertEqual(applyRule(d2, '#w p:nth-of-type(n+2)@text'));
    // :not(第一项)
    expect('二' + String.fromCharCode(10) + '三').assertEqual(applyRule(d2, 'span:not(:nth-of-type(1))@text'));
    // :contains
    expect('丙').assertEqual(applyRule(d2, 'p:contains(丙)@text'));
  });

  it('implicit_close_li_stays_flat', 0, () => {
    // 真实页面常用 <li> 不写 </li>：必须解析成并列项，不能嵌套
    const h = '<html><body><ul><li>甲<li>乙<li>丙</ul></body></html>';
    const d2 = parseHtml(h);
    expect('甲' + String.fromCharCode(10) + '乙' + String.fromCharCode(10) + '丙').assertEqual(applyRule(d2, 'ul>li@text'));
    expect(3).assertEqual(queryAll(d2, 'ul>li').length);
  });

  it('js_rules_whitelisted_subset_only', 0, () => {
    // 2026-11-08 契约变更（ADR-005）：允许**受限表达式**，禁止任意脚本能力
    expect('2').assertEqual(applyRule(doc, '@js:1+1'));
    expect('2').assertEqual(applyRule(doc, '<js>1+1</js>'));
    expect('a-b').assertEqual(applyRule(doc, "@js:'a-'+'b'"));
    // 危险/不支持能力必须拒绝（返回空串）
    expect('').assertEqual(applyRule(doc, "@js:eval('1+1')"));
    expect('').assertEqual(applyRule(doc, "@js:require('fs')"));
    expect('').assertEqual(applyRule(doc, '@js:function(){return 1}'));
    expect('').assertEqual(applyRule(doc, '@js:java.lang.Runtime.getRuntime()'));
  });

  it('full_url_resolution', 0, () => {
    expect('https://a.com/x/1.html').assertEqual(fullUrl('https://a.com/b/c', '/x/1.html'));
    // 与旧引擎一致：相对路径按 origin 拼，不保留 base 的目录
    expect('https://a.com/x.html').assertEqual(fullUrl('https://a.com/b/c', 'x.html'));
    expect('http://b.com/z').assertEqual(fullUrl('https://a.com', 'http://b.com/z'));
    // Legado 的 bookSourceUrl#分组标签：# 不是 URL fragment，取 origin 时必须丢掉
    expect('https://a.com/x.html').assertEqual(fullUrl('https://a.com#分组', '/x.html'));
    expect('https://a.com/x.html').assertEqual(fullUrl('https://a.com/path?q=1#g', 'x.html'));
  });

  it('parse_search_url_with_options', 0, () => {
    const r = parseSearchUrl('https://a.com/s?q={{key}}&p={{page}},{"method":"POST","body":"k={{key}}"}', '斗破', 2, 'https://a.com');
    expect('https://a.com/s?q=' + encodeURIComponent('斗破') + '&p=2').assertEqual(r.url);
    expect('POST').assertEqual(r.options['method']);
    expect('k=斗破').assertEqual(r.options['body']);
  });

  it('apply_template_supports_encodeURI_baseUrl_pageArithmetic', 0, () => {
    const ctx = { key: '斗破', page: 3, baseUrl: 'https://a.com' };
    expect('https://a.com/s?k=' + encodeURIComponent('斗破')).assertEqual(applyUrlTemplate('https://a.com/s?k={{key}}', ctx));
    expect('https://a.com/b?k=' + encodeURI('斗破') + '&h=a.com').assertEqual(applyUrlTemplate('https://a.com/b?k={{java.encodeURI(key)}}&h={{host}}', ctx));
    expect('p=4').assertEqual(applyUrlTemplate('p={{page+1}}', ctx));
    expect('{{unknown}}').assertEqual(applyUrlTemplate('{{unknown}}', ctx));
  });

  it('parse_search_url_tolerates_single_quoted_options', 0, () => {
    const q = String.fromCharCode(39); // 单引号：Legado 源里常见的非严格 JSON 写法
    const raw = 'https://a.com/api,{"method":"POST","body":' + q + 'keyword={{key}}&page={{page}}' + q + '}';
    const r = parseSearchUrl(raw, '斗破', 2, 'https://a.com');
    expect('POST').assertEqual(r.options['method']);
    expect('keyword=斗破&page=2').assertEqual(r.options['body']);
  });
  it('normalize_selector_legado_dialect', 0, () => {
    // class.a b → .a.b（Legado 的 class. 前缀里可以带多个类名）
    expect('.a.b').assertEqual(normalizeSelector('class.a b'));
    expect('.a').assertEqual(normalizeSelector('class.a'));
    expect('#x').assertEqual(normalizeSelector('id.x'));
    expect('div').assertEqual(normalizeSelector('tag.div'));
  });

  it('json_bare_key_path_on_object_root', 0, () => {
    const obj = { data: { list: [{ name: 'A' }] }, title: 'X' };
    expect('X').assertEqual(applyRule(obj as Object, 'title'));            // 裸键
    expect('A').assertEqual(applyRule(obj as Object, 'data.list[0].name')); // 裸路径
  });
  it('js_arrow_and_function_decl_supported', 0, () => {
    // ADR-005 之后的白名单子集：箭头函数 / 函数声明 / 高阶数组方法
    expect('2,4,6').assertEqual(applyRule(doc, '@js:[1,2,3].map(x=>x*2).join(",")'));
    expect('2,3').assertEqual(applyRule(doc, '@js:[1,2,3].filter(v=>v>1).join(",")'));
    expect('5').assertEqual(applyRule(doc, '@js:((x,y)=>x+y)(2,3)'));
    expect('6').assertEqual(applyRule(doc, '@js:function add(a,b){return a+b} add(2,4)'));
    // 危险能力仍拒绝
    expect('').assertEqual(applyRule(doc, '@js:eval("1+1")'));
  });

});
