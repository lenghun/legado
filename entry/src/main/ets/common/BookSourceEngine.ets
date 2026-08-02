import { webview } from '@kit.ArkWeb';
import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Storage } from './Storage';

const TAG = 'BookSourceEngine';
const DOMAIN = 0x9901;
const DEFAULT_UA = 'Mozilla/5.0 (Linux; Android 12; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

export interface BookItem {
  name: string;
  author: string;
  bookUrl: string;
  coverUrl: string;
  intro: string;
  lastChapter: string;
  kind: string;
}

export interface BookInfo extends BookItem {
  tocUrl: string;
}

export interface ChapterItem {
  name: string;
  url: string;
}

export interface BookSource {
  name: string;
  url: string;
  code: string;
  enabled: boolean;
  available: boolean;
  lastCheckTime: number;
}

interface PendingRequest {
  resolve: (result: string) => void;
  reject: (error: Error) => void;
}

export class BridgeObject {
  private engine: BookSourceEngine;

  constructor(engine: BookSourceEngine) {
    this.engine = engine;
  }

  // Sync method — JS calls this, ArkTS processes async, sends result via runJavaScript
  bridgeRequest(payload: string): string {
    this.engine.handleBridgeRequest(payload);
    return '';
  }

  notifyReady(): void {
    this.engine.setReady();
  }

  resolveResult(result: string): void {
    this.engine.onExecuteResult(0, result);
  }

  resolveError(errorMsg: string): void {
    this.engine.onExecuteError(0, errorMsg);
  }
}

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
    if (url.startsWith('bridge://ready')) {
      this.ready = true;
      hilog.info(DOMAIN, TAG, 'Bridge ready (URL)');
      return true;
    }

    if (url.startsWith('bridge://req?')) {
      const payload = decodeURIComponent(url.substring('bridge://req?'.length));
      this.handleBridgeRequest(payload);
      return true;
    }

    if (url.startsWith('bridge://result?')) {
      const query = url.substring('bridge://result?'.length);
      const id = this.parseBridgeId(query);
      const data = this.parseBridgeData(query);
      this.onExecuteResult(id, data);
      return true;
    }

    if (url.startsWith('bridge://error?')) {
      const query = url.substring('bridge://error?'.length);
      const id = this.parseBridgeId(query);
      const data = this.parseBridgeData(query);
      this.onExecuteError(id, data);
      return true;
    }

    return false;
  }

  private parseBridgeId(query: string): number {
    const match = query.match(/(?:^|&)id=(\d+)/);
    return match ? parseInt(match[1], 10) : 0;
  }

  private parseBridgeData(query: string): string {
    const match = query.match(/(?:^|&)data=(.*)$/);
    return match ? decodeURIComponent(match[1]) : '';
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
          this.httpBatchGet(urls).then((result: string) => {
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

  private async httpBatchGet(urls: string[]): Promise<string> {
    const results: Record<string, Object>[] = [];
    for (let i = 0; i < urls.length; i++) {
      try {
        const data = await this.fetchUrl(urls[i], 'GET', '', '{}');
        results.push({ 'ok': true, 'data': data });
      } catch {
        results.push({ 'ok': false, 'data': '' });
      }
    }
    return JSON.stringify(results);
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
    hilog.info(DOMAIN, TAG, 'fetchUrl: %s %s', method, url);
    const httpRequest = http.createHttp();
    try {
      let headers: Record<string, string> = {};
      if (headersStr && headersStr !== '{}') {
        try {
          const parsed = JSON.parse(headersStr) as Record<string, string>;
          // Filter out headers that HarmonyOS HTTP module rejects
          for (const key of Object.keys(parsed)) {
            const lower = key.toLowerCase();
            if (lower !== 'origin' && lower !== 'referer' && lower !== 'host') {
              headers[key] = parsed[key];
            }
          }
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'fetchUrl headers parse failed: %s', String(e));
        }
      }
      // Default User-Agent — some servers reject requests without it
      if (!headers['User-Agent'] && !headers['user-agent']) {
        headers['User-Agent'] = DEFAULT_UA;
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
      const result = response.result as string;
      hilog.info(DOMAIN, TAG, 'fetchUrl OK: %s, len=%d', url, result.length);
      return result;
    } catch (e) {
      const es = JSON.stringify(e).substring(0, 200);
      const et = es.includes('timeout') || es.includes('Timeout') ? 'timeout' : es.includes('DNS') || es.includes('resolve') ? 'dns' : /\b[45]\d\d\b/.test(es) ? 'http' : 'unknown';
      hilog.error(DOMAIN, TAG, 'fetchUrl FAIL [%s]: %s err=%s', et, url, es);
      return '';
    } finally {
      httpRequest.destroy();
    }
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
          hilog.info(DOMAIN, TAG, 'execute OK: %s, resultLen=%d', functionName, result.length);
          try {
            resolve(JSON.parse(result));
          } catch {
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
    return Array.isArray(result) ? result as BookItem[] : [];
  }

  async bookInfo(sourceCode: string, bookUrl: string): Promise<BookInfo> {
    const result = await this.execute(sourceCode, 'bookInfo', [bookUrl]);
    return result as BookInfo;
  }

  async chapterList(sourceCode: string, tocUrl: string): Promise<ChapterItem[]> {
    const result = await this.execute(sourceCode, 'chapterList', [tocUrl]);
    return Array.isArray(result) ? result as ChapterItem[] : [];
  }

  async chapterContent(sourceCode: string, chapterUrl: string): Promise<string> {
    const result = await this.execute(sourceCode, 'chapterContent', [chapterUrl]);
    return typeof result === 'string' ? result : String(result);
  }
}
