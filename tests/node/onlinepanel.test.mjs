// 阅读页在线语音面板：标注摘要口径 + 保存后「当前段不打断、后续段用新参数重排预取」
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
const flow = loadEtsModule(path.join(root, 'modules/playback-core/src/main/ets/OnlineTtsFlow.ets'));

const { onlineSummaryText, DEFAULT_ONLINE_TTS_CONFIG, normalizeOnlineConfig } = flow;

const mgrSrc = fs.readFileSync(
  path.join(root, 'modules/playback-adapter/src/main/ets/TTSManager.ets'), 'utf8');
const engineSrc = fs.readFileSync(
  path.join(root, 'modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets'), 'utf8');
const pageSrc = fs.readFileSync(
  path.join(root, 'entry/src/main/ets/pages/ReaderPage.ets'), 'utf8');
const controlsSrc = fs.readFileSync(
  path.join(root, 'entry/src/main/ets/pages/components/ReaderControls.ets'), 'utf8');
const panelSrc = fs.readFileSync(
  path.join(root, 'entry/src/main/ets/pages/components/OnlineVoicePanel.ets'), 'utf8');

/** 按大括号配对取方法体，用于「这个方法里不许出现 X」这类源码契约 */
function methodBody(src, decl) {
  const at = src.indexOf(decl);
  if (at < 0) { return ''; }
  const open = src.indexOf('{', at);
  if (open < 0) { return ''; }
  let depth = 0;
  for (let i = open; i < src.length; i++) {
    const ch = src[i];
    if (ch === '{') { depth++; }
    else if (ch === '}') {
      depth--;
      if (depth === 0) { return src.slice(at, i + 1); }
    }
  }
  return '';
}

function cfgOf(over) {
  return normalizeOnlineConfig({ ...DEFAULT_ONLINE_TTS_CONFIG, ...over });
}

describe('control bar summary', () => {
  it('summary_omits_default_style', 0, () => {
    // 默认「通用」不占位：行只有音色 + 语速，够短才放得进控制栏
    expect(onlineSummaryText(DEFAULT_ONLINE_TTS_CONFIG)).assertEqual('晓晓 · 温柔 · 1.00x');
  });

  it('summary_shows_style_when_not_default', 0, () => {
    const s = onlineSummaryText(cfgOf({ style: 'calm' }));
    expect(s.includes('平静舒缓')).assertTrue();
    expect(s.includes('1.00x')).assertTrue();
  });

  it('summary_speed_is_clamped_and_padded', 0, () => {
    expect(onlineSummaryText(cfgOf({ speed: 9 })).includes('2.00x')).assertTrue();
    expect(onlineSummaryText(cfgOf({ speed: 0.1 })).includes('0.50x')).assertTrue();
    expect(onlineSummaryText(cfgOf({ speed: NaN })).includes('1.00x')).assertTrue();
  });
});

describe('live config apply keeps current segment', () => {
  const live = methodBody(mgrSrc, 'async applyOnlineConfigLive(cfg: OnlineTtsConfig)');
  const re = methodBody(mgrSrc, 'private reprefetchFollowing(reason: string)');

  it('live_apply_reprefetches_after_apply', 0, () => {
    expect(live.length > 0).assertTrue();
    expect(live.includes('this.online.apply(cfg)')).assertTrue();
    expect(live.includes('reprefetchFollowing')).assertTrue();
    // 顺序：先应用配置（缓存按新参数作废），再重排预取
    expect(live.indexOf('this.online.apply(cfg)') < live.indexOf('reprefetchFollowing')).assertTrue();
  });

  it('live_apply_never_stops_playback', 0, () => {
    // 改参数不能打断正在播的这段（暂停/停稳/重读都会让声音断一下）
    for (const forbidden of ['this.pause(', 'stopOnly(', 'stopAndSpeak(', 'this.clear(', 'requestStopThen(']) {
      expect(live.includes(forbidden)).assertFalse();
    }
  });

  it('reprefetch_uses_same_prefetch_rule', 0, () => {
    // 与 doSpeak 同一套：本段之后 depth 段 + 预读队列里的下一页首段
    expect(re.includes('prefetchTexts(this.chunks')).assertTrue();
    expect(re.includes('this.preload.peek(depth)')).assertTrue();
    expect(re.includes('this.online.warm(following)')).assertTrue();
    expect(re.includes('this.online.isActive()')).assertTrue();
  });

  it('reprefetch_noop_when_prefetch_off_or_idle', 0, () => {
    expect(re.includes('depth <= 0')).assertTrue();
    expect(re.includes('this.chunks.length === 0')).assertTrue();
  });

  it('engine_drops_stale_cache_after_param_change', 0, () => {
    // 改参数时旧参数的在途请求可能晚到：它们不能再写缓存，否则挤掉刚预取的新段
    expect(engineSrc.includes('this.cfgEpoch++')).assertTrue();
    expect(engineSrc.includes('epoch === this.cfgEpoch')).assertTrue();
    // 守卫必须在 putCache 之前
    expect(engineSrc.indexOf('epoch === this.cfgEpoch') < engineSrc.indexOf('this.putCache(task.key, r.bytes)')).assertTrue();
  });
});

describe('reader page wiring', () => {
  it('panel_only_for_online_channel', 0, () => {
    const open = methodBody(pageSrc, 'private openOnlinePanel()');
    expect(open.includes('isOnlineActive()')).assertTrue();
    expect(open.includes('showOnlinePanel = true')).assertTrue();
    // 系统引擎没有音色/音调这些参数，不能给入口
    expect(open.indexOf('isOnlineActive()') < open.indexOf('showOnlinePanel = true')).assertTrue();
  });

  it('save_goes_through_live_apply', 0, () => {
    expect(pageSrc.includes('OnlineVoicePanel({')).assertTrue();
    const apply = methodBody(pageSrc, 'private applyOnlineVoice(cfg: OnlineTtsConfig)');
    expect(apply.includes('applyOnlineConfigLive(cfg)')).assertTrue();
    expect(apply.includes('syncOnlineSummary()')).assertTrue();
    expect(apply.includes('showOnlinePanel = false')).assertTrue();
    // 不重排、不重读、不换页：保存只换参数
    for (const forbidden of ['loadContent(', 'speakChapter()', 'setPage(', 'buildPages()']) {
      expect(apply.includes(forbidden)).assertFalse();
    }
  });

  it('controls_get_online_summary_and_entry', 0, () => {
    expect(pageSrc.includes('onlineActive: this.onlineActive')).assertTrue();
    expect(pageSrc.includes('onlineSummary: this.onlineSummary')).assertTrue();
    expect(pageSrc.includes('onOpenOnline: () => { this.openOnlinePanel(); }')).assertTrue();
  });

  it('back_press_closes_panel_before_reader', 0, () => {
    const back = methodBody(pageSrc, 'onBackPress(): boolean');
    const panelAt = back.indexOf('if (this.showOnlinePanel)');
    const switchAt = back.indexOf('if (this.showSwitchPanel)');
    expect(panelAt >= 0).assertTrue();
    expect(panelAt < switchAt).assertTrue();
  });
});

describe('control bar rows', () => {
  it('online_row_replaces_speed_row', 0, () => {
    const onlineAt = controlsSrc.indexOf('if (this.onlineActive)');
    const elseAt = controlsSrc.indexOf('} else {', onlineAt);
    const speedAt = controlsSrc.indexOf('Slider({ value: this.speed');
    expect(onlineAt > 0).assertTrue();
    // 在线模式：语速行整行不渲染（语速在面板里）；系统引擎仍保留语速行
    expect(elseAt > onlineAt).assertTrue();
    expect(speedAt > elseAt).assertTrue();
    expect(controlsSrc.includes('this.onOpenOnline()')).assertTrue();
    expect(controlsSrc.includes('this.onlineSummary')).assertTrue();
  });
});

describe('online voice panel', () => {
  it('panel_keeps_switch_and_url', 0, () => {
    const submit = methodBody(panelSrc, 'private submit()');
    // 面板只改听感参数：开关与服务地址原样带回，避免「保存配速把在线语音关了」
    expect(submit.includes('enabled: this.cfg.enabled')).assertTrue();
    expect(submit.includes('baseUrl: this.cfg.baseUrl')).assertTrue();
  });

  it('panel_is_draft_until_save', 0, () => {
    // 只允许 submit 里调 onSave：拖滑杆/关面板都不落值
    expect((panelSrc.match(/this\.onSave\(/g) || []).length).assertEqual(1);
    expect(panelSrc.includes('onClose()')).assertTrue();
    expect(panelSrc.includes('aboutToAppear()')).assertTrue();
  });

  it('panel_reuses_slider_step_row', 0, () => {
    expect((panelSrc.match(/SliderStepRow\(\{/g) || []).length).assertEqual(4);
  });
});
