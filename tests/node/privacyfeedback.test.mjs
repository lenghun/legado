// 关于 / 隐私政策 / 问题反馈（2026-12-10）：纯函数口径在 blocks/privacyfeedback.ets，
// 这里锁住「页面接线 + 政策与 md 一致 + 反馈不泄露服务地址」三条源码契约，
// 防止后人把入口改回弹窗、或把用户填的语音地址贴进公开 Issue。
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8').replace(/\r\n/g, '\n');

await loadEtsModule(path.join(here, 'blocks', 'privacyfeedback.ets'));

const pages = JSON.parse(read('entry/src/main/resources/base/profile/main_pages.json'));
const settingsSrc = read('entry/src/main/ets/pages/SettingsView.ets');
const aboutSrc = read('entry/src/main/ets/pages/AboutPage.ets');
const privacyPageSrc = read('entry/src/main/ets/pages/PrivacyPage.ets');
const feedbackPageSrc = read('entry/src/main/ets/pages/FeedbackPage.ets');
const feedbackInfoSrc = read('entry/src/main/ets/common/platform/FeedbackInfo.ets');
const privacyMd = read('PRIVACY.md');

describe('about & privacy wiring', () => {
  it('three_pages_are_registered', 0, () => {
    for (const p of ['pages/AboutPage', 'pages/PrivacyPage', 'pages/FeedbackPage']) {
      expect(pages.src.includes(p)).assertTrue();
    }
  });

  it('settings_links_to_about_page_and_drops_stale_dialogs', 0, () => {
    expect(settingsSrc.includes("url: 'pages/AboutPage'")).assertTrue();
    // 旧版把隐私政策写成「WebView 沙箱」、问题反馈只弹一句「去浏览器」：
    // 现在真实实现已无 WebView（ADR-001），这两段不能留在设置页里误导用户。
    expect(settingsSrc.includes('WebView 沙箱')).assertFalse();
    expect(settingsSrc.includes('openIssues')).assertFalse();
  });

  it('about_page_reaches_privacy_feedback_and_repo', 0, () => {
    expect(aboutSrc.includes("url: 'pages/PrivacyPage'")).assertTrue();
    expect(aboutSrc.includes("url: 'pages/FeedbackPage'")).assertTrue();
    expect(aboutSrc.includes('FEEDBACK_REPO_URL')).assertTrue();
    expect(aboutSrc.includes('APP_VERSION')).assertTrue();
  });

  it('privacy_page_renders_body_from_single_source', 0, () => {
    expect(privacyPageSrc.includes('buildPrivacyBody(PRIVACY_SECTIONS)')).assertTrue();
    // 正文用单 Text 渲染：政策是长文，ForEach 会触发 A4 大列表规则且没必要
    expect(privacyPageSrc.includes('ForEach')).assertFalse();
  });

  it('feedback_page_never_prints_the_configured_endpoint', 0, () => {
    expect(feedbackPageSrc.includes('buildDiagCard')).assertTrue();
    expect(feedbackPageSrc.includes('buildFeedbackBody')).assertTrue();
    // 只允许读 baseUrl 长度判断「配没配」，不允许把它拼进任何展示文本
    expect(feedbackPageSrc.includes('baseUrl.length > 0')).assertTrue();
    expect(/cfg\.baseUrl\s*[,)}]/.test(feedbackPageSrc)).assertFalse();
    expect(feedbackInfoSrc.includes('baseUrl')).assertFalse();
  });

  it('privacy_md_matches_the_in_app_policy', 0, () => {
    // 应用内与仓库文档必须同义：这几句是实质承诺，改正文时两边一起改
    for (const claim of ['不收集、不上传、不出售', '不申请相机']) {
      expect(privacyMd.includes(claim)).assertTrue();
    }
    expect(privacyMd.includes('WebView')).assertFalse();
    expect(privacyMd.includes('GET_NETWORK_INFO')).assertTrue();
    expect(privacyMd.includes('在线语音')).assertTrue();
  });
});
