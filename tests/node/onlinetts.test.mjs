// 在线语音（tts.example.com）纯逻辑契约：URL 归一化 / 请求体 / 参数夹取 / 错误码翻译
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const mod = loadEtsModule(path.join(here, '..', '..', 'modules/playback-core/src/main/ets/OnlineTtsFlow.ets'));

const {
  ONLINE_DEFAULT_BASE_URL, ONLINE_SPEECH_PATH, ONLINE_MAX_CHUNK_CHARS, ONLINE_PREFETCH_MAX,
  ONLINE_VOICES, ONLINE_STYLES, DEFAULT_ONLINE_TTS_CONFIG,
  normalizeBaseUrl, speechUrl, clampSpeed, clampPitch, clampVolume, clampPrefetch,
  voiceLabel, styleLabel, normalizeOnlineConfig, buildSpeechBody, validateOnlineConfig,
  serializeOnlineConfig, deserializeOnlineConfig, describeOnlineError, isMp3Bytes, onlineCacheKey,
  prefetchTexts, onlineStartWatchdogMs, ONLINE_START_BASE_MS, ONLINE_START_MAX_MS,
  ONLINE_PASSWORD_MAX_CHARS, normalizePassword, buildAuthHeader, buildEndpointAuthHeader,
  hasHeaderBreak, isAuthErrorCode, onlineSummaryText, isEndpointFailureCode,
  clampTimeoutSec, ONLINE_TIMEOUT_DEFAULT_SEC, ONLINE_TIMEOUT_MIN_SEC, ONLINE_TIMEOUT_MAX_SEC,
} = mod;

const { TTSPreloadBuffer } = loadEtsModule(
  path.join(here, '..', '..', 'modules/playback-core/src/main/ets/TTSPreloadBuffer.ets'));

function cfg(over) {
  return { ...DEFAULT_ONLINE_TTS_CONFIG, ...over };
}

describe('online tts url', () => {
  it('url_normalize', 0, () => {
    // 2026-12-07：不再内置任何服务地址，必须用户填写
    expect(ONLINE_DEFAULT_BASE_URL).assertEqual('');
    expect(DEFAULT_ONLINE_TTS_CONFIG.baseUrl).assertEqual('');
    expect(normalizeBaseUrl('')).assertEqual(ONLINE_DEFAULT_BASE_URL);
    expect(normalizeBaseUrl('   ')).assertEqual(ONLINE_DEFAULT_BASE_URL);
    // 只填域名：补 https
    expect(normalizeBaseUrl('tts.example.com')).assertEqual('https://tts.example.com');
    // 尾部斜杠去掉，多个也去
    expect(normalizeBaseUrl('https://tts.example.com//')).assertEqual('https://tts.example.com');
    // 贴了完整接口路径：截回域名
    expect(normalizeBaseUrl('https://tts.example.com/v1/audio/speech')).assertEqual('https://tts.example.com');
    expect(normalizeBaseUrl('tts.example.com/v1/audio/speech/')).assertEqual('https://tts.example.com');
    // 已经是 http 就保留（内网调试用），公网由校验拦
    expect(normalizeBaseUrl('http://192.168.1.9:8787')).assertEqual('http://192.168.1.9:8787');
  });

  it('url_speech', 0, () => {
    expect(speechUrl('')).assertEqual(`${ONLINE_DEFAULT_BASE_URL}${ONLINE_SPEECH_PATH}`);
    expect(speechUrl('tts.example.com')).assertEqual('https://tts.example.com/v1/audio/speech');
    expect(speechUrl('https://tts.example.com/')).assertEqual('https://tts.example.com/v1/audio/speech');
  });
});

describe('online tts params', () => {
  it('params_clamp', 0, () => {
    expect(clampSpeed(0.1)).assertEqual(0.5);
    expect(clampSpeed(9)).assertEqual(2.0);
    expect(clampSpeed(1.25)).assertEqual(1.25);
    expect(clampSpeed(NaN)).assertEqual(1.0);
    expect(clampPitch(-99)).assertEqual(-50);
    expect(clampPitch(99)).assertEqual(50);
    expect(clampPitch(3.6)).assertEqual(4);
    expect(clampVolume(-3)).assertEqual(-1);
    expect(clampVolume(3)).assertEqual(1);
    expect(clampPrefetch(-1)).assertEqual(0);
    expect(clampPrefetch(9)).assertEqual(ONLINE_PREFETCH_MAX);
    // 2026-12-06：1 段窗口短于一次合成，旧配置自动抬到 2 段；NaN 落新默认 3 段。
    expect(clampPrefetch(1)).assertEqual(2);
    expect(clampPrefetch(NaN)).assertEqual(DEFAULT_ONLINE_TTS_CONFIG.prefetch);
  });

  it('tables_complete', 0, () => {
    expect(ONLINE_VOICES.length).assertEqual(21);
    expect(ONLINE_STYLES.length).assertEqual(11);
    expect(ONLINE_MAX_CHUNK_CHARS <= 400).assertTrue();
    // 默认音色/风格必须在表里，否则 UI 选中项会空
    expect(ONLINE_VOICES.some((v) => v.id === DEFAULT_ONLINE_TTS_CONFIG.voice)).assertTrue();
    expect(ONLINE_STYLES.some((s) => s.id === DEFAULT_ONLINE_TTS_CONFIG.style)).assertTrue();
    expect(voiceLabel('zh-CN-YunxiNeural').includes('云希')).assertTrue();
    expect(styleLabel('newscast')).assertEqual('新闻播报');
    // 未知 id 原样返回，避免 UI 显示空白
    expect(voiceLabel('xx-Unknown')).assertEqual('xx-Unknown');
    expect(styleLabel('xx')).assertEqual('xx');
  });

  it('body_shape', 0, () => {
    const body = JSON.parse(buildSpeechBody(cfg({ voice: 'zh-CN-YunxiNeural', speed: 1.25, pitch: -10, style: 'chat', volume: -0.5 }), '你好'));
    expect(body.input).assertEqual('你好');
    expect(body.voice).assertEqual('zh-CN-YunxiNeural');
    expect(body.speed).assertEqual(1.25);
    // Worker 端 parseInt(pitch) / parseFloat(volume)*100，所以这两个要传字符串
    expect(body.pitch).assertEqual('-10');
    expect(body.style).assertEqual('chat');
    expect(body.volume).assertEqual('-0.5');
  });
});

describe('online tts config', () => {
  it('config_validate', 0, () => {
    // 默认配置是关的：在线接口要用户显式打开
    expect(DEFAULT_ONLINE_TTS_CONFIG.enabled).assertFalse();
    expect(validateOnlineConfig(cfg({ enabled: false })).valid).assertFalse();
    const noUrl = validateOnlineConfig(cfg({ enabled: true }));
    expect(noUrl.valid).assertFalse();
    expect(noUrl.reason.includes('请填服务地址')).assertTrue();
    expect(validateOnlineConfig(cfg({ enabled: true, baseUrl: 'https://tts.example.com' })).valid).assertTrue();
    // 公网明文直接拦（2300997），内网/回环放行
    const pub = validateOnlineConfig(cfg({ enabled: true, baseUrl: 'http://tts.example.com' }));
    expect(pub.valid).assertFalse();
    expect(pub.reason.includes('https')).assertTrue();
    expect(validateOnlineConfig(cfg({ enabled: true, baseUrl: 'http://192.168.1.5:8787' })).valid).assertTrue();
    expect(validateOnlineConfig(cfg({ enabled: true, baseUrl: 'http://127.0.0.1:8787' })).valid).assertTrue();
    expect(validateOnlineConfig(cfg({ enabled: true, voice: '' })).valid).assertFalse();
    expect(validateOnlineConfig(cfg({ enabled: true, style: '' })).valid).assertFalse();
  });

  it('config_roundtrip', 0, () => {
    const c = cfg({ enabled: true, baseUrl: 'tts.example.com/', voice: 'zh-CN-YunyeNeural', speed: 1.4, pitch: 6, style: 'lyrical', volume: 0.3, prefetch: 2 });
    const back = deserializeOnlineConfig(serializeOnlineConfig(c));
    expect(back.baseUrl).assertEqual('https://tts.example.com');
    expect(back.voice).assertEqual('zh-CN-YunyeNeural');
    expect(back.speed).assertEqual(1.4);
    expect(back.pitch).assertEqual(6);
    expect(back.style).assertEqual('lyrical');
    expect(back.volume).assertEqual(0.3);
    expect(back.prefetch).assertEqual(2);
  });

  it('config_degrade', 0, () => {
    // 坏 JSON / 空串 → 整份默认
    expect(deserializeOnlineConfig('{oops').voice).assertEqual(DEFAULT_ONLINE_TTS_CONFIG.voice);
    expect(deserializeOnlineConfig('').baseUrl).assertEqual(DEFAULT_ONLINE_TTS_CONFIG.baseUrl);
    // 旧存档缺字段 → 补默认；越界 → 夹回
    const old = deserializeOnlineConfig(JSON.stringify({ enabled: true, voice: 'zh-CN-YunjianNeural', speed: 99 }));
    expect(old.voice).assertEqual('zh-CN-YunjianNeural');
    expect(old.speed).assertEqual(2.0);
    expect(old.prefetch).assertEqual(DEFAULT_ONLINE_TTS_CONFIG.prefetch);
    expect(old.baseUrl).assertEqual(DEFAULT_ONLINE_TTS_CONFIG.baseUrl);
  });

  it('config_normalize_nested', 0, () => {
    const n = normalizeOnlineConfig(cfg({ baseUrl: ' tts.example.com/v1/audio/speech ', voice: '  ', style: '', pitch: 120 }));
    expect(n.baseUrl).assertEqual('https://tts.example.com');
    expect(n.voice).assertEqual(DEFAULT_ONLINE_TTS_CONFIG.voice);
    expect(n.style).assertEqual(DEFAULT_ONLINE_TTS_CONFIG.style);
    expect(n.pitch).assertEqual(50);
  });
});

describe('online tts diagnostics', () => {
  it('error_describe', 0, () => {
    expect(describeOnlineError(2300007).includes('连不上')).assertTrue();
    expect(describeOnlineError(2300997).includes('https')).assertTrue();
    expect(describeOnlineError(2300028).includes('超时')).assertTrue();
    expect(describeOnlineError(404).includes('/v1/audio/speech')).assertTrue();
    expect(describeOnlineError(429).includes('频繁')).assertTrue();
    expect(describeOnlineError(503).includes('服务端')).assertTrue();
    expect(describeOnlineError(418).includes('418')).assertTrue();
  });

  it('mp3_sniff', 0, () => {
    const id3 = new Uint8Array([0x49, 0x44, 0x33, 4]).buffer;
    expect(isMp3Bytes(id3)).assertTrue();
    const frame = new Uint8Array([0xFF, 0xFB, 0x90, 0x00]).buffer;
    expect(isMp3Bytes(frame)).assertTrue();
    // Worker 报错时回 JSON 文本，不能当音频播
    const json = new Uint8Array([0x7B, 0x22, 0x65, 0x72]).buffer; // {"er
    expect(isMp3Bytes(json)).assertFalse();
    expect(isMp3Bytes(new Uint8Array([0xFF]).buffer)).assertFalse();
  });

  it('cache_key_sensitive', 0, () => {
    const base = cfg({});
    const k1 = onlineCacheKey(base, '同一段');
    expect(onlineCacheKey(base, '同一段')).assertEqual(k1);
    // 任何影响音频的参数变化都要换 key，否则会播到旧音色
    expect(onlineCacheKey(cfg({ voice: 'zh-CN-YunxiNeural' }), '同一段') !== k1).assertTrue();
    expect(onlineCacheKey(cfg({ speed: 1.5 }), '同一段') !== k1).assertTrue();
    expect(onlineCacheKey(cfg({ style: 'chat' }), '同一段') !== k1).assertTrue();
    expect(onlineCacheKey(cfg({ pitch: 5 }), '同一段') !== k1).assertTrue();
    expect(onlineCacheKey(cfg({ volume: -0.2 }), '同一段') !== k1).assertTrue();
    expect(onlineCacheKey(base, '另一段') !== k1).assertTrue();
  });
});

describe('online tts player contract', () => {
  const src = fs.readFileSync(
    path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets'), 'utf8');

  it('player_prepares_on_initialized', 0, () => {
    // 设完 fdSrc 只到 initialized 态，必须显式 prepare() 才走 prepared；
    // 漏掉的表现是「http 200、有字节、永远不出声」→ 20s 起播看门狗超时放弃（真机 2026-12-03）。
    const at = src.indexOf("state === 'initialized'");
    expect(at > 0).assertTrue();
    expect(src.includes('player.prepare()')).assertTrue();
    expect(src.indexOf('player.prepare()') > at).assertTrue();
  });

  it('player_stop_release_swallow_rejection', 0, () => {
    // stop()/release() 返回 Promise：状态不合法（例如停在 initialized）会 reject，
    // try/catch 接不住会变成 unhandledRejection。
    expect(/p\.stop\(\)\s*\.catch/.test(src)).assertTrue();
    expect(/release\(\)\.catch/.test(src)).assertTrue();
  });
});

describe('online prefetch queue', () => {
  it('prefetch_stays_in_page', 0, () => {
    const chunks = ['a', 'b', 'c', 'd'];
    expect(prefetchTexts(chunks, 0, 2, []).join('|')).assertEqual('b|c');
    expect(prefetchTexts(chunks, 1, 3, []).join('|')).assertEqual('c|d');
    // 页末：没有下一页时只能取到本页剩余段
    expect(prefetchTexts(chunks, 3, 2, []).join('|')).assertEqual('');
  });

  it('prefetch_spills_to_next_page', 0, () => {
    // 这是「翻页不静默」的关键：本页最后一段播的时候，下一页首段已经在队列里
    expect(prefetchTexts(['a', 'b'], 0, 2, ['x', 'y', 'z']).join('|')).assertEqual('b|x');
    expect(prefetchTexts(['a', 'b'], 1, 3, ['x', 'y']).join('|')).assertEqual('x|y');
    // 深度不够时只取到深度为止，不越界
    expect(prefetchTexts(['a', 'b'], 1, 1, ['x']).join('|')).assertEqual('x');
  });

  it('prefetch_depth_zero_and_blanks', 0, () => {
    expect(prefetchTexts(['a', 'b'], 0, 0, ['x']).length).assertEqual(0);
    expect(prefetchTexts([], 0, 2, []).length).assertEqual(0);
    // 空段不占预取额度（防御性：切段本身不产空段）
    expect(prefetchTexts(['a', '', 'b'], 0, 2, []).join('|')).assertEqual('b');
  });

  it('prefetch_default_depth', 0, () => {
    expect(ONLINE_PREFETCH_MAX).assertEqual(3);
    expect(DEFAULT_ONLINE_TTS_CONFIG.prefetch).assertEqual(3);
    expect(clampPrefetch(9)).assertEqual(3);
    expect(clampPrefetch(-2)).assertEqual(0);
  });

  it('preload_peek_does_not_consume', 0, () => {
    const buf = new TTSPreloadBuffer();
    buf.load('第一段\n第二段\n第三段', '3:7', 4);
    // peek 只读：下一页首段可以被预取，但翻页时仍要整批交给下一页朗读
    expect(buf.peek(2).length).assertEqual(2);
    expect(buf.size()).assertEqual(3);
    const taken = buf.take('3:7');
    expect(taken.status).assertEqual('ok');
    expect(taken.chunks.length).assertEqual(3);
    expect(buf.peek(2).length).assertEqual(0);
  });

  it('preload_peek_token_mismatch_still_clears', 0, () => {
    const buf = new TTSPreloadBuffer();
    buf.load('甲\n乙', '1:2', 4);
    expect(buf.peek(1).join('')).assertEqual('甲');
    const taken = buf.take('9:9');
    expect(taken.status).assertEqual('mismatch');
    expect(buf.size()).assertEqual(0);
  });
});

describe('online tts seamless handoff', () => {
  const src = fs.readFileSync(
    path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets'), 'utf8');
  const stopBody = src.slice(src.indexOf('  stop(): void {'), src.indexOf('  /** 主动清空预取缓存'));

  it('speak_takes_primed_player_before_fetch', 0, () => {
    // 翻页/换段那一下的停顿来自「写文件 + createAVPlayer + prepare」，光缓存命中省不掉；
    // 预备播放器已 prepared 时必须直接接管，而不是再走 play() 重建一遍。
    expect(src.includes('pend !== null && pend.key === key')).assertTrue();
    const take = src.indexOf('this.player = pend.player');
    const miss = src.indexOf('[speak] cache miss');
    expect(take > 0).assertTrue();
    expect(take < miss).assertTrue();
  });

  it('stop_preserves_primed_player', 0, () => {
    // 宿主翻页前会先 online.stop() 再 speak：stop 只能停当前段，
    // 把预备播放器一起释放掉，预载就白做了（这正是「翻页还是顿一下」的坑）。
    expect(stopBody.length > 0).assertTrue();
    expect(stopBody.includes('releasePending')).assertFalse();
    expect(stopBody.includes('stopPlayback')).assertTrue();
  });

  it('prime_one_segment_only', 0, () => {
    // 只预备一段：多段要多个解码器，同一时刻只播一段，收益为 0。
    const at = src.indexOf('private primeNext(');
    const body = src.slice(at, src.indexOf('private async buildPending'));
    expect(body.includes('following[0]')).assertTrue();
    expect(body.includes('following[1]')).assertFalse();
  });

  it('write_path_has_no_fsync', 0, () => {
    // mp3 是可重取的缓存，fsyncSync 只是把几十毫秒的主线程阻塞加到翻页瞬间上。
    expect(src.includes('fileIo.fsyncSync(')).assertFalse();
  });
});

describe('chunking consistency (speak vs preload)', () => {
  const chunker = loadEtsModule(
    path.join(here, '..', '..', 'modules/playback-core/src/main/ets/TTSChunker.ets'));
  const { splitTextIntoChunks, mergeMinForText } = chunker;
  const tunables = loadEtsModule(
    path.join(here, '..', '..', 'modules/playback-core/src/main/ets/AudioTunables.ets'));
  const { MIN_CHUNK_CHARS, MIN_MERGE_TEXT_CHARS } = tunables;
  const body = '这是一句对白。\n又一句对白。\n' + '长'.repeat(420) + '\n收尾。';

  it('merge_threshold_matches_speak', 0, () => {
    // 章节级文本（>300 字）才合并短段；小文本逐段切，保持旧契约
    expect(body.length >= MIN_MERGE_TEXT_CHARS).assertTrue();
    expect(mergeMinForText(body)).assertEqual(MIN_CHUNK_CHARS);
    expect(mergeMinForText('短文本')).assertEqual(0);
  });

  it('preload_queue_must_pass_same_threshold', 0, () => {
    // 传了阈值：预读队列的 chunks 与 speak 完全一致（缓存键才对得上）
    const want = splitTextIntoChunks(body, 200, mergeMinForText(body)).chunks;
    const buf = new TTSPreloadBuffer();
    buf.load(body, '3:4', 200, mergeMinForText(body));
    expect(buf.peek(999).join('|')).assertEqual(want.join('|'));

    // 不传（旧的逐段切）：首段文本就不同 —— 预热按合并切、播放按逐段切，必然 miss
    const legacy = new TTSPreloadBuffer();
    legacy.load(body, '3:4', 200);
    expect(legacy.peek(1)[0] === want[0]).assertFalse();
  });

  it('chunks_never_repeat_text', 0, () => {
    // 超长段落被硬切时既不能重叠也不能重复（重复就是「一段播两遍」）
    const long = '汉'.repeat(900);
    const r = splitTextIntoChunks('标题\n' + long + '\n尾巴', 200, 60);
    const joined = r.chunks.join('').replace(/\n/g, '');
    expect(joined).assertEqual('标题' + long + '尾巴');
  });
});

describe('chunk advance notifies reader', () => {
  const mgr = fs.readFileSync(
    path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/TTSManager.ets'), 'utf8');
  const body = mgr.slice(mgr.indexOf('onChunkComplete(): void {'), mgr.indexOf('private createListener'));

  it('advance_emits_state_before_next_speak', 0, () => {
    // 阅读页的高亮换算与「页末预读」都挂在 onStateChange 上；
    // 段推进不 notify 的话，预读只在页首触发一次（且要求本页 ≤2 段）→ 翻页永远 cache miss。
    const notify = body.indexOf('this.notifyState();');
    const next = body.indexOf('this.speakTargetChunk();');
    expect(notify > 0).assertTrue();
    expect(next > 0).assertTrue();
    expect(notify < next).assertTrue();
  });
});


describe('online start watchdog scales with unit length', () => {
  it('watchdog_grows_with_chars_and_caps', 0, () => {
    // 取消切段后一次请求可能是一整段：固定 20s 会把正常但较慢的长段合成误判成哑死 → 重试 → 重复请求。
    expect(onlineStartWatchdogMs(0)).assertEqual(ONLINE_START_BASE_MS);
    expect(onlineStartWatchdogMs(200) > ONLINE_START_BASE_MS).assertTrue();
    expect(onlineStartWatchdogMs(1200) > onlineStartWatchdogMs(200)).assertTrue();
    expect(onlineStartWatchdogMs(100000)).assertEqual(ONLINE_START_MAX_MS);
  });
});

describe('online tts stall fixes (app_20261206.log)', () => {
  const engine = fs.readFileSync(
    path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets'), 'utf8');
  const recovery = fs.readFileSync(
    path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/TtsRecovery.ets'), 'utf8');
  const manager = fs.readFileSync(
    path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/TTSManager.ets'), 'utf8');
  const read = (rel) => fs.readFileSync(path.join(here, '..', '..', rel), 'utf8');

  it('prefetch_capped_and_current_jumps_queue', () => {
    // 3 个并发曾把服务端打到 2300056/2300028；总并发 2，其中预取只占 1 个槽，
    // 当前段永远能立刻发出去（warmMany 先入队，speak 的 fetch 用 unshift 插队）。
    expect(engine.includes('const MAX_INFLIGHT = 2')).assertTrue();
    expect(engine.includes('const MAX_PREFETCH_INFLIGHT = 1')).assertTrue();
    expect(engine.includes('this.queue.unshift(task)')).assertTrue();
    const pump = engine.slice(engine.indexOf('private pumpQueue()'), engine.indexOf('private runTask('));
    expect(pump.includes('!next.notifyError && this.activeCount >= MAX_PREFETCH_INFLIGHT')).assertTrue();
  });

  it('failed_synthesis_reports_error_after_inflight_cleanup', () => {
    // 通路类失败直接交给等网；服务端明确回错才 350ms 原地再试一次。
    // 上报必须等 inflight 清掉，否则宿主立刻重读会复用已失败的 Promise。
    const retry = engine.slice(engine.indexOf('private async requestWithRetry'), engine.indexOf('private delay('));
    expect(retry.includes('isNetworkErrorCode(r.code)')).assertTrue();
    // 通路类失败在进入原地重试分支之前就 return，不能白等 350ms 再打同一条死路。
    expect(retry.indexOf('isNetworkErrorCode(r.code)') < retry.indexOf('await this.delay(RETRY_DELAY_MS)')).assertTrue();
    expect(retry.includes('await this.requestOnce(task)')).assertTrue();
    expect(retry.includes('r = await this.requestOnce(task)')).assertTrue();
    const run = engine.slice(engine.indexOf('private runTask('), engine.indexOf('isFetching(reqId'));
    const cleared = run.indexOf('this.inflight.delete(task.key)');
    const reported = run.indexOf('this.host.onError(');
    expect(cleared >= 0 && reported > cleared).assertTrue();
    expect(run.includes('this.inflightTasks.delete(task.key)')).assertTrue();
  });

  it('current_segment_upgrades_borrowed_prefetch_request', () => {
    // 当前段常复用上一段预取发起的请求：必须把 notifyError 升级，否则超时只会静默。
    const fetch = engine.slice(engine.indexOf('private fetch('), engine.indexOf('private pumpQueue()'));
    expect(fetch.includes('existing.notifyError = true')).assertTrue();
    expect(fetch.includes('existing.reqId = this.reqId')).assertTrue();
    expect(fetch.includes('this.inflightTasks.set(key, task)')).assertTrue();
  });

  it('watchdog_defers_to_inflight_http', () => {
    // HTTP 有两次尝试（含 350ms 重试），在途时看门狗只能顺延，且不消耗「只重建一次」的预算。
    // 2026-12-09：顺延逻辑移进看门狗（getStartExtensionMs），否则切网时 4 秒就判哑死并彻底停读。
    const watchdog = read('modules/playback-adapter/src/main/ets/TTSWatchdog.ets');
    const before = watchdog.slice(watchdog.indexOf('private onStartFired'), watchdog.indexOf('this.rebuildCount >= 1'));
    expect(before.includes('const extend: number = this.startExtensionMs();')).assertTrue();
    expect(before.includes('this.armStart(extend)')).assertTrue();
    expect(watchdog.indexOf('this.startExtensionMs()') < watchdog.indexOf('this.rebuildCount >= 1')).assertTrue();
    expect(manager.includes('this.online.startExtensionMs(this.requestId')).assertTrue();
    expect(read('modules/playback-adapter/src/main/ets/TtsOnlineBridge.ets').includes('onlineStartWatchdogMs(chars)')).assertTrue();
  });

  it('foreground_rereads_speaking_without_audio', () => {
    // 后台网络挂住 → watchdog 已撤 → 回前台时 state 仍是 SPEAKING。
    // 只看状态就跳过恢复 = 永久静默；markChunk 后 markStart 前 elapsedMs() 为 -1。
    expect(recovery.includes('TtsState.SPEAKING && !this.host.isAwaitingStart()')).assertTrue();
    expect(manager.includes('isAwaitingStart(): boolean { return this.watchdog.elapsedMs() < 0; }')).assertTrue();
  });
});

describe('cancel then retry must really re-send (app_20261210.log)', () => {
  // 真机 14:43:19：等网编排「先掐在途、紧接着重发同一段」，重发却命中了 inflight 去重，
  // 借到 0.3 秒前被自己掐死的那个请求，2.8 秒后继承 2300007(cancelled=true) → 又一轮重试。
  // 表现就是「网络回来了、点继续还是没声音」。
  const engine = fs.readFileSync(
    path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets'), 'utf8');

  it('cancel_invalidates_the_task_it_kills', () => {
    const body = engine.slice(engine.indexOf('cancelInflight(reason: string): void {'),
      engine.indexOf('private async play('));
    expect(body.includes('this.invalidate(slot.task)')).assertTrue();
    // 先作废再 destroy：顺序反了会留一条「已 destroy 但还能被借到」的任务
    expect(body.indexOf('this.invalidate(slot.task)') < body.indexOf('slot.req.destroy()')).assertTrue();
  });

  it('fetch_never_borrows_a_dead_request', () => {
    const fetch = engine.slice(engine.indexOf('private fetch('), engine.indexOf('private invalidate('));
    expect(fetch.includes('!existing.dead')).assertTrue();
    // 作废的条目要从 inflight 里摘掉，否则同键重发会一直借到它
    expect(fetch.includes('this.inflight.delete(key)')).assertTrue();
    expect(fetch.includes('this.inflightTasks.delete(key)')).assertTrue();
  });

  it('late_result_of_killed_request_does_not_evict_the_retry', () => {
    // 旧请求迟到结算时，同键可能已经是新请求：不认身份地 delete 会把新请求的条目删掉，
    // 而新请求自己那次「先清 inflight 再上报」也救不回来。
    const run = engine.slice(engine.indexOf('private runTask('), engine.indexOf('isFetching(reqId'));
    expect(run.includes('this.inflightTasks.get(task.key) === task')).assertTrue();
    expect(run.includes('const superseded')).assertTrue();
    expect(run.includes('&& !superseded')).assertTrue();
  });

  it('current_segment_can_take_a_slot_from_prefetch', () => {
    // 槽位被预取/上一代请求占满时，当前段只能排队等它超时（30 秒）——「点播放没声」的另一半原因。
    const pump = engine.slice(engine.indexOf('private pumpQueue()'), engine.indexOf('private preemptOne()'));
    expect(pump.includes('this.preemptOne()')).assertTrue();
    const preempt = engine.slice(engine.indexOf('private preemptOne()'), engine.indexOf('private runTask('));
    expect(preempt.includes('!t.notifyError')).assertTrue();   // 先踢预取
    expect(preempt.includes('t.gen !== this.generation')).assertTrue(); // 再踢上一代
  });

  it('pause_drops_queued_prefetch_only', () => {
    // 暂停时还没发出去的预取属于上一段，留着会在续读后抢唯一的预取槽；当前段的任务留着复用。
    const body = engine.slice(engine.indexOf('private dropQueuedPrefetch(): void {'),
      engine.indexOf('private fetch('));
    expect(body.includes('if (task.notifyError) { keep.push(task); continue; }')).assertTrue();
    const reset = engine.slice(engine.indexOf('resetPlaybackState(): void {'),
      engine.indexOf('private dropQueue()'));
    expect(reset.includes('this.dropQueuedPrefetch()')).assertTrue();
  });
});

describe('resume keeps synthesized audio (app_20261209.log)', () => {
  // 真机 17:54~17:57：停久后继续，读 4 段就停；每次暂停/切后台/回前台都做「全量重置」，
  // 旧实现连引擎带缓存一起销毁 → 同一页 3 段各重下一次（日志里同文本连发两遍），
  // 服务端本来就慢（单段 10~20 秒），并发一多直接 2300028，于是「读一小会就停、点播放也没声」。
  const engine = fs.readFileSync(
    path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets'), 'utf8');
  const bridge = fs.readFileSync(
    path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/TtsOnlineBridge.ets'), 'utf8');
  const manager = fs.readFileSync(
    path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/TTSManager.ets'), 'utf8');

  it('reset_playback_state_keeps_cache_and_inflight', () => {
    const body = engine.slice(engine.indexOf('resetPlaybackState(): void {'),
      engine.indexOf('private dropQueue()'));
    expect(body.includes('this.stop()')).assertTrue();
    expect(body.includes('this.releasePending()')).assertTrue();
    // 清缓存会把整页预取成果扔掉，也丢掉在途请求的去重能力——续读必须保留它们。
    expect(body.includes('clearCache')).assertFalse();
    expect(body.includes('cancelInflight')).assertFalse();
  });

  it('resume_reset_reuses_online_engine', () => {
    const reset = bridge.slice(bridge.indexOf('  resetForResume(): boolean {'),
      bridge.indexOf('  dispose(): void {'));
    expect(reset.includes('this.engine.resetPlaybackState()')).assertTrue();
    // load() 已有引擎就复用，否则 init() 又会 rebuild 一次，等于没省。
    const load = bridge.slice(bridge.indexOf('  load(): boolean {'), bridge.indexOf('  private readConfig()'));
    expect(load.indexOf('if (this.engine !== null)') < load.indexOf('this.build()')).assertTrue();
    expect(load.includes('this.engine.setConfig(this.cfg)')).assertTrue();
    // 编排层在线分支必须先走保留缓存的路径，别直接 dispose。
    const re = manager.slice(manager.indexOf('  async recreateEngine(): Promise<void> {'),
      manager.indexOf('  /** 停+（可选）读的统一入口'));
    expect(re.indexOf('this.online.resetForResume()') < re.indexOf('this.online.dispose()')).assertTrue();
  });

  it('dispose_cancels_inflight_before_dropping_engine', () => {
    // 引擎对象被丢掉后，旧在途请求没人掐，会占着连接跑满 30 秒读超时，后续请求跟着排队超时。
    // 取 dispose 起手 600 字的窗口即可（按 '\n}\n' 找结尾在 LF/CRLF 混合时切不准）。
    const from = bridge.indexOf('  dispose(): void {');
    expect(from >= 0).assertTrue();
    const dispose = bridge.slice(from, from + 600);
    const cancel = dispose.indexOf("this.engine.cancelInflight('dispose')");
    expect(cancel >= 0).assertTrue();
    expect(cancel < dispose.indexOf('this.engine = null')).assertTrue();
  });
});

// 服务端 2026-12-14 加了 ACCESS_PASSWORD（tts-voice-magic v2.1.0）：App 用 OpenAI 兼容的
// `Authorization: Bearer` 带密码；空密码不设头，旧部署行为完全不变。
describe('online access password (OpenAI-compatible bearer)', () => {
  const engineSrc = fs.readFileSync(
    path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets'), 'utf8');

  it('default_is_empty_so_old_deployments_unchanged', 0, () => {
    expect('').assertEqual(DEFAULT_ONLINE_TTS_CONFIG.password);
    expect('').assertEqual(DEFAULT_ONLINE_TTS_CONFIG.backupPassword);
    expect('').assertEqual(buildAuthHeader(DEFAULT_ONLINE_TTS_CONFIG));
    expect('').assertEqual(buildEndpointAuthHeader(DEFAULT_ONLINE_TTS_CONFIG, true));
    expect(true).assertEqual(validateOnlineConfig(cfg({ enabled: true, baseUrl: 'https://tts.example.com' })).valid);
  });

  it('normalize_trims_only_outer_space', 0, () => {
    expect('').assertEqual(normalizePassword(''));
    expect('').assertEqual(normalizePassword('   '));
    expect('s3cret').assertEqual(normalizePassword('  s3cret  '));
    expect('s3 cret').assertEqual(normalizePassword('s3 cret'));
    const n = normalizeOnlineConfig(cfg({ password: '  abc  ' }));
    expect('abc').assertEqual(n.password);
  });

  it('auth_header_is_bearer_per_endpoint', 0, () => {
    const c = cfg({ password: 'abc', backupPassword: ' backup-secret ' });
    expect('Bearer abc').assertEqual(buildAuthHeader(c));
    expect('Bearer backup-secret').assertEqual(buildEndpointAuthHeader(c, true));
    // 首尾空白先归一，避免「看起来一样却 401」
    expect('Bearer abc').assertEqual(buildAuthHeader(cfg({ password: '  abc  ' })));
    // 切到备用后只认备用密码；显式留空表示这台服务不校验，不能误用主密码发过去
    expect('').assertEqual(buildEndpointAuthHeader(cfg({ password: 'main', backupPassword: '' }), true));
    // 老配置（字段缺失）反序列化后继承主密码，升级切备用不至于突然 401
    const legacy = deserializeOnlineConfig('{"enabled":true,"baseUrl":"https://tts.example.com","password":"main"}');
    expect('Bearer main').assertEqual(buildEndpointAuthHeader(legacy, true));
    expect('Bearer only-backup').assertEqual(
      buildEndpointAuthHeader(cfg({ password: '', backupPassword: 'only-backup' }), true));
  });

  it('password_survives_serialize_roundtrip_and_old_json', 0, () => {
    const c = normalizeOnlineConfig(cfg({
      enabled: true, baseUrl: 'https://tts.example.com', password: 'p@ss', backupPassword: 'b@ck',
    }));
    const back = deserializeOnlineConfig(serializeOnlineConfig(c));
    expect('p@ss').assertEqual(back.password);
    expect('b@ck').assertEqual(back.backupPassword);
    // 老版本存在本机的配置没有这个字段：主密码落空串，不能抛错/变成 undefined
    const legacy = deserializeOnlineConfig('{"enabled":true,"baseUrl":"https://tts.example.com","voice":"zh-CN-XiaoxiaoNeural"}');
    expect('').assertEqual(legacy.password);
    expect('').assertEqual(legacy.backupPassword);
    // 升级前只存了主密码：切备用必须沿用，否则老用户一 failover 就 401
    const v322 = deserializeOnlineConfig('{"enabled":true,"baseUrl":"https://tts.example.com","password":"only-key"}');
    expect('only-key').assertEqual(v322.backupPassword);
    // 显式写空串表示「备用不校验」，不能被上面的继承逻辑覆盖
    const explicit = deserializeOnlineConfig('{"enabled":true,"baseUrl":"https://tts.example.com","password":"only-key","backupPassword":""}');
    expect('').assertEqual(explicit.backupPassword);
  });

  it('validate_rejects_header_breaks_and_overlong', 0, () => {
    expect(true).assertEqual(hasHeaderBreak('a\nb'));
    expect(true).assertEqual(hasHeaderBreak('a\tb'));
    expect(false).assertEqual(hasHeaderBreak('a b'));
    const r = validateOnlineConfig(cfg({ enabled: true, baseUrl: 'https://tts.example.com', password: 'a\r\nX: y' }));
    expect(false).assertEqual(r.valid);
    expect(r.reason.indexOf('换行') >= 0).assertTrue();
    const long = validateOnlineConfig(cfg({
      enabled: true, baseUrl: 'https://tts.example.com', password: 'x'.repeat(ONLINE_PASSWORD_MAX_CHARS + 1),
    }));
    expect(false).assertEqual(long.valid);
    // 备用密码同样要拦，不能让它把请求头拼坏
    const badBackup = validateOnlineConfig(cfg({
      enabled: true, baseUrl: 'https://tts.example.com', password: 'ok', backupPassword: 'a\r\nX: y',
    }));
    expect(false).assertEqual(badBackup.valid);
    expect(badBackup.reason.indexOf('备用') >= 0).assertTrue();
    const longBackup = validateOnlineConfig(cfg({
      enabled: true, baseUrl: 'https://tts.example.com', backupPassword: 'x'.repeat(ONLINE_PASSWORD_MAX_CHARS + 1),
    }));
    expect(false).assertEqual(longBackup.valid);
  });

  it('auth_error_is_not_endpoint_failure_and_not_network', 0, () => {
    expect(true).assertEqual(isAuthErrorCode(401));
    expect(true).assertEqual(isAuthErrorCode(403));
    expect(false).assertEqual(isAuthErrorCode(404));
    expect(false).assertEqual(isAuthErrorCode(503));
    expect(false).assertEqual(isAuthErrorCode(2300007));
    // 密码错不能记成「这个地址不可用」，否则会切到备用地址继续 401
    expect(false).assertEqual(isEndpointFailureCode(401));
    expect(describeOnlineError(401).indexOf('密码') >= 0).assertTrue();
  });

  it('setting_page_keeps_every_config_state', 0, () => {
    // 加字段时最容易犯的错：改 @State 块时顺手删掉一行（2026-12-14 真机编译才报 voice 不存在）。
    // 页面状态与 OnlineTtsConfig 字段必须一一对应，缺一个就是「保存后参数丢失」或编译失败。
    const pageSrc = fs.readFileSync(
      path.join(here, '..', '..', 'entry/src/main/ets/pages/OnlineTtsSettingPage.ets'), 'utf8');
    for (const f of ['enabled', 'baseUrl', 'backupUrl', 'password', 'backupPassword', 'voice', 'speed', 'pitch', 'style', 'volume', 'prefetch']) {
      expect(pageSrc.includes(` ${f}: `)).assertTrue();
    }
    for (const f of ['password', 'backupPassword']) {
      expect(pageSrc.includes(`${f}: this.${f}`)).assertTrue();
      expect(pageSrc.includes(`this.${f} = c.${f}`)).assertTrue();
      expect(pageSrc.includes(`this.${f} = cfg.${f}`)).assertTrue();
    }
  });

  it('engine_picks_auth_by_active_endpoint', 0, () => {
    // 必须按 useBackup 取对应密码：写死 buildAuthHeader(cfg) 会让备用端点永远发主密码。
    expect(engineSrc.includes('buildEndpointAuthHeader(cfg, useBackup)')).assertTrue();
    expect(false).assertEqual(engineSrc.includes('buildAuthHeader(cfg)'));
    const bridgeSrc = fs.readFileSync(
      path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/TtsOnlineBridge.ets'), 'utf8');
    const panelSrc = fs.readFileSync(
      path.join(here, '..', '..', 'entry/src/main/ets/pages/components/OnlineVoicePanel.ets'), 'utf8');
    expect(bridgeSrc.includes('backupPassword: this.cfg.backupPassword')).assertTrue();
    expect(panelSrc.includes('backupPassword: this.cfg.backupPassword')).assertTrue();
  });

  it('password_never_leaks_into_summary_or_log_fields', 0, () => {
    // 摘要显示在阅读页控件上，绝不能带出密码
    const c = normalizeOnlineConfig(cfg({ password: 'topsecret', backupPassword: 'backupsecret' }));
    expect(onlineSummaryText(c).indexOf('topsecret')).assertEqual(-1);
    expect(onlineSummaryText(c).indexOf('backupsecret')).assertEqual(-1);
    expect(serializeOnlineConfig(c).indexOf('backupsecret') >= 0).assertTrue(); // 偏好文件里要能存住，但界面/日志不显示
    // 日志只写 auth=on/off
    expect(engineSrc.includes("auth=${auth.length > 0 ? 'on' : 'off'}")).assertTrue();
    // 密码只能进请求头，不能拼进 URL（URL 会进日志、缓存、代理记录）
    expect(engineSrc.includes("?token=")).assertFalse();
    expect(engineSrc.includes("header['Authorization'] = auth")).assertTrue();
    expect(engineSrc.includes('isAuthErrorCode(r.code)')).assertTrue();
  });
});

// 请求超时原先写死：连接 10 秒、读 30 秒。用户要「十秒就算超时」，并且能自己调。
// 现在合并成一个 timeoutSec（默认 10，3~120），连接与读取共用，到点即判超时。
describe('online request timeout (user configurable)', () => {
  const engineSrc = fs.readFileSync(
    path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets'), 'utf8');
  const pageSrc = fs.readFileSync(
    path.join(here, '..', '..', 'entry/src/main/ets/pages/OnlineTtsSettingPage.ets'), 'utf8');

  it('defaults_to_ten_seconds_and_clamps', 0, () => {
    expect(10).assertEqual(ONLINE_TIMEOUT_DEFAULT_SEC);
    expect(10).assertEqual(DEFAULT_ONLINE_TTS_CONFIG.timeoutSec);
    expect(10).assertEqual(clampTimeoutSec(10));
    expect(ONLINE_TIMEOUT_MIN_SEC).assertEqual(clampTimeoutSec(1));
    expect(ONLINE_TIMEOUT_MAX_SEC).assertEqual(clampTimeoutSec(999));
    expect(30).assertEqual(clampTimeoutSec(30.4));
    expect(ONLINE_TIMEOUT_DEFAULT_SEC).assertEqual(clampTimeoutSec(NaN));
  });

  it('normalize_deserialize_and_legacy_default', 0, () => {
    expect(25).assertEqual(normalizeOnlineConfig(cfg({ timeoutSec: 25 })).timeoutSec);
    expect(3).assertEqual(normalizeOnlineConfig(cfg({ timeoutSec: -5 })).timeoutSec);
    const c = normalizeOnlineConfig(cfg({ timeoutSec: 15 }));
    expect(15).assertEqual(deserializeOnlineConfig(serializeOnlineConfig(c)).timeoutSec);
    // 升级前的配置没有这个字段：落 10 秒，不能变成 NaN/undefined 让 http 模块直接报错
    const legacy = deserializeOnlineConfig('{"enabled":true,"baseUrl":"https://tts.example.com","prefetch":3}');
    expect(ONLINE_TIMEOUT_DEFAULT_SEC).assertEqual(legacy.timeoutSec);
  });

  it('engine_uses_configured_timeout_for_connect_and_read', 0, () => {
    // 两个写死的常量必须删掉，否则用户怎么调都不生效
    expect(false).assertEqual(engineSrc.includes('const CONNECT_TIMEOUT_MS'));
    expect(false).assertEqual(engineSrc.includes('const READ_TIMEOUT_MS'));
    expect(engineSrc.includes('cfg.timeoutSec * 1000')).assertTrue();
    expect(engineSrc.includes('connectTimeout: timeoutMs')).assertTrue();
    expect(engineSrc.includes('readTimeout: timeoutMs')).assertTrue();
    // 设置页要能改并保存；面板/语速同步不能把值弄丢
    expect(pageSrc.includes('@State timeoutSec: number')).assertTrue();
    expect(pageSrc.includes('timeoutSec: this.timeoutSec')).assertTrue();
    expect(pageSrc.includes('this.timeoutSec = c.timeoutSec')).assertTrue();
    expect(pageSrc.includes('this.timeoutSec = cfg.timeoutSec')).assertTrue();
    const bridgeSrc = fs.readFileSync(
      path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/TtsOnlineBridge.ets'), 'utf8');
    const panelSrc = fs.readFileSync(
      path.join(here, '..', '..', 'entry/src/main/ets/pages/components/OnlineVoicePanel.ets'), 'utf8');
    expect(bridgeSrc.includes('timeoutSec: this.cfg.timeoutSec')).assertTrue();
    expect(panelSrc.includes('timeoutSec: this.cfg.timeoutSec')).assertTrue();
  });
});
