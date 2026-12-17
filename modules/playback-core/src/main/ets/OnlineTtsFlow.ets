/**
 * OnlineTtsFlow.ets — 在线语音（tts.example.com / VoiceCraft）纯逻辑
 *
 * 对接的是 wangwangit/tts 这个 Cloudflare Worker：兼容 OpenAI TTS 形状的
 * `POST /v1/audio/speech`，请求体 `{ input, voice, speed, pitch, style, volume }`，
 * 返回 `audio/mpeg`（24kHz / 48kbps 单声道 MP3，服务端硬编码，不接受格式参数）。
 *
 * 因为只有 mp3、没有流式，段间衔接靠「预取下一段」：当前段在播时就把下一段请求发出去，
 * 播完直接切，间隔从「一次往返 + 下载」压到接近 0。
 *
 * 本文件不依赖任何 ohos API，表与函数都可被 node UT 直接加载。
 */

/** 无默认地址：在线语音必须用户自己在设置页填服务地址（2026-12-07）。 */
export const ONLINE_DEFAULT_BASE_URL: string = '';
/** Worker 里 TTS 的固定路径（见 index.js 的路由判断）。 */
export const ONLINE_SPEECH_PATH: string = '/v1/audio/speech';
export const ONLINE_DEFAULT_VOICE: string = 'zh-CN-XiaoxiaoNeural';
export const ONLINE_DEFAULT_STYLE: string = 'general';
/**
 * 在线模式单段上限（字）。**仅用于遗留的整页切段路径**；
 * 阅读主路径已改为「一个自然段 = 一次请求」，见 SpeechUnits.ets。
 */
export const ONLINE_MAX_CHUNK_CHARS: number = 200;
/** 起播看门狗基数：一次请求的第一块字节要等排队 + 首块合成。 */
export const ONLINE_START_BASE_MS: number = 20000;
/** 每字追加预算：取消切段后单次请求最长可达一整段，合成时间随字数线性增长。 */
export const ONLINE_START_PER_CHAR_MS: number = 20;
/** 起播看门狗上限，防止异常长段落把判定拖到天荒地老。 */
export const ONLINE_START_MAX_MS: number = 90000;
/** 请求超时（秒）：连接与读取共用这个值；到点就算这次请求超时。 */
export const ONLINE_TIMEOUT_DEFAULT_SEC: number = 10;
export const ONLINE_TIMEOUT_MIN_SEC: number = 3;
export const ONLINE_TIMEOUT_MAX_SEC: number = 120;

/**
 * 起播看门狗按字数伸缩。
 * 固定 20 秒对 200 字的段够用，但一个 1200 字的自然段合成要 30 秒以上，
 * 固定阈值会把「正常但较慢」误判成哑死 → 重试 → 同一段重复请求。
 */
export function onlineStartWatchdogMs(chars: number): number {
  if (chars <= 0) { return ONLINE_START_BASE_MS; }
  const budget: number = ONLINE_START_BASE_MS + chars * ONLINE_START_PER_CHAR_MS;
  return Math.min(ONLINE_START_MAX_MS, budget);
}

/**
 * 网络类错误：切网（Wi-Fi ↔ 蜂窝）、断网、DNS 失败、超时。
 * 这些不是「这段读不出来」，而是「此刻发不出去」，所以不能按错误重试预算把它判死：
 * 用户从 Wi-Fi 走到 4G 的几秒里，唯一正确的动作是等网络回来再发同一次请求。
 * -2 是看门狗在「当前段还在等 HTTP」时给的合成超时哨兵，同样按网络处理。
 */
export function isNetworkErrorCode(code: number): boolean {
  if (code === -2) return true; // 看门狗合成超时哨兵
  if (code === 2300005) return true; // 代理解析失败
  if (code === 2300006) return true; // 域名解析失败
  if (code === 2300007) return true; // 连不上服务
  if (code === 2300028) return true; // 请求超时
  if (code === 2300055) return true; // 收包失败
  if (code === 2300056) return true; // 对端无数据
  return false;
}

/** 等网络恢复期间的总预算：超过就暂停并告知用户，不再无限空转。 */
/** 等网总预算：3 分钟还没发不出去就暂停，别让用户干等半小时。 */
export const NET_WAIT_MAX_MS: number = 3 * 60 * 1000;
/** 网络切换后第一次重发的固定延迟：给系统把路由/默认网卡切过去留一点时间。 */
export const NET_RETRY_FIRST_MS: number = 300;

/**
 * 端口级失败判定：真机 2026-12-10 主地址 `tts.coldsoul.net` 连续超时（2300028），
 * 客户端只能干等——这类失败说明「这个 host 此刻不可用」，值得换个地址再试。
 * 4xx 不算：路径/参数/鉴权都不对，换个地址一模一样（备用地址默认同路径）。
 */
export function isEndpointFailureCode(code: number): boolean {
  if (isNetworkErrorCode(code)) return true;
  return code >= 500;
}

/** 主/备地址切换阈值：主地址连续失败这么多次 → 切备用；备用同样次数失败 → 回头探主地址。 */
export const ENDPOINT_FAILOVER_THRESHOLD: number = 3;

/** 从完整 URL 取 host（日志与请求记录只写 host，不写整条路径，避免刷屏）。 */
export function hostOf(url: string): string {
  const sep: number = url.indexOf('://');
  const rest: string = sep >= 0 ? url.substring(sep + 3) : url;
  const slash: number = rest.indexOf('/');
  return slash >= 0 ? rest.substring(0, slash) : rest;
}

export function hasBackupUrl(c: OnlineTtsConfig): boolean {
  return normalizeBaseUrl(c.backupUrl).length > 0;
}

/** 当前该用哪个地址：备用地址没填就恒用主地址（切换状态留着也不会打空）。 */
export function endpointBaseUrl(c: OnlineTtsConfig, useBackup: boolean): string {
  const backup: string = normalizeBaseUrl(c.backupUrl);
  return useBackup && backup.length > 0 ? backup : normalizeBaseUrl(c.baseUrl);
}

/**
 * 端点故障切换状态机（纯逻辑）：只数「连续失败」，成功一次就清零。
 * 双向切换而不是单向：钉死在备用地址上，等于把「主地址恢复了」也一起放弃。
 */
export class EndpointFailover {
  private fails: number = 0;
  private backup: boolean = false;

  isBackup(): boolean { return this.backup; }

  consecutiveFails(): number { return this.fails; }

  describe(): string { return this.backup ? 'backup' : 'primary'; }

  /** 成功：清零计数。返回值恒为 'stable'（成功从不触发切换）。 */
  recordSuccess(): string {
    this.fails = 0;
    return 'stable';
  }

  /** 失败：累计到阈值就换端点，返回 'switch_backup' / 'switch_primary' / 'stable'。 */
  recordFailure(): string {
    this.fails++;
    if (this.fails < ENDPOINT_FAILOVER_THRESHOLD) { return 'stable'; }
    this.fails = 0;
    this.backup = !this.backup;
    return this.backup ? 'switch_backup' : 'switch_primary';
  }

  /**
   * 立即换到另一端（不等 ENDPOINT_FAILOVER_THRESHOLD 次累积）。
   * 用于两种「换一端才有可能对」的失败：401/403（主备密码各设各的）、等网重发（换路试）。
   * 返回值与 recordFailure 的切换事件同形状，方便日志复用。
   */
  flip(): string {
    this.fails = 0;
    this.backup = !this.backup;
    return this.backup ? 'switch_backup' : 'switch_primary';
  }

  /** 用户在设置页改了地址：从头开始数，别把旧地址的失败记到新地址头上。 */
  reset(): void {
    this.fails = 0;
    this.backup = false;
  }
}


/**
 * 等网络的退避节奏（1 起）。先密后疏：切网通常 1~2 秒就好，
 * 真断网时最长 30 秒发一次，既不狂打服务端，也能在网络回来的半分钟内自动续读。
 */
export function nextNetworkRetryDelayMs(attempt: number): number {
  if (attempt <= 1) return 2000;
  if (attempt === 2) return 3000;
  if (attempt === 3) return 5000;
  if (attempt === 4) return 8000;
  if (attempt === 5) return 13000;
  if (attempt === 6) return 21000;
  return 30000;
}

/**
 * 预取段数上限。段间是否静默取决于「下一段在当前段播完前有没有请求回来」：
 * 200 字段约 40~50 秒音频，但短段（一句对白）只有 3~5 秒，而一次合成实测 2~5 秒，
 * 所以要多备一段兜底；3 段 ≈ 1MB 内存，够用且不浪费。
 */
export const ONLINE_PREFETCH_MAX: number = 3;

export interface VoiceOption {
  id: string;
  label: string;
}

export interface StyleOption {
  id: string;
  label: string;
}

/** 与 README「支持的语音」一一对应，顺序保持女声在前、男声在后。 */
export const ONLINE_VOICES: VoiceOption[] = [
  { id: 'zh-CN-XiaoxiaoNeural', label: '晓晓 · 温柔' },
  { id: 'zh-CN-XiaoyiNeural', label: '晓伊 · 甜美' },
  { id: 'zh-CN-XiaochenNeural', label: '晓辰 · 知性' },
  { id: 'zh-CN-XiaohanNeural', label: '晓涵 · 优雅' },
  { id: 'zh-CN-XiaomengNeural', label: '晓梦 · 梦幻' },
  { id: 'zh-CN-XiaomoNeural', label: '晓墨 · 文艺' },
  { id: 'zh-CN-XiaoqiuNeural', label: '晓秋 · 成熟' },
  { id: 'zh-CN-XiaoruiNeural', label: '晓睿 · 智慧' },
  { id: 'zh-CN-XiaoshuangNeural', label: '晓双 · 活泼' },
  { id: 'zh-CN-XiaoxuanNeural', label: '晓萱 · 清新' },
  { id: 'zh-CN-XiaoyanNeural', label: '晓颜 · 柔美' },
  { id: 'zh-CN-XiaoyouNeural', label: '晓悠 · 悠扬' },
  { id: 'zh-CN-XiaozhenNeural', label: '晓甄 · 端庄' },
  { id: 'zh-CN-YunxiNeural', label: '云希 · 清朗' },
  { id: 'zh-CN-YunyangNeural', label: '云扬 · 阳光' },
  { id: 'zh-CN-YunjianNeural', label: '云健 · 稳重' },
  { id: 'zh-CN-YunfengNeural', label: '云枫 · 磁性' },
  { id: 'zh-CN-YunhaoNeural', label: '云皓 · 豪迈' },
  { id: 'zh-CN-YunxiaNeural', label: '云夏 · 热情' },
  { id: 'zh-CN-YunyeNeural', label: '云野 · 野性' },
  { id: 'zh-CN-YunzeNeural', label: '云泽 · 深沉' },
];

export const ONLINE_STYLES: StyleOption[] = [
  { id: 'general', label: '通用' },
  { id: 'assistant', label: '智能助手' },
  { id: 'chat', label: '聊天对话' },
  { id: 'customerservice', label: '客服专业' },
  { id: 'newscast', label: '新闻播报' },
  { id: 'affectionate', label: '亲切温暖' },
  { id: 'calm', label: '平静舒缓' },
  { id: 'cheerful', label: '愉快欢乐' },
  { id: 'gentle', label: '温和柔美' },
  { id: 'lyrical', label: '抒情诗意' },
  { id: 'serious', label: '严肃正式' },
];

export interface OnlineTtsConfig {
  /** false = 用系统 TTS；true = 用这个在线接口。 */
  enabled: boolean;
  baseUrl: string;
  /** 备用地址（可空）：主地址连续失败 ENDPOINT_FAILOVER_THRESHOLD 次后接管。 */
  backupUrl: string;
  /**
   * 主地址访问密码（可空）：服务端用 `ACCESS_PASSWORD` secret 开启校验时填，留空 = 不校验。
   * 只发 `Authorization: Bearer <密码>`，不放 URL（不进日志、不进请求记录的 host 行）。
   */
  password: string;
  /**
   * 备用地址访问密码（可空）：主备服务可能由不同人部署、密码不同。
   * 留空 = 备用服务不校验；旧配置没有这个字段时反序列化继承主密码（升级后切备用不会突然 401）。
   */
  backupPassword: string;
  /** 请求超时（秒）：连接与读取共用；超过即判这次请求超时，可由用户在设置页调整。 */
  timeoutSec: number;
  voice: string;
  /** 0.5 ~ 2.0，与服务端 speed 同区间，无需换算。 */
  speed: number;
  /** -50 ~ 50（Hz）。服务端直接拼进 SSML 的 pitch。 */
  pitch: number;
  style: string;
  /** -1.0 ~ 1.0 的倍率，服务端乘 100 变成 SSML 的 volume 百分比，0 = 不变。 */
  volume: number;
  /** 预取段数：0 = 不预取；1~3 = 播当前段时提前请求后面几段。 */
  prefetch: number;
}

export const DEFAULT_ONLINE_TTS_CONFIG: OnlineTtsConfig = {
  // 默认仍走系统 TTS：在线接口依赖网络与服务端可用性，装完由用户在设置页显式打开，
  // 避免「网络不通 → 一装上就没声音」。
  enabled: false,
  baseUrl: ONLINE_DEFAULT_BASE_URL,
  backupUrl: '',
  password: '',
  backupPassword: '',
  timeoutSec: ONLINE_TIMEOUT_DEFAULT_SEC,
  voice: ONLINE_DEFAULT_VOICE,
  speed: 1.0,
  pitch: 0,
  style: ONLINE_DEFAULT_STYLE,
  volume: 0,
  // 默认备三段：真机日志（2026-12-06）一次合成实测 5~15 秒，短段音频只有 2~7 秒，
  // 备一段必然空窗；备三段才能把慢请求挡在两次段推进之前。
  prefetch: 3,
};

export interface OnlineValidation {
  valid: boolean;
  reason: string;
}

/**
 * 补协议、去尾部斜杠、去掉用户误贴的完整接口路径。
 * 允许只填 `tts.example.com`，也允许贴 `https://tts.example.com/v1/audio/speech`。
 */
export function normalizeBaseUrl(raw: string): string {
  let u: string = raw.trim();
  if (u.length === 0) return ONLINE_DEFAULT_BASE_URL;
  if (u.indexOf('://') < 0) u = `https://${u}`;
  while (u.endsWith('/')) u = u.substring(0, u.length - 1);
  const lower: string = u.toLowerCase();
  const at: number = lower.indexOf(ONLINE_SPEECH_PATH);
  if (at > 0) u = u.substring(0, at);
  return u;
}

export function speechUrl(baseUrl: string): string {
  return `${normalizeBaseUrl(baseUrl)}${ONLINE_SPEECH_PATH}`;
}

/** 访问密码上限：够长的口令了，再长只能是误粘贴。 */
export const ONLINE_PASSWORD_MAX_CHARS: number = 256;

/**
 * 密码归一化：只去首尾空白。
 * HTTP 头本身会 trim，值里留着空格只会造成「看起来一样却 401」，所以本地先对齐。
 */
export function normalizePassword(raw: string): string {
  if (!raw) { return ''; }
  return raw.trim();
}

/**
 * 请求头值——按 **OpenAI 兼容** 方式：`Authorization: Bearer <密码>`。
 * 服务端同时认 `x-api-key` 与 `?token=`，但那两种是给别的客户端/`<audio src>` 用的；
 * 本 App 能自定义头，用 Bearer 才不会把密码写进 URL（URL 会进日志、缓存与代理记录）。
 * 空密码返回空串 = 不设这个头，服务端没开 `ACCESS_PASSWORD` 时行为与以前完全一致。
 */
export function buildAuthHeader(c: OnlineTtsConfig): string {
  return buildEndpointAuthHeader(c, false);
}

/**
 * 按本次请求实际使用的端点取密码：主地址用 password，切到备用后用 backupPassword。
 * 不能用同一份密码——主备常常是两套独立部署，各设各的 ACCESS_PASSWORD。
 */
export function buildEndpointAuthHeader(c: OnlineTtsConfig, useBackup: boolean): string {
  const pwd: string = normalizePassword(useBackup ? c.backupPassword : c.password);
  if (pwd.length === 0) { return ''; }
  return `Bearer ${pwd}`;
}

/** 换行/制表符会把请求头拼坏（头注入），也几乎必然是误粘贴。 */
export function hasHeaderBreak(s: string): boolean {
  return /[\r\n\t]/.test(s);
}

/**
 * 凭证类错误：密码错 / 没填密码。换地址、原地重试都不会变对，必须直接告诉用户。
 * 与端点失败（5xx/网络）分开，避免把「密码错」记成「这个地址不可用」而切备用。
 */
export function isAuthErrorCode(code: number): boolean {
  return code === 401 || code === 403;
}

export function clampSpeed(v: number): number {
  if (isNaN(v)) return 1.0;
  return Math.max(0.5, Math.min(2.0, v));
}

export function clampPitch(v: number): number {
  if (isNaN(v)) return 0;
  return Math.max(-50, Math.min(50, Math.round(v)));
}

export function clampVolume(v: number): number {
  if (isNaN(v)) return 0;
  return Math.max(-1, Math.min(1, v));
}

export function clampPrefetch(v: number): number {
  if (isNaN(v)) return DEFAULT_ONLINE_TTS_CONFIG.prefetch;
  // 1 段窗口实测短于一次合成耗时（app_20261206.log：空窗 4~9 秒），
  // 旧配置里的 1 自动抬到 2；0 仍是用户显式「关闭预取」。
  if (Math.round(v) === 1) { return 2; }
  return Math.max(0, Math.min(ONLINE_PREFETCH_MAX, Math.round(v)));
}

/** 请求超时夹到 3~120 秒；旧配置没有这个字段时由 deserialize 落默认值 10 秒。 */
export function clampTimeoutSec(v: number): number {
  if (isNaN(v)) return ONLINE_TIMEOUT_DEFAULT_SEC;
  return Math.max(ONLINE_TIMEOUT_MIN_SEC, Math.min(ONLINE_TIMEOUT_MAX_SEC, Math.round(v)));
}

export function voiceLabel(id: string): string {
  for (const v of ONLINE_VOICES) {
    if (v.id === id) return v.label;
  }
  return id;
}

export function styleLabel(id: string): string {
  for (const s of ONLINE_STYLES) {
    if (s.id === id) return s.label;
  }
  return id;
}

/**
 * 阅读页控制栏那一行的摘要：`晓晓 · 温柔 · 1.00x`（风格是默认「通用」时不占位）。
 * 放在纯逻辑里是为了让 UI 只做渲染，摘要口径可被 node UT 锁住。
 */
export function onlineSummaryText(c: OnlineTtsConfig): string {
  const parts: string[] = [voiceLabel(c.voice), `${clampSpeed(c.speed).toFixed(2)}x`];
  if (c.style !== ONLINE_DEFAULT_STYLE) { parts.push(styleLabel(c.style)); }
  return parts.join(' · ');
}

/** 把所有字段夹到合法区间，并补默认值（UI 与反序列化共用）。 */
export function normalizeOnlineConfig(c: OnlineTtsConfig): OnlineTtsConfig {
  return {
    enabled: c.enabled,
    baseUrl: normalizeBaseUrl(c.baseUrl),
    backupUrl: normalizeBaseUrl(c.backupUrl),
    password: normalizePassword(c.password),
    backupPassword: normalizePassword(c.backupPassword),
    timeoutSec: clampTimeoutSec(c.timeoutSec),
    voice: c.voice.trim().length > 0 ? c.voice.trim() : ONLINE_DEFAULT_VOICE,
    speed: clampSpeed(c.speed),
    pitch: clampPitch(c.pitch),
    style: c.style.trim().length > 0 ? c.style.trim() : ONLINE_DEFAULT_STYLE,
    volume: clampVolume(c.volume),
    prefetch: clampPrefetch(c.prefetch),
  };
}

/**
 * 请求体。字段名与 Worker 的实现完全对齐：
 * `pitch` / `volume` 传字符串（服务端 `parseInt(pitch)`、`parseFloat(volume) * 100`），
 * `speed` 传数字（服务端 `parseFloat` 后算 `(speed-1)*100` 百分比）。
 */
/** POST /v1/audio/speech 的请求体形状（字段名即 JSON 键，不能改）。 */
export interface SpeechRequestBody {
  input: string;
  voice: string;
  speed: number;
  pitch: string;
  style: string;
  volume: string;
}

export function buildSpeechBody(c: OnlineTtsConfig, text: string): string {
  const body: SpeechRequestBody = {
    input: text,
    voice: c.voice,
    speed: c.speed,
    pitch: String(Math.round(c.pitch)),
    style: c.style,
    volume: String(c.volume),
  };
  return JSON.stringify(body);
}

export function validateOnlineConfig(c: OnlineTtsConfig): OnlineValidation {
  if (!c.enabled) return { valid: false, reason: '未启用在线语音（当前用系统 TTS）' };
  const base: string = normalizeBaseUrl(c.baseUrl);
  if (base.length === 0) return { valid: false, reason: '请填服务地址，例如 https://tts.example.com' };
  if (base.indexOf('://') < 0) return { valid: false, reason: '服务地址要带协议，例如 https://tts.example.com' };
  if (isBlockedPlainHttp(base)) {
    // 公网明文会被系统直接拦（错误码 2300997），提前说清楚比事后猜错误码快。
    return { valid: false, reason: '公网地址请用 https://，明文 http 会被系统拦截（2300997）' };
  }
  const backup: string = normalizeBaseUrl(c.backupUrl);
  if (backup.length > 0) {
    if (backup.indexOf('://') < 0) return { valid: false, reason: '备用地址要带协议，例如 https://tts2.example.com' };
    if (isBlockedPlainHttp(backup)) return { valid: false, reason: '备用地址：公网明文 http 会被系统拦截（2300997）' };
    if (backup === base) return { valid: false, reason: '备用地址不能和主地址相同（起不到切换作用）' };
  }
  if (c.voice.trim().length === 0) return { valid: false, reason: '请选择音色' };
  if (c.style.trim().length === 0) return { valid: false, reason: '请选择语音风格' };
  if (hasHeaderBreak(c.password)) {
    return { valid: false, reason: '主地址访问密码不能含换行或制表符' };
  }
  if (hasHeaderBreak(c.backupPassword)) {
    return { valid: false, reason: '备用地址访问密码不能含换行或制表符' };
  }
  if (normalizePassword(c.password).length > ONLINE_PASSWORD_MAX_CHARS) {
    return { valid: false, reason: `主地址访问密码最多 ${ONLINE_PASSWORD_MAX_CHARS} 个字符` };
  }
  if (normalizePassword(c.backupPassword).length > ONLINE_PASSWORD_MAX_CHARS) {
    return { valid: false, reason: `备用地址访问密码最多 ${ONLINE_PASSWORD_MAX_CHARS} 个字符` };
  }
  return { valid: true, reason: '' };
}

/** 公网明文 http 会被系统拦；本机/内网调试地址放行。 */
function isBlockedPlainHttp(u: string): boolean {
  if (u.indexOf('http://') !== 0) return false;
  return u.indexOf('http://127.0.0.1') !== 0 && u.indexOf('http://localhost') !== 0
    && u.indexOf('http://10.') !== 0 && u.indexOf('http://192.168.') !== 0;
}

export function serializeOnlineConfig(c: OnlineTtsConfig): string {
  return JSON.stringify(normalizeOnlineConfig(c));
}

/** 反序列化：字段缺失/类型不对落默认值，坏 JSON 落整份默认配置。 */
export function deserializeOnlineConfig(raw: string): OnlineTtsConfig {
  if (!raw || raw.length === 0) return normalizeOnlineConfig(DEFAULT_ONLINE_TTS_CONFIG);
  try {
    const o = JSON.parse(raw) as Record<string, Object>;
    const d: OnlineTtsConfig = DEFAULT_ONLINE_TTS_CONFIG;
    const str = (k: string, fallback: string): string => {
      const v: Object | undefined = o[k];
      return typeof v === 'string' ? v : fallback;
    };
    const num = (k: string, fallback: number): number => {
      const v: Object | undefined = o[k];
      return typeof v === 'number' ? v : fallback;
    };
    const cfg: OnlineTtsConfig = {
      enabled: o['enabled'] === true,
      baseUrl: str('baseUrl', d.baseUrl),
      backupUrl: str('backupUrl', d.backupUrl),
      password: str('password', d.password),
      // 老配置只有一份 password：缺字段时继承它，升级后切备用不会突然 401。
      // 显式写了 backupPassword（包括空串）就尊重用户：空 = 备用服务不校验。
      backupPassword: str('backupPassword', str('password', d.password)),
      timeoutSec: num('timeoutSec', d.timeoutSec),
      voice: str('voice', d.voice),
      speed: num('speed', d.speed),
      pitch: num('pitch', d.pitch),
      style: str('style', d.style),
      volume: num('volume', d.volume),
      prefetch: num('prefetch', d.prefetch),
    };
    return normalizeOnlineConfig(cfg);
  } catch (e) {
    return normalizeOnlineConfig(DEFAULT_ONLINE_TTS_CONFIG);
  }
}

/**
 * @ohos.net.http 的错误码 → 能照做的提示。
 * 2300007 连不上（域名解析/证书/网络）、2300997 明文被拦、2300028 超时、201 无 INTERNET 权限。
 * 其余按 HTTP 状态码给（404 多半是路径没带 /v1/audio/speech）。
 */
export function describeOnlineError(code: number): string {
  if (code === 2300007) return '连不上服务（检查域名、网络或证书）';
  if (code === 2300997) return '明文 HTTP 被系统拦截，请改用 https://';
  if (code === 2300028) return '请求超时（服务端合成慢或网络差）';
  if (code === 2300006) return '响应解析失败';
  if (code === 201) return '缺少网络权限';
  if (code === 400) return '服务端拒绝请求（参数或文本不合法）';
  if (code === 401) return '访问密码不对（服务端开了 ACCESS_PASSWORD，或密码已改）';
  if (code === 403) return '服务端拒绝访问（密码错误或来源被限制）';
  if (code === 404) return '接口路径不对（应为 /v1/audio/speech）';
  if (code === 429) return '请求过于频繁，被服务端限流';
  if (code >= 500) return '服务端内部错误（Worker 或上游 Edge TTS 失败）';
  return `请求失败 code=${code}`;
}

/** MP3 头判定：ID3 标签或 MPEG 帧同步字。用来区分「真拿到音频」与「拿到一段 JSON 报错」。 */
export function isMp3Bytes(bytes: ArrayBuffer): boolean {
  if (bytes.byteLength < 4) return false;
  const b = new Uint8Array(bytes, 0, 4);
  if (b[0] === 0x49 && b[1] === 0x44 && b[2] === 0x33) return true; // "ID3"
  return b[0] === 0xFF && (b[1] & 0xE0) === 0xE0;
}

/**
 * 预取缓存键：所有会影响音频字节的参数都进 key，
 * 用户改音色/语速/风格后旧缓存自然失效，不需要额外的清理逻辑。
 */
export function onlineCacheKey(c: OnlineTtsConfig, text: string): string {
  return `${c.voice}|${c.speed}|${c.style}|${c.pitch}|${c.volume}|${text}`;
}

/**
 * 预取队列：从 chunks[index] 之后取 depth 段，取不满就继续吃下一页的段。
 *
 * 「下一页」是这里的关键：一页最后几段播的时候，队列自然溢出到下一页首段，
 * 于是翻页那一刻音频已经在缓存里，翻页不再等一次网络往返。
 * 超长段落被 hardSplit 成多段时同样适用——它们本来就是顺序相邻的 chunk。
 *
 * 空串/空白段跳过（切段不会产空段，这里只是防御）。
 */
export function prefetchTexts(chunks: string[], index: number, depth: number,
  nextPageChunks: string[] = []): string[] {
  const out: string[] = [];
  if (depth <= 0) return out;
  let i: number = index + 1;
  while (out.length < depth && i < chunks.length) {
    const t: string = chunks[i];
    if (t && t.trim().length > 0) out.push(t);
    i++;
  }
  let j: number = 0;
  while (out.length < depth && j < nextPageChunks.length) {
    const t: string = nextPageChunks[j];
    if (t && t.trim().length > 0) out.push(t);
    j++;
  }
  return out;
}
