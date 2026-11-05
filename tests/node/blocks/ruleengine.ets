import { parseHtml, applyRule, applyJsonPath, fullUrl, parseSearchUrl, textContent, innerHtml, DomNode } from '../../../entry/src/main/ets/common/RuleEngineCore';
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

  it('js_rules_never_execute', 0, () => {
    expect('').assertEqual(applyRule(doc, '@js:1+1'));
    expect('').assertEqual(applyRule(doc, '<js>1+1</js>'));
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
});
