import { describe, it, expect } from 'hypium';
import { analyzeContentRule, emptyContentHint, isContentRuleBlocked, isContentRuleScripted } from '../../../modules/source-core/src/main/ets/ContentRuleSupport';

function jsonSource(contentRule: string): string {
  const src: Record<string, Object> = {
    'bookSourceName': '测试源',
    'bookSourceUrl': 'https://example.com',
    'ruleContent': { 'content': contentRule } as Record<string, Object>
  };
  return JSON.stringify(src);
}

describe('ContentRuleSupport', () => {
  it('css_rule_supported', 0, () => {
    const r = analyzeContentRule(jsonSource('.con@html'));
    expect(true).assertEqual(r.supported);
    expect('').assertEqual(r.reason);
  });

  it('js_block_unsupported', 0, () => {
    const r = analyzeContentRule(jsonSource('<js>\nurl = "https:" + result.match(/initTxt/)[1];\n</js>'));
    expect(false).assertEqual(r.supported);
    expect(true).assertEqual(r.reason.indexOf('<js>') >= 0);
  });

  it('css_prefix_now_supported', 0, () => {
    // @css: 前缀已由引擎剥离（方案A），不再判为不支持
    const r = analyzeContentRule(jsonSource('@css:.g-mnc,.main@html'));
    expect(true).assertEqual(r.supported);
    expect('').assertEqual(r.reason);
  });

  it('js_prefix_unsupported', 0, () => {
    const r = analyzeContentRule(jsonSource('@js:JSON.parse(result).data.content'));
    expect(false).assertEqual(r.supported);
    expect(true).assertEqual(r.reason.indexOf('@js:') >= 0);
  });

  it('js_mid_chain_unsupported', 0, () => {
    // CSS 之后串 @js:（塔读这类）：中段脚本同样不执行
    const r = analyzeContentRule(jsonSource('#bookPartResourceUrl@value@js:java.ajax(result)'));
    expect(false).assertEqual(r.supported);
    expect(r.reason.indexOf('@js:') > -1).assertEqual(true);
  });

  it('json_prefix_now_supported_and_not_confused_with_js', 0, () => {
    // @json:/@JSon: 已支持（引擎转成 JSONPath）；关键是不能被当成 @js: 脚本
    const r = analyzeContentRule(jsonSource('@JSon:$.data.content'));
    expect(true).assertEqual(r.supported);
    expect('').assertEqual(r.reason);
    expect(false).assertEqual(isContentRuleScripted(jsonSource('@JSon:$.data.content')));
  });

  it('scripted_only_covers_script_class', 0, () => {
    // 面板标记只判脚本类：空规则不算（避免导入残缺时被判死刑）
    expect(true).assertEqual(isContentRuleScripted(jsonSource('<js>x</js>')));
    expect(true).assertEqual(isContentRuleScripted(jsonSource('@js:result')));
    expect(false).assertEqual(isContentRuleScripted(jsonSource('')));
    expect(false).assertEqual(isContentRuleScripted(jsonSource('.con@html')));
  });

  it('isBlocked_matches_supported_flag', 0, () => {
    expect(false).assertEqual(isContentRuleBlocked(jsonSource('.con@html')));
    expect(true).assertEqual(isContentRuleBlocked(jsonSource('<js>x</js>')));
  });

  it('java_call_unsupported', 0, () => {
    const r = analyzeContentRule(jsonSource('.con@html@java.ajax(result)'));
    expect(false).assertEqual(r.supported);
    expect(true).assertEqual(r.reason.indexOf('java.') >= 0);
  });

  it('empty_rule_unsupported', 0, () => {
    const r = analyzeContentRule(jsonSource(''));
    expect(false).assertEqual(r.supported);
    expect('正文规则为空').assertEqual(r.reason);
  });

  it('tauri_source_supported', 0, () => {
    const r = analyzeContentRule('@name 测试\n@url https://example.com\n@content .con@html');
    expect(true).assertEqual(r.supported);
  });

  it('hint_mentions_switch_source_when_unsupported', 0, () => {
    const hint = emptyContentHint(jsonSource('<js>x</js>'));
    expect(true).assertEqual(hint.indexOf('换源') >= 0);
  });

  it('hint_mentions_retry_when_supported', 0, () => {
    const hint = emptyContentHint(jsonSource('.con@html'));
    expect(true).assertEqual(hint.indexOf('重试') >= 0);
  });
});
