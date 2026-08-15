import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x9903;
const TAG = 'HttpHelper';
const DEFAULT_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

/**
 * HttpHelper — HTTP 请求纯函数模块
 * 从 BookSourceEngine 提取，保持单一职责
 */

/** 发起 HTTP 请求，返回响应体字符串。安全：只允许 http/https 协议 */
export async function httpFetch(url: string, method: string, body: string, headersStr: string): Promise<string> {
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
        for (const key of Object.keys(parsed)) {
          const lower = key.toLowerCase();
          if (lower !== 'origin' && lower !== 'referer' && lower !== 'host' && lower !== 'cookie') headers[key] = parsed[key];
        }
      } catch (e) { hilog.error(DOMAIN, TAG, 'httpFetch headers parse failed: %s', String(e)); }
    }
    if (!headers['User-Agent'] && !headers['user-agent']) headers['User-Agent'] = DEFAULT_UA;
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
    const result = response.result as string;
    hilog.info(DOMAIN, TAG, 'httpFetch OK: %s, len=%d', url, result.length);
    return result;
  } catch (e) {
    const es = JSON.stringify(e).substring(0, 200);
    const et = es.includes('timeout') || es.includes('Timeout') ? 'timeout' : es.includes('DNS') || es.includes('resolve') ? 'dns' : /\b[45]\d\d\b/.test(es) ? 'http' : 'unknown';
    hilog.error(DOMAIN, TAG, 'httpFetch FAIL [%s]: %s err=%s', et, url, es);
    return '';
  } finally {
    httpRequest.destroy();
  }
}

/** Batch GET multiple URLs sequentially; returns JSON string of [{ok,data},...]. */
export async function httpBatchGet(urls: string[]): Promise<string> {
  const results: Record<string, Object>[] = [];
  for (let i = 0; i < urls.length; i++) {
    try { results.push({ 'ok': true, 'data': await httpFetch(urls[i], 'GET', '', '{}') }); }
    catch (e) { hilog.error(DOMAIN, TAG, 'batchGet %s failed: %s', urls[i], String(e)); results.push({ 'ok': false, 'data': '' }); }
  }
  return JSON.stringify(results);
}
