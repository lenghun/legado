import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from '@audiobook/shared-infra';

const DOMAIN = 0x9903;
const TAG = 'HttpHelper';
const DEFAULT_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';


/** 极简 Cookie 罐：host → { k: v }。内存 + Storage 持久化（重启后仍有效，2026-11-09） */
const cookieJar: Map<string, Map<string, string>> = new Map<string, Map<string, string>>();
const COOKIE_STORE_KEY = 'cookie_jar_v1';
let cookieLoaded = false;

function loadCookiesOnce(): void {
  if (cookieLoaded) { return; }
  cookieLoaded = true;
  try {
    const raw = Storage.getInstance().get(COOKIE_STORE_KEY, '');
    if (!raw) { return; }
    const obj = JSON.parse(raw) as Record<string, Record<string, string>>;
    for (const host of Object.keys(obj)) {
      const m = new Map<string, string>();
      const kv = obj[host];
      for (const k of Object.keys(kv)) { m.set(k, kv[k]); }
      cookieJar.set(host, m);
    }
  } catch (e) {
    // 未初始化/损坏：忽略，仅用内存
  }
}

function persistCookies(): void {
  try {
    const obj: Record<string, Record<string, string>> = {};
    cookieJar.forEach((m: Map<string, string>, host: string): void => {
      const kv: Record<string, string> = {};
      m.forEach((v: string, k: string): void => { kv[k] = v; });
      obj[host] = kv;
    });
    Storage.getInstance().put(COOKIE_STORE_KEY, JSON.stringify(obj));
  } catch (e) {
    // 持久化失败不影响请求
  }
}

function hostKey(url: string): string {
  const m = url.match(/^https?:\/\/([^\/]+)/);
  return m === null ? '' : m[1].toLowerCase();
}

function cookieHeaderFor(host: string): string {
  const jar = cookieJar.get(host);
  if (jar === undefined || jar.size === 0) { return ''; }
  const parts: string[] = [];
  jar.forEach((v: string, k: string): void => { parts.push(`${k}=${v}`); });
  return parts.join('; ');
}

/** 解析 Set-Cookie（只取 name=value 与 Max-Age=0 删除语义） */
function storeSetCookie(host: string, raw: string): void {
  if (!host || !raw) { return; }
  let jar = cookieJar.get(host);
  if (jar === undefined) { jar = new Map<string, string>(); cookieJar.set(host, jar); }
  const items: string[] = raw.split(/,(?=[^;]+?=)/); // 粗略切分多 cookie
  for (const item of items) {
    const segs: string[] = item.split(';');
    const kv: string = segs[0].trim();
    const eq: number = kv.indexOf('=');
    if (eq <= 0) { continue; }
    const k: string = kv.substring(0, eq).trim();
    const v: string = kv.substring(eq + 1).trim();
    let expired: boolean = false;
    for (let i = 1; i < segs.length; i++) {
      if (/max-age=0/i.test(segs[i].trim())) { expired = true; }
    }
    if (expired) { jar.delete(k); } else { jar.set(k, v); }
  }
  persistCookies();
}

export function clearCookieJar(): void {
  cookieJar.clear();
}

export async function httpFetch(url: string, method: string, body: string, headersStr: string): Promise<string> {
  loadCookiesOnce();
  if (!url.startsWith('http://') && !url.startsWith('https://')) {
    hilog.warn(DOMAIN, TAG, 'httpFetch blocked: non-http protocol, url=%s', url.substring(0, 30));
    return '';
  }
  hilog.info(DOMAIN, TAG, 'httpFetch: %s %s', method, url);
  const httpRequest = http.createHttp();
  try {
    let headers: Record<string, string> = {};
    if (headersStr && headersStr !== '{}') {
      try {
        const parsed = JSON.parse(headersStr) as Record<string, string>;
        // P0-3: 放开 cookie/referer/origin/host 头 — 部分站点需要 referer 才能返回正确响应，
        // 书源 header 里声明的头原样发送（用户已确认）。
        for (const key of Object.keys(parsed)) {
          headers[key] = parsed[key];
        }
      } catch (e) { hilog.error(DOMAIN, TAG, 'httpFetch headers parse failed: %s', String(e)); }
    }
    if (!headers['User-Agent'] && !headers['user-agent']) headers['User-Agent'] = DEFAULT_UA;
    // P4：带上本域已有 cookie（源里显式声明了 Cookie 头时不覆盖）
    const host = hostKey(url);
    if (!headers['Cookie'] && !headers['cookie']) {
      const ck = cookieHeaderFor(host);
      if (ck.length > 0) { headers['Cookie'] = ck; }
    }
    const options: http.HttpRequestOptions = {
      method: method === 'POST' ? http.RequestMethod.POST : http.RequestMethod.GET,
      header: headers,
      expectDataType: http.HttpDataType.STRING,
      usingCache: false,
      priority: 0,
      connectTimeout: 15000,
      readTimeout: 15000,
    };
    if (body && method === 'POST') {
      options.extraData = body;
    }
    const response = await httpRequest.request(url, options);
    // P4：收集响应里的 Set-Cookie
    try {
      const rh = response.header as Record<string, Object>;
      if (rh) {
        const sc = rh['set-cookie'] ?? rh['Set-Cookie'];
        if (sc !== undefined && sc !== null) {
          const raw = Array.isArray(sc) ? (sc as Object[]).map((x: Object): string => String(x)).join(',') : String(sc);
          storeSetCookie(host, raw);
        }
      }
    } catch (e) { /* 头部结构异常不影响主流程 */ }
    const result = response.result as string;
    hilog.info(DOMAIN, TAG, 'httpFetch OK: %s, len=%d', url, result.length);
    return result;
  } catch (e) {
    const es = JSON.stringify(e).substring(0, 200);
    const et = es.includes('timeout') || es.includes('Timeout') ? 'timeout' : es.includes('DNS') || es.includes('resolve') ? 'dns' : /\b[45]\d\d\b/.test(es) ? 'http' : 'other';
    hilog.error(DOMAIN, TAG, 'httpFetch FAIL [%s]: %s err=%s', et, url, es);
    return '';
  } finally {
    httpRequest.destroy();
  }
}

export async function httpBatchGet(urls: string[]): Promise<string> {
  const results: Record<string, Object>[] = [];
  for (let i = 0; i < urls.length; i++) {
    if (!urls[i] || urls[i].length === 0) { results.push({ 'ok': false, 'data': '' }); continue; }
    try { results.push({ 'ok': true, 'data': await httpFetch(urls[i], 'GET', '', '{}') }); }
    catch (e) { hilog.error(DOMAIN, TAG, 'batchGet %s failed: %s', urls[i], String(e)); results.push({ 'ok': false, 'data': '' }); }
  }
  return JSON.stringify(results);
}
