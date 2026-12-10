// 端点故障切换 + 接口请求记录（2026-12-10 真机：主地址 tts.coldsoul.net 连续超时，
// 日志里既没有请求级的「开始/耗时/结果」，也没有备地址可换）。
// 纯逻辑口径在 blocks/failover.ets，这里锁住接线与日志字段，防止被改回「只有一句 fail」。
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
// 仓库部分文件是 CRLF，切片标记统一按 LF 写，先归一化再比
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8').replace(/\r\n/g, '\n');

await loadEtsModule(path.join(here, 'blocks', 'failover.ets'));

function body(src, startMark, endMark) {
  const a = src.indexOf(startMark);
  const b = a < 0 ? -1 : src.indexOf(endMark, a);
  expect(a >= 0 && b > a).assertTrue();
  return src.slice(a, b);
}

const engineSrc = read('modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets');
const bridgeSrc = read('modules/playback-adapter/src/main/ets/TtsOnlineBridge.ets');
const pageSrc = read('entry/src/main/ets/pages/OnlineTtsSettingPage.ets');
const panelSrc = read('entry/src/main/ets/pages/components/OnlineVoicePanel.ets');
const strings = read('entry/src/main/resources/base/element/string.json');

describe('request trace wiring', () => {
  it('requestOnce_logs_start_and_done_with_cost', 0, () => {
    const fn = body(engineSrc, 'private async requestOnce(task: FetchTask)', 'finishRequest(seq');
    // 开始要有：序号、host、端点、字数、是否预取
    expect(fn.includes('[req#${seq}] start')).assertTrue();
    expect(fn.includes('host=${host}')).assertTrue();
    expect(fn.includes("endpoint=${useBackup ? 'backup' : 'primary'}")).assertTrue();
  });

  it('finishRequest_writes_cost_and_result_and_pushes_trace', 0, () => {
    const fn = body(engineSrc, 'private finishRequest(', '掐断所有在途请求');
    expect(fn.includes("[req#${seq}] done ${ok ? 'ok' : 'fail'}")).assertTrue();
    expect(fn.includes('cost=${cost}ms')).assertTrue();
    // 日志之外还要留一份给设置页看
    expect(fn.includes('onlineRequestTrace.push')).assertTrue();
  });

  it('cancelled_requests_are_logged_but_not_recorded', 0, () => {
    // 客户端主动掐断不是「地址不行」：记进成功率和端点健康会把真正的问题掩盖掉
    const fn = body(engineSrc, 'private async requestOnce(task: FetchTask)', 'private finishRequest(');
    expect(fn.includes("[req#${seq}] cancelled cost=")).assertTrue();
    // 掐断路径直接 return，不走 finishRequest（不 push、不记端点失败）
    const cancelledAt = fn.indexOf('if (slot.cancelled) {');
    const returnAt = fn.indexOf('return { bytes: null, code: CANCELLED_CODE', cancelledAt);
    expect(cancelledAt > 0).assertTrue();
    expect(returnAt > cancelledAt).assertTrue();
  });

  it('endpoint_switch_counts_only_real_failures', 0, () => {
    const fn = body(engineSrc, 'private noteEndpoint(r: RequestResult)', 'private delay(');
    expect(fn.includes('r.cancelled === true')).assertTrue();
    expect(fn.includes('isEndpointFailureCode(r.code)')).assertTrue();
    expect(fn.includes("event === 'switch_backup'")).assertTrue();
    // 没配备用时不能把状态停在「备用」，否则后面每条请求都拼不出地址
    expect(fn.includes('this.endpoint.reset()')).assertTrue();
  });

  it('requestOnce_uses_selected_endpoint_not_raw_baseUrl', 0, () => {
    const fn = body(engineSrc, 'private async requestOnce(task: FetchTask)', 'const body: string = buildSpeechBody');
    expect(fn.includes('endpointBaseUrl(cfg, useBackup)')).assertTrue();
    expect(fn.includes('const useBackup: boolean = this.endpoint.isBackup() && hasBackupUrl(cfg)')).assertTrue();
  });

  it('engine_resets_failover_when_address_changes', 0, () => {
    const fn = body(engineSrc, 'setConfig(cfg: OnlineTtsConfig): void {', 'if (changed) {');
    expect(fn.includes('cfg.backupUrl !== this.cfg.backupUrl')).assertTrue();
    expect(fn.includes('this.endpoint.reset()')).assertTrue();
  });
});

describe('backup url plumbing', () => {
  it('settings_page_has_backup_input_bound_to_state', 0, () => {
    expect(pageSrc.includes('@State backupUrl: string')).assertTrue();
    expect(pageSrc.includes('备用地址（可选）')).assertTrue();
    expect(pageSrc.includes('.onChange((v: string) => { this.backupUrl = v; })')).assertTrue();
    // 保存后回填归一化结果，用户能看到实际生效的地址
    expect(pageSrc.includes('this.backupUrl = cfg.backupUrl')).assertTrue();
  });

  it('settings_page_shows_request_records_with_manual_refresh', 0, () => {
    // 文案走 string.json（arkui-audit 禁止 Text('中文')），这里同时锁住资源键存在
    expect(strings.includes('online_request_log_title')).assertTrue();
    expect(strings.includes('online_request_log_empty')).assertTrue();
    expect(pageSrc.includes("$r('app.string.online_request_log_title')")).assertTrue();
    expect(pageSrc.includes('onlineRequestTrace.lines(')).assertTrue();
    expect(pageSrc.includes('this.refreshTrace()')).assertTrue();
  });

  it('config_survives_panel_and_speed_change', 0, () => {
    // 「只交参数」的两个入口必须原样带回备用地址，否则调一次语速就把备用地址抹掉
    expect(panelSrc.includes('backupUrl: this.cfg.backupUrl')).assertTrue();
    expect(bridgeSrc.includes('backupUrl: this.cfg.backupUrl')).assertTrue();
  });
});
