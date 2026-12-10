import { describe, it, expect } from 'hypium';
import {
  PRIVACY_SECTIONS, PRIVACY_KEY_CLAIMS, PRIVACY_EFFECTIVE_DATE, PRIVACY_POLICY_VERSION,
  buildPrivacyBody, buildPrivacyPlain,
} from '../../../entry/src/main/ets/common/platform/PrivacyText';
import {
  FeedbackEnv, buildDeviceLine, describeChannel, buildDiagLine, buildFeedbackBody, buildDiagCard,
} from '../../../entry/src/main/ets/common/platform/FeedbackInfo';

function env(over: Record<string, Object>): FeedbackEnv {
  return Object.assign({
    appName: '澄阅', version: '2.3.21', versionCode: 1002130,
    brand: 'HUAWEI', model: 'Mate 60', osVersion: 'HarmonyOS 5.0.0',
    onlineEnabled: false, endpointConfigured: false,
    cacheChapters: 12, logFiles: 3, logSizeText: '1.2 MB',
  }, over);
}

describe('PrivacyTextTest', () => {
  it('body_contains_every_key_claim', 0, () => {
    const body = buildPrivacyBody(PRIVACY_SECTIONS);
    for (const claim of PRIVACY_KEY_CLAIMS) {
      expect(body.includes(claim)).assertTrue();
    }
  });

  it('every_section_title_appears_in_body', 0, () => {
    const body = buildPrivacyBody(PRIVACY_SECTIONS);
    expect(PRIVACY_SECTIONS.length > 5).assertTrue();
    for (const s of PRIVACY_SECTIONS) {
      expect(body.includes(s.title)).assertTrue();
      // 每节至少一行正文，避免出现只有标题的空节
      expect(s.lines.length > 0).assertTrue();
    }
  });

  it('sections_are_separated_by_blank_line', 0, () => {
    const body = buildPrivacyBody(PRIVACY_SECTIONS);
    const marker = PRIVACY_SECTIONS[1].title;
    expect(body.includes('\n\n' + marker)).assertTrue();
    // 首节前不能有空行（页面顶部自己留白）
    expect(body.startsWith(PRIVACY_SECTIONS[0].title)).assertTrue();
  });

  it('plain_version_has_headingDate_and_no_markdown_bold', 0, () => {
    const plain = buildPrivacyPlain(PRIVACY_SECTIONS, PRIVACY_EFFECTIVE_DATE);
    expect(plain.includes('隐私政策')).assertTrue();
    expect(plain.includes(PRIVACY_EFFECTIVE_DATE)).assertTrue();
    expect(plain.includes('**')).assertFalse();
  });

  it('policy_states_the_three_permissions_and_no_camera', 0, () => {
    const body = buildPrivacyBody(PRIVACY_SECTIONS);
    expect(body.includes('ohos.permission.INTERNET')).assertTrue();
    expect(body.includes('ohos.permission.KEEP_BACKGROUND_RUNNING')).assertTrue();
    expect(body.includes('ohos.permission.GET_NETWORK_INFO')).assertTrue();
    expect(body.includes('不申请相机')).assertTrue();
    // 旧版政策里的「WebView 沙箱」已不成立（ADR-001），不能留
    expect(body.includes('WebView 沙箱')).assertFalse();
  });

  it('policy_version_is_declared', 0, () => {
    expect(PRIVACY_POLICY_VERSION.startsWith('v')).assertTrue();
    expect(PRIVACY_EFFECTIVE_DATE.length === 10).assertTrue();
  });
});

describe('FeedbackInfoTest', () => {
  it('device_line_joins_brand_model_and_os', 0, () => {
    expect('HUAWEI Mate 60 · HarmonyOS 5.0.0').assertEqual(buildDeviceLine(env({})));
  });

  it('device_line_falls_back_when_model_or_os_missing', 0, () => {
    expect('HUAWEI · HarmonyOS').assertEqual(buildDeviceLine(env({ model: '', osVersion: '' })));
    expect('未知设备 · HarmonyOS 5.0.0').assertEqual(buildDeviceLine(env({ brand: '', model: '' })));
  });

  it('channel_never_exposes_the_service_url', 0, () => {
    expect('系统 TTS').assertEqual(describeChannel(env({})));
    const online = describeChannel(env({ onlineEnabled: true, endpointConfigured: true }));
    expect(online.includes('已配置')).assertTrue();
    expect(online.includes('https://')).assertFalse();
    expect('在线语音（地址未配置）').assertEqual(
      describeChannel(env({ onlineEnabled: true, endpointConfigured: false })));
  });

  it('feedback_body_carries_version_device_channel_and_logs', 0, () => {
    const body = buildFeedbackBody(env({ onlineEnabled: true, endpointConfigured: true }));
    expect(body.includes('2.3.21 (1002130)')).assertTrue();
    expect(body.includes('HUAWEI Mate 60')).assertTrue();
    expect(body.includes('在线语音')).assertTrue();
    expect(body.includes('3 个文件 · 1.2 MB')).assertTrue();
    // 模板要留出用户自己写的空位，而不是替他编现象
    expect(body.includes('### 复现步骤')).assertTrue();
    expect(body.includes('1. ')).assertTrue();
  });

  it('diag_card_is_multi_line_and_address_free', 0, () => {
    const card = buildDiagCard(env({ onlineEnabled: true, endpointConfigured: true }));
    expect(card.split('\n').length).assertEqual(5);
    expect(card.includes('http')).assertFalse();
  });

  it('diag_line_is_single_line_for_chat_paste', 0, () => {
    const line = buildDiagLine(env({}));
    expect(line.includes('\n')).assertFalse();
    expect(line).assertEqual('澄阅 2.3.21 (1002130) · HUAWEI Mate 60 · HarmonyOS 5.0.0 · 系统 TTS');
  });
});
