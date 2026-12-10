/**
 * ContentValidator — 章节正文可读性校验（P0-2 纯函数模块）
 *
 * 背景：反爬验证页 / 404 页 / JS 报错文案都能通过旧校验（恒真），
 * 导致"空页 / 朗读垃圾文案"。本模块做启发式打分，只做数据层校验，
 * 不涉及 UI（UI 提示下期做）。
 *
 * 判定维度（任一硬性失败即 fail）：
 * 1. 长度阈值：清洗后 <200 字可疑（score 减分，<50 字直接 fail）
 * 2. 黑名单关键词：不区分大小写命中即 fail
 * 3. 中文占比：正文场景中文率 >30% 视为正常；纯英文书源放宽：字母率 >60% 也算过
 * 4. HTML 残留：清洗后仍有大量 < 标签残留可疑
 */

export interface ContentValidationResult {
  ok: boolean;
  score: number;
  reason: string;
}

/** 反爬/错误页黑名单关键词（匹配时转小写，不区分大小写） */
const BLACKLIST_KEYWORDS: string[] = [
  '请开启javascript',
  '请开启 javascript',
  '章节错误',
  '正在手打',
  '访问过于频繁',
  '访问频率过高',
  '点击继续',
  '正在加载',
  '人机验证',
  'cloudflare',
  'just a moment',
  'verify you are human',
  '检查目标网页',
  '页面不存在',
];

/** 会与正常正文混淆的低权重可疑词（命中减分，不直接 fail） */
const SOFT_KEYWORDS: string[] = [
  '验证',
  '404',
  'not found',
  'error',
];

const MIN_LENGTH_HARD = 50;   // <50 字直接失败
const MIN_LENGTH_SOFT = 200;  // <200 字减分
const CHINESE_RATIO_MIN = 0.3;   // 中文占比阈值
const LETTER_RATIO_MIN = 0.6;    // 纯英文书源字母率阈值
const HTML_TAG_RATIO_MAX = 0.05; // 清洗后标签字符占比阈值

const CJK_RE = /[\u4e00-\u9fff\u3400-\u4dbf]/g;
const LETTER_RE = /[a-zA-Z]/g;
const TAG_RE = /<[^>]{1,80}>/g;
const WS_RE = /\s+/g;

/** 清洗：去 HTML 标签 + 连续空白折叠，用于计量 */
export function cleanForMeasure(raw: string): string {
  if (!raw) return '';
  return raw.replace(TAG_RE, ' ').replace(WS_RE, ' ').trim();
}

function countMatches(s: string, re: RegExp): number {
  const m = s.match(re);
  return m ? m.length : 0;
}

/**
 * 校验章节正文可读性。
 * @param text 原始正文文本（可能含少量 HTML 片段）
 * @returns {ok, score, reason} — reason 供日志与 UI 提示
 */
export function validateChapterText(text: string): ContentValidationResult {
  if (!text || text.trim().length === 0) {
    const empty: ContentValidationResult = { ok: false, score: 0, reason: '内容为空' };
    return empty;
  }

  const cleaned = cleanForMeasure(text);
  const lower = cleaned.toLowerCase();
  let score = 100;
  const reasons: string[] = [];

  // 1. 黑名单关键词（硬失败）
  for (const kw of BLACKLIST_KEYWORDS) {
    if (lower.includes(kw)) {
      const fail: ContentValidationResult = { ok: false, score: 0, reason: '命中反爬/错误页关键词: ' + kw };
      return fail;
    }
  }

  // 2. 长度阈值
  if (cleaned.length < MIN_LENGTH_HARD) {
    reasons.push('正文过短(' + cleaned.length + '字)');
    score -= 50;
  } else if (cleaned.length < MIN_LENGTH_SOFT) {
    reasons.push('正文偏短(' + cleaned.length + '字)');
    score -= 20;
  }

  // 3. 中文占比（纯英文书源放宽：字母率 >60% 也算过）
  const cjk = countMatches(cleaned, CJK_RE);
  const letters = countMatches(cleaned, LETTER_RE);
  const cjkRatio = cjk / cleaned.length;
  const letterRatio = letters / cleaned.length;
  if (cjkRatio < CHINESE_RATIO_MIN && letterRatio < LETTER_RATIO_MIN) {
    reasons.push('中文率' + Math.round(cjkRatio * 100) + '%且字母率' + Math.round(letterRatio * 100) + '%过低');
    score -= 40;
    // 纯符号/数字垃圾(中文0%且字母0%)直接拦截——评分过线(60)也不该放行
    if (cjk === 0 && letters === 0) {
      const fail: ContentValidationResult = { ok: false, score: score, reason: '纯符号/数字垃圾内容(无任何中英文)' };
      return fail;
    }
  }

  // 4. HTML 残留：清洗后仍残留大量标签（原始文本标签占比高）
  const tagChars = text.match(TAG_RE);
  const tagLen = tagChars ? tagChars.join('').length : 0;
  if (text.length > 0 && tagLen / text.length > HTML_TAG_RATIO_MAX * 4) {
    reasons.push('HTML标签残留过多');
    score -= 30;
  }

  // 5. 软关键词减分
  for (const kw of SOFT_KEYWORDS) {
    if (lower.includes(kw)) {
      reasons.push('含可疑词:' + kw);
      score -= 15;
      break; // 只记一次
    }
  }

  if (score < 60) {
    const fail: ContentValidationResult = { ok: false, score: score, reason: reasons.join('; ') || '综合评分过低' };
    return fail;
  }
  const pass: ContentValidationResult = {
    ok: true,
    score: score,
    reason: reasons.length > 0 ? reasons.join('; ') : '正常',
  };
  return pass;
}

/**
 * 本地导入文件（TXT）的判定：只认「真的读不了」两种情况——空内容、纯符号/数字垃圾（乱码）。
 *
 * 为什么不能走 validateChapterText：那套黑名单是给**网络取回**的响应做的。盗版 TXT 是批量抓下来的，
 * 书里常年带着「正在手打中，请稍等」「章节错误」这类原始水印行，一命中就把整章当反爬页挡掉，
 * 用户视角就是「本地导入的书打不开」，而且点重试每次都一样（2026-12-11 真机：ch=2067 命中「正在手打」）。
 * 正文由用户自己提供，反爬/删页/HTML 残留这些「源站出了问题」的信号在这里没有意义；
 * 长度与中英比例也不参与——TXT 里一句话的章节、纯英文小说都合法。
 */
export function validateLocalChapterText(text: string): ContentValidationResult {
  if (!text || text.trim().length === 0) {
    const empty: ContentValidationResult = { ok: false, score: 0, reason: '内容为空' };
    return empty;
  }
  const cleaned = cleanForMeasure(text);
  const cjk = countMatches(cleaned, CJK_RE);
  const letters = countMatches(cleaned, LETTER_RE);
  if (cjk === 0 && letters === 0) {
    const garbage: ContentValidationResult = {
      ok: false, score: 0, reason: '纯符号/数字垃圾内容(无任何中英文)'
    };
    return garbage;
  }
  const pass: ContentValidationResult = { ok: true, score: 100, reason: '本地文件' };
  return pass;
}

/**
 * 正文是否只是「一个外部链接」。
 * A 类源的正文规则就是 `@js:baseUrl`（音视频/下载链接章节）——这类内容不能拿去朗读，
 * 否则 TTS 会把 http://... 一字一句念出来。识别后由调用方改成提示。
 */
export function isExternalLinkOnly(text: string): boolean {
  const t = (text || '').trim();
  if (!t) { return false; }
  const lines = t.split(/\n+/).map((s: string) => s.trim()).filter((s: string) => s.length > 0);
  if (lines.length !== 1) { return false; }
  return /^https?:\/\/\S+$/i.test(lines[0]);
}
