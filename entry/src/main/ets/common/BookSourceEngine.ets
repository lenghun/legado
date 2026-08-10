import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { classifyBridgeUrl, parseBridgeId, parseBridgeData } from './BridgeProtocol';
import { httpFetch, httpBatchGet } from './HttpHelper';
import { BridgeObject } from './BridgeObject';
import { BookItem, BookInfo, ChapterItem, BookSource, PendingRequest } from './BookSourceTypes';

export { BookItem, BookInfo, ChapterItem, BookSource } from './BookSourceTypes';

const TAG = 'BookSourceEngine';
const DOMAIN = 0x9901;

export class BookSourceEngine {
  private static instance: BookSourceEngine | null = null;
  private controller: webview.WebviewController = new webview.WebviewController();
  private ready: boolean = false;
  private readyPromise: Promise<void>;
  private pendingRequests: Map<number, PendingRequest> = new Map();
  private requestId: number = 0;
  bridgeObj: BridgeObject;

  private constructor() {
    this.bridgeObj = new BridgeObject(this);
    this.readyPromise = this.init();
  }

  static getInstance(): BookSourceEngine {
    if (!BookSourceEngine.instance) {
      BookSourceEngine.instance = new BookSourceEngine();
    }
    return BookSourceEngine.instance;
  }

  private init(): Promise<void> {
    return new Promise<void>((resolve, reject) => {
      const check = setInterval(() => {
        if (this.ready) {
          clearInterval(check);
          clearTimeout(fallback);
          hilog.info(DOMAIN, TAG, 'Engine ready');
          resolve();
        }
      }, 100);
      const fallback = setTimeout(() => {
        if (!this.ready) {
          clearInterval(check);
          hilog.error(DOMAIN, TAG, 'Engine init TIMEOUT (10s) — bridge not loaded');
          reject(new Error('Bridge not initialized'));
        }
      }, 10000);
    });
  }

  setController(controller: webview.WebviewController): void {
    this.controller = controller;
  }

  setReady(): void {
    this.ready = true;
  }

  /** Handle URL interception from WebView — returns true to intercept */
  handleUrl(url: string): boolean {
    const info = classifyBridgeUrl(url);
    switch (info.type) {
      case 'ready':
        this.ready = true;
        hilog.info(DOMAIN, TAG, 'Bridge ready (URL)');
        return true;
      case 'req':
        this.handleBridgeRequest(decodeURIComponent(info.query));
        return true;
      case 'result': {
        const id = parseBridgeId(info.query);
        const data = parseBridgeData(info.query);
        this.onExecuteResult(id, data);
        return true;
      }
      case 'error': {
        const id = parseBridgeId(info.query);
        const data = parseBridgeData(info.query);
        this.onExecuteError(id, data);
        return true;
      }
      default:
        return false;
    }
  }

  handleBridgeRequest(payload: string): void {
    hilog.info(DOMAIN, TAG, 'bridgeRequest: %s', payload.substring(0, 200));
    let id: number = 0;
    try {
      const req: Record<string, Object> = JSON.parse(payload);
      id = req['id'] as number;
      const action = req['action'] as string;
      const args = req['args'] as Object[];

      switch (action) {
        case 'httpGet':
          this.fetchUrl(args[0] as string, 'GET', '', args[1] as string).then((result: string) => {
            this.resolveInWebView(id, result);
          }).catch((e: Error) => {
            this.resolveInWebView(id, '');
          });
          break;
        case 'httpPost':
          this.fetchUrl(args[0] as string, 'POST', args[1] as string, args[2] as string).then((result: string) => {
            this.resolveInWebView(id, result);
          }).catch((e: Error) => {
            this.resolveInWebView(id, '');
          });
          break;
        case 'httpBatchGet': {
          const urls: string[] = JSON.parse(args[0] as string) as string[];
          httpBatchGet(urls).then((result: string) => {
            this.resolveInWebView(id, result);
          }).catch(() => {
            this.resolveInWebView(id, '[]');
          });
          break;
        }
        default:
          hilog.warn(DOMAIN, TAG, 'Unknown action: %s', action);
          this.resolveInWebView(id, '');
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'bridgeRequest error: %s', String(e));
      this.resolveInWebView(id, '');
    }
  }

  private async resolveInWebView(id: number, result: string): Promise<void> {
    const safeResult = JSON.stringify(result);
    const js = `window._resolveRequest(${id}, ${safeResult});`;
    try {
      await this.controller.runJavaScript(js);
      hilog.info(DOMAIN, TAG, 'resolveInWebView: id=%d, resultLen=%d', id, result.length);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'resolveInWebView failed: %s', String(e));
    }
  }

  onExecuteResult(id: number, result: string): void {
    hilog.info(DOMAIN, TAG, 'onExecuteResult: id=%d, len=%d', id, result.length);
    const pending = this.pendingRequests.get(id);
    if (pending) {
      pending.resolve(result);
      this.pendingRequests.delete(id);
    } else {
      hilog.warn(DOMAIN, TAG, 'onExecuteResult: no pending request for id=%d', id);
    }
  }

  onExecuteError(id: number, errorMsg: string): void {
    hilog.error(DOMAIN, TAG, 'onExecuteError: id=%d, msg=%s', id, errorMsg);
    const pending = this.pendingRequests.get(id);
    if (pending) {
      pending.reject(new Error(errorMsg));
      this.pendingRequests.delete(id);
    } else {
      hilog.warn(DOMAIN, TAG, 'onExecuteError: no pending request for id=%d', id);
    }
  }

  /** Called from onConsole callback */
  onConsoleMessage(message: string): void {
    hilog.info(DOMAIN, TAG, 'console: %s', message.substring(0, 200));
  }

  async fetchUrl(url: string, method: string, body: string, headersStr: string): Promise<string> {
    return httpFetch(url, method, body, headersStr);
  }

  async execute(sourceCode: string, functionName: string, args: Object[]): Promise<Object> {
    await this.readyPromise;
    const argsJson = JSON.stringify(args);
    const isLegado = sourceCode.trimStart().startsWith('{');
    const jsFunc = isLegado
      ? `window._executeLegadoSource(${JSON.stringify(sourceCode)},${JSON.stringify(functionName)},${JSON.stringify(argsJson)})`
      : `window._executeSource(${JSON.stringify(sourceCode)},${JSON.stringify(functionName)},${JSON.stringify(argsJson)})`;
    hilog.info(DOMAIN, TAG, 'execute: %s (%s), args=%s', functionName, isLegado ? 'Legado' : 'Tauri', argsJson);

    return new Promise<Object>((resolve, reject) => {
      const id = ++this.requestId;
      const timeout = setTimeout(() => {
        this.pendingRequests.delete(id);
        hilog.error(DOMAIN, TAG, 'execute TIMEOUT: %s (30s)', functionName);
        try { this.controller.runJavaScript('document.querySelectorAll("iframe").forEach(function(e){if(e.parentNode)e.parentNode.removeChild(e);})'); } catch (e) { hilog.error(DOMAIN, TAG, 'iframe cleanup failed: %s', (e as Error).message); }
        reject(new Error('Timeout: ' + functionName));
      }, 30000);

      this.pendingRequests.set(id, {
        resolve: (result: string) => {
          clearTimeout(timeout);
          hilog.info(DOMAIN, TAG, 'execute OK: %s, resultLen=%d, rawHead=%s', functionName, result.length, result.substring(0, 100));
          try {
            const parsed: Object = JSON.parse(result);
            const typeStr = Array.isArray(parsed) ? 'array' : typeof parsed;
            hilog.info(DOMAIN, TAG, 'execute OK: %s, parsed type=%s', functionName, typeStr);
            resolve(parsed);
          } catch {
            hilog.info(DOMAIN, TAG, 'execute OK: %s, JSON.parse failed, returning raw string', functionName);
            resolve(result);
          }
        },
        reject: (error: Error) => {
          clearTimeout(timeout);
          hilog.error(DOMAIN, TAG, 'execute ERR: %s', error.message);
          reject(error);
        },
      });

      const js = [
        jsFunc + '.then(function(r){var i=document.createElement("iframe");i.style.display="none";i.src="bridge://result?id=' + id + '&data="+encodeURIComponent(r);document.body.appendChild(i);setTimeout(function(){if(i.parentNode)i.parentNode.removeChild(i);},500);})',
        '.catch(function(e){var i=document.createElement("iframe");i.style.display="none";i.src="bridge://error?id=' + id + '&data="+encodeURIComponent(e.message||String(e));document.body.appendChild(i);setTimeout(function(){if(i.parentNode)i.parentNode.removeChild(i);},500);});',
      ].join('');

      this.controller.runJavaScript(js).catch((e: Error) => {
        clearTimeout(timeout);
        this.pendingRequests.delete(id);
        reject(e);
      });
    });
  }

  async search(sourceCode: string, keyword: string, page: number = 1): Promise<BookItem[]> {
    const result = await this.execute(sourceCode, 'search', [keyword, page]);
    return extractArray<BookItem>(result);
  }

  async bookInfo(sourceCode: string, bookUrl: string): Promise<BookInfo> {
    const result = await this.execute(sourceCode, 'bookInfo', [bookUrl]);
    return result as BookInfo;
  }

  async chapterList(sourceCode: string, tocUrl: string): Promise<ChapterItem[]> {
    const result = await this.execute(sourceCode, 'chapterList', [tocUrl]);
    const list = extractArray<ChapterItem>(result);
    const splitted = splitMergedChapters(list);
    if (splitted.length > 0) {
      hilog.info(DOMAIN, TAG, 'chapterList first item: name=%s url=%s', splitted[0].name || '(empty)', splitted[0].url || '(empty)');
    }
    return splitted;
  }

  async chapterContent(sourceCode: string, chapterUrl: string): Promise<string> {
    const result = await this.execute(sourceCode, 'chapterContent', [chapterUrl]);
    return typeof result === 'string' ? result : String(result);
  }
}

/**
 * 从书源返回值中提取数组 — 兼容多种格式：
 * 1. 直接数组：[{name, url}, ...]
 * 2. 对象包含数组：{data: [...], total: 100}
 * 3. JSON 字符串："[...]" 或 "{\"data\":[...]}"
 * 4. 字符串（非JSON）：返回空
 */
export function extractArray<T>(result: Object): T[] {
  // 1. 直接数组
  if (Array.isArray(result)) {
    hilog.info(DOMAIN, TAG, 'extractArray: direct array, len=%d', (result as T[]).length);
    return result as T[];
  }
  // 2. 对象包含数组
  if (result && typeof result === 'object') {
    const obj = result as Record<string, Object>;
    const keys = Object.keys(obj);
    hilog.info(DOMAIN, TAG, 'extractArray: object keys=%s', keys.join(','));
    for (const key of keys) {
      if (Array.isArray(obj[key])) {
        hilog.info(DOMAIN, TAG, 'extractArray: found array at key=%s, len=%d', key, (obj[key] as T[]).length);
        return obj[key] as T[];
      }
    }
  }
  // 3. JSON 字符串
  if (typeof result === 'string') {
    hilog.info(DOMAIN, TAG, 'extractArray: string, len=%d head=%s', result.length, result.substring(0, 80));
    try {
      const parsed: Object = JSON.parse(result);
      if (Array.isArray(parsed)) {
        hilog.info(DOMAIN, TAG, 'extractArray: parsed string → array, len=%d', (parsed as T[]).length);
        return parsed as T[];
      }
      if (parsed && typeof parsed === 'object') {
        const obj = parsed as Record<string, Object>;
        const keys = Object.keys(obj);
        hilog.info(DOMAIN, TAG, 'extractArray: parsed string → object keys=%s', keys.join(','));
        for (const key of keys) {
          if (Array.isArray(obj[key])) {
            hilog.info(DOMAIN, TAG, 'extractArray: found array at key=%s, len=%d', key, (obj[key] as T[]).length);
            return obj[key] as T[];
          }
        }
      }
    } catch (e) { hilog.warn(DOMAIN, TAG, 'extractArray: JSON.parse failed'); }
  }
  hilog.warn(DOMAIN, TAG, 'extractArray: no array found, returning empty');
  return [];
}

/**
 * 拆分合并格式的章节列表 — 兼容多种书源返回格式。
 *
 * 已知场景：
 * 1. 标准格式：[{name:"第1章",url:"u1"},{name:"第2章",url:"u2"}] → 直接返回
 * 2. 单元素合并：[{name:"第1章\n第2章",url:"u1\nu2"}] → 拆分为多条
 * 3. 多元素部分合并：[{name:"a\nb",url:"u1\nu2"},{name:"c",url:"u3"}] → 逐个拆分
 * 4. 对象含合并：{data:[{name:"a\nb",url:"u1\nu2"}]} → 由 extractArray 提取后再拆分
 *
 * 纯函数，可测试。
 */
export function splitMergedChapters(list: ChapterItem[]): ChapterItem[] {
  if (list.length === 0) return [];
  const result: ChapterItem[] = [];
  for (const item of list) {
    if (!item.name || !item.url) {
      result.push(item);
      continue;
    }
    if (item.name.includes('\n') && item.url.includes('\n')) {
      const names = item.name.split('\n').filter((s: string) => s.trim().length > 0);
      const urls = item.url.split('\n').filter((s: string) => s.trim().length > 0);
      if (names.length > 1 && names.length === urls.length) {
        for (let i = 0; i < names.length; i++) {
          result.push({ name: names[i].trim(), url: urls[i].trim() });
        }
        continue;
      }
    }
    result.push(item);
  }
  if (result.length !== list.length) {
    hilog.info(DOMAIN, TAG, 'splitMergedChapters: %d → %d chapters', list.length, result.length);
  }
  return result;
}