import { describe, it, expect } from 'hypium';
import {
  DEFAULT_ONLINE_TTS_CONFIG, normalizeOnlineConfig, deserializeOnlineConfig, validateOnlineConfig,
  endpointBaseUrl, hasBackupUrl, isEndpointFailureCode, hostOf, ENDPOINT_FAILOVER_THRESHOLD,
  EndpointFailover,
} from '../../../modules/playback-core/src/main/ets/OnlineTtsFlow';
import {
  TtsRequestEntry, TtsRequestTrace, describeRequestEntry, formatCost, requestTraceSummary, traceClock,
} from '../../../modules/playback-core/src/main/ets/OnlineRequestTrace';

function cfg(over: Record<string, Object>): Object {
  return Object.assign({}, DEFAULT_ONLINE_TTS_CONFIG, over);
}

function entry(over: Record<string, Object>): TtsRequestEntry {
  return Object.assign({
    seq: 1, clock: '15:23:57', host: 'tts.example.com', chars: 43,
    costMs: 4928, ok: false, code: 2300028, prefetch: false, backup: false,
  }, over);
}

describe('EndpointFailoverTest', () => {
  it('endpoint_base_url_prefers_backup_only_when_asked_and_configured', 0, () => {
    const c = cfg({ baseUrl: 'https://a.example.com', backupUrl: 'tts2.example.com' });
    // 备用地址同样归一化（补协议、去斜杠）
    expect('https://a.example.com').assertEqual(endpointBaseUrl(c, false));
    expect('https://tts2.example.com').assertEqual(endpointBaseUrl(c, true));
  });

  it('endpoint_base_url_without_backup_stays_primary', 0, () => {
    const c = cfg({ baseUrl: 'https://a.example.com', backupUrl: '' });
    expect(false).assertEqual(hasBackupUrl(c));
    // 没配备用时即使切换状态为真，也不能拼出 `${''}/v1/audio/speech` 这种空地址
    expect('https://a.example.com').assertEqual(endpointBaseUrl(c, true));
  });

  it('is_endpoint_failure_code_only_transport_and_5xx', 0, () => {
    expect(true).assertEqual(isEndpointFailureCode(2300028)); // 超时
    expect(true).assertEqual(isEndpointFailureCode(2300007)); // 连不上
    expect(true).assertEqual(isEndpointFailureCode(2300056)); // 对端无数据
    expect(true).assertEqual(isEndpointFailureCode(-2));      // 看门狗哨兵
    expect(true).assertEqual(isEndpointFailureCode(503));     // Worker/上游挂了
    // 4xx 不进「连续失败 3 次」这套记账。401/403 例外：引擎层单独立即 flip
    // （主备密码各设各的，换一端有可能就对），不走这里的阈值。
    expect(false).assertEqual(isEndpointFailureCode(404));
    expect(false).assertEqual(isEndpointFailureCode(400));
    expect(false).assertEqual(isEndpointFailureCode(-5));     // 不是音频
  });

  it('failover_switches_after_three_consecutive_failures', 0, () => {
    expect(3).assertEqual(ENDPOINT_FAILOVER_THRESHOLD);
    const f = new EndpointFailover();
    expect('primary').assertEqual(f.describe());
    expect('stable').assertEqual(f.recordFailure());
    expect('stable').assertEqual(f.recordFailure());
    expect(2).assertEqual(f.consecutiveFails());
    expect('switch_backup').assertEqual(f.recordFailure());
    expect(true).assertEqual(f.isBackup());
    // 切过之后计数从 0 重新开始，否则下一条失败会立刻又切回去
    expect(0).assertEqual(f.consecutiveFails());
  });

  it('flip_switches_immediately_without_waiting_for_threshold', 0, () => {
    // 401/403 与等网重发要的是「换一端立刻试」，不是攒够 3 次失败再切。
    const f = new EndpointFailover();
    expect('switch_backup').assertEqual(f.flip());
    expect(true).assertEqual(f.isBackup());
    expect(0).assertEqual(f.consecutiveFails());
    f.recordFailure();
    expect('switch_primary').assertEqual(f.flip());
    expect(false).assertEqual(f.isBackup());
    expect(0).assertEqual(f.consecutiveFails());
  });

  it('failover_success_resets_the_counter', 0, () => {
    const f = new EndpointFailover();
    f.recordFailure();
    f.recordFailure();
    expect('stable').assertEqual(f.recordSuccess());
    expect(0).assertEqual(f.consecutiveFails());
    // 清零后要重新积累 3 次才切，不能「两次失败 + 一次成功 + 一次失败」就切
    expect('stable').assertEqual(f.recordFailure());
    expect(false).assertEqual(f.isBackup());
  });

  it('failover_backup_failures_probe_primary_again', 0, () => {
    // 钉死在备用上等于连「主地址已恢复」也放弃；备用连续失败 3 次要回头探主
    const f = new EndpointFailover();
    f.recordFailure(); f.recordFailure(); f.recordFailure();
    expect(true).assertEqual(f.isBackup());
    f.recordFailure(); f.recordFailure();
    expect('switch_primary').assertEqual(f.recordFailure());
    expect(false).assertEqual(f.isBackup());
  });

  it('failover_reset_on_address_change', 0, () => {
    const f = new EndpointFailover();
    f.recordFailure(); f.recordFailure(); f.recordFailure();
    f.reset();
    expect(false).assertEqual(f.isBackup());
    expect(0).assertEqual(f.consecutiveFails());
  });

  it('host_of_strips_scheme_and_path', 0, () => {
    expect('tts.coldsoul.net').assertEqual(hostOf('https://tts.coldsoul.net/v1/audio/speech'));
    expect('127.0.0.1:8787').assertEqual(hostOf('http://127.0.0.1:8787/v1/audio/speech'));
    expect('tts.example.com').assertEqual(hostOf('tts.example.com'));
  });
});

describe('BackupUrlConfigTest', () => {
  it('normalize_keeps_backup_and_trim_protocol', 0, () => {
    const n = normalizeOnlineConfig(cfg({ baseUrl: 'a.example.com', backupUrl: ' b.example.com/v1/audio/speech ' }));
    expect('https://a.example.com').assertEqual(n.baseUrl);
    expect('https://b.example.com').assertEqual(n.backupUrl);
  });

  it('deserialize_old_config_without_backup_is_empty', 0, () => {
    // 老版本只存了 baseUrl：反序列化不能把 backupUrl 变成 undefined
    const old = deserializeOnlineConfig(JSON.stringify({ enabled: true, baseUrl: 'a.example.com' }));
    expect('').assertEqual(old.backupUrl);
  });

  it('validate_rejects_same_or_plain_http_backup', 0, () => {
    const same = validateOnlineConfig(cfg({ enabled: true, baseUrl: 'https://a.example.com', backupUrl: 'https://a.example.com' }));
    expect(false).assertEqual(same.valid);
    expect(true).assertEqual(same.reason.includes('不能和主地址相同'));
    const plain = validateOnlineConfig(cfg({ enabled: true, baseUrl: 'https://a.example.com', backupUrl: 'http://b.example.com' }));
    expect(false).assertEqual(plain.valid);
    // 内网明文调试地址依旧放行
    expect(true).assertEqual(validateOnlineConfig(cfg({ enabled: true, baseUrl: 'https://a.example.com', backupUrl: 'http://192.168.1.9:8787' })).valid);
    expect(true).assertEqual(validateOnlineConfig(cfg({ enabled: true, baseUrl: 'https://a.example.com', backupUrl: '' })).valid);
  });
});

describe('TtsRequestTraceTest', () => {
  it('format_cost_ms_and_seconds', 0, () => {
    expect('0ms').assertEqual(formatCost(0));
    expect('500ms').assertEqual(formatCost(500));
    expect('3.0s').assertEqual(formatCost(2982));
    expect('15.0s').assertEqual(formatCost(15000));
  });

  it('describe_entry_marks_endpoint_kind_and_result', 0, () => {
    const okLine = describeRequestEntry(entry({ ok: true, code: 0, costMs: 2982 }));
    expect(true).assertEqual(okLine.includes('主'));
    expect(true).assertEqual(okLine.includes('当前'));
    expect(true).assertEqual(okLine.includes('3.0s'));
    expect(true).assertEqual(okLine.includes('成功'));
    const failLine = describeRequestEntry(entry({ ok: false, code: 2300028, backup: true, prefetch: true }));
    expect(true).assertEqual(failLine.includes('备'));
    expect(true).assertEqual(failLine.includes('预取'));
    expect(true).assertEqual(failLine.includes('失败 2300028'));
  });

  it('summary_counts_rate_over_recent_entries', 0, () => {
    expect('还没有请求').assertEqual(requestTraceSummary([]));
    const s = requestTraceSummary([
      entry({ ok: true }), entry({ ok: true }), entry({ ok: false }),
    ]);
    expect(true).assertEqual(s.includes('3 次'));
    expect(true).assertEqual(s.includes('2 成功'));
    expect(true).assertEqual(s.includes('67%'));
  });

  it('trace_keeps_last_capacity_and_lists_newest_first', 0, () => {
    const t = new TtsRequestTrace(2);
    t.push(entry({ seq: t.nextSeq(), clock: '10:00:01', ok: true }));
    t.push(entry({ seq: t.nextSeq(), clock: '10:00:02', ok: false }));
    t.push(entry({ seq: t.nextSeq(), clock: '10:00:03', ok: true }));
    expect(2).assertEqual(t.size());
    const lines = t.lines(5);
    expect(2).assertEqual(lines.length);
    expect(true).assertEqual(lines[0].includes('10:00:03'));
    expect(true).assertEqual(lines[1].includes('10:00:02'));
    // 序号必须与日志 [req#N] 对得上：取号是独立自增的
    expect(4).assertEqual(t.nextSeq());
  });

  it('trace_clock_is_hh_mm_ss', 0, () => {
    const d = new Date(2026, 11, 10, 15, 23, 57, 900);
    expect('15:23:57').assertEqual(traceClock(d));
  });
});
