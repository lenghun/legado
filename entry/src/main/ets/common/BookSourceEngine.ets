import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { classifyBridgeUrl, parseBridgeId, parseBridgeData } from './BridgeProtocol';
import { httpFetch, httpBatchGet } from './HttpHelper';
import { ArkBookSourceEngine } from './ArkBookSourceEngine';
import { BookItem, BookInfo, ChapterItem, BookSource, PendingRequest } from './BookSourceTypes';
import { extractArray, splitMergedChapters } from './SourceFormatCompat';
import type { IBookSourceEngine } from './IBookSourceEngine';
import { decideWebviewAction, ENABLE_WEBVIEW_IDLE_RELEASE, WEBVIEW_IDLE_RELEASE_MS } from './WebviewLifecycleFlow';

export { BookItem, BookInfo, ChapterItem, BookSource } from './BookSourceTypes';
export { extractArray, splitMergedChapters } from './SourceFormatCompat';
export type { IBookSourceEngine } from './IBookSourceEngine';

const TAG = 'BookSourceEngine';
const DOMAIN = 0x9901;

/**
 * 2026-11-05 L4：规则引擎已迁到 ArkTS（ArkBookSourceEngine），WebView 不再是必需。
 * 开关保留一天用于灰度/回退；关掉即回到 bridge.html 路径。
 */
export const USE_ARK_ENGINE: boolean = true;

export class BookSourceEngine implements IBookSourceEngine {
  private ark: ArkBookSourceEngine = new ArkBookSourceEngine();

  private static instance: BookSourceEngine | null = null;
  private controller: webview.WebviewController = new webview.WebviewController();
  private ready: boolean = false;
  private readyPromise: Promise<void>;
  private pendingRequests: Map<number, PendingRequest> = new Map();
  private requestId: number = 0;
  // 2026-11-03 方案B：WebView 生命周期（按需挂载 + 空闲释放）
  private attached: boolean = false;      // controller 是否绑定到活着的 Web 组件
  private inflight: number = 0;           // 在飞请求数：>0 严禁释放
  private idleTimerId: number = -1;       // 空闲释放定时器
  private lastActivityTs: number = Date.now();
  private onMountRequest: (() => void) | null = null;
  private onUnmountRequest: (() => void) | null = null;
  // 熔断：懒挂载后若紧接着的请求失败，说明"重建后桥没起来"，立即回退常驻，避免持续失败
  private releaseDisabled: boolean = false;

  private constructor() {
    this.readyPromise = this.init();
    // 10s超时reject仅作健康信号：无消费者时标记为已处理，避免进程级unhandled rejection；
    // 真实消费方（await this.readyPromise）仍会正常捕获超时错误
    this.readyPromise.catch(() => {
    });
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

  /** MainPage 注册挂载/卸载钩子（UI 侧真正执行 Web 组件的增删） */
  setMountHooks(onMount: () => void, onUnmount: () => void): void {
    this.onMountRequest = onMount;
    this.onUnmountRequest = onUnmount;
  }

  /** Web 组件挂上了（onControllerAttached 后调用）：重新武装"桥就绪"等待 */
  markAttached(): void {
    this.attached = true;
    this.ready = false;
    this.rearmReadyWait();
    hilog.info(DOMAIN, TAG, 'webview attached');
  }

  /** Web 组件卸掉了：清就绪状态与定时器，避免"以为还挂着" */
  markDetached(): void {
    this.attached = false;
    this.ready = false;
    this.cancelIdleRelease();
    hilog.info(DOMAIN, TAG, 'webview detached');
  }

  isAttached(): boolean { return this.attached; }
  getInflightCount(): number { return this.inflight; }

  /**
   * 确保 Web 组件在位且桥就绪；不在位则请上层挂载并等就绪。
   * 这是方案B的关键：所有请求进来先过这道门，卸载期间到达的请求不会失败，只是多等一次握手。
   */
  private async ensureMounted(): Promise<boolean> {
    const action = decideWebviewAction(this.attached, this.ready, this.inflight, 0, 0);
    const mountedNow: boolean = action === 'mount';
    if (mountedNow) {
      this.cancelIdleRelease();
      this.rearmReadyWait();
      if (this.onMountRequest) { this.onMountRequest(); }
      hilog.info(DOMAIN, TAG, 'webview mount requested (lazy)');
    }
    await this.readyPromise;
    return mountedNow;
  }

  /**
   * 熔断：懒挂载后请求仍失败 → 本次会话不再释放 WebView（回退到"常驻"旧行为），
   * 同时立刻重新挂上，避免下一个请求继续踩空。宁可多占 60MB，也不能让搜索/换章挂掉。
   */
  private disableReleaseForever(reason: string): void {
    if (this.releaseDisabled) { return; }
    this.releaseDisabled = true;
    this.cancelIdleRelease();
    hilog.error(DOMAIN, TAG, 'idle-release CIRCUIT BREAKER: %s — WebView stays mounted for this session', reason);
    if (!this.attached && this.onMountRequest) { this.onMountRequest(); }
  }

  private rearmReadyWait(): void {
    this.readyPromise = this.init();
    // 无消费者时也要吞掉超时 reject，避免进程级 unhandled rejection
    this.readyPromise.catch(() => {
    });
  }

  private beginRequest(): void {
    this.inflight++;
    this.lastActivityTs = Date.now();
    this.cancelIdleRelease();
  }

  private endRequest(): void {
    if (this.inflight > 0) { this.inflight--; }
    this.lastActivityTs = Date.now();
    if (this.inflight === 0) { this.scheduleIdleRelease(); }
  }

  private scheduleIdleRelease(): void {
    if (!ENABLE_WEBVIEW_IDLE_RELEASE || this.releaseDisabled || this.idleTimerId !== -1) { return; }
    this.idleTimerId = setTimeout(() => {
      this.idleTimerId = -1;
      const idleMs = Date.now() - this.lastActivityTs;
      const action = decideWebviewAction(this.attached, this.ready, this.inflight, idleMs, WEBVIEW_IDLE_RELEASE_MS);
      if (action !== 'release') { return; }
      hilog.info(DOMAIN, TAG, 'webview idle %dms → release (render 进程可回收)', idleMs);
      this.ready = false;
      this.attached = false;
      if (this.onUnmountRequest) { this.onUnmountRequest(); }
    }, WEBVIEW_IDLE_RELEASE_MS) as number;
  }

  private cancelIdleRelease(): void {
    if (this.idleTimerId !== -1) { clearTimeout(this.idleTimerId); this.idleTimerId = -1; }
  }

  setController(controller: webview.WebviewController): void {
    this.controller = controller;
  }

  setReady(): void {
    this.ready = true;
  }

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

    onConsoleMessage(message: string): void {
    hilog.info(DOMAIN, TAG, 'console: %s', message.substring(0, 200));
  }

  async fetchUrl(url: string, method: string, body: string, headersStr: string): Promise<string> {
    return httpFetch(url, method, body, headersStr);
  }

  async execute(sourceCode: string, functionName: string, args: Object[]): Promise<Object> {
    // 方案B：Web 组件可能已被空闲释放，这里按需挂载并等桥就绪
    const lazyMounted: boolean = await this.ensureMounted();
    this.beginRequest();
    const argsJson = JSON.stringify(args);
    const isLegado = sourceCode.trimStart().startsWith('{');
    const jsFunc = isLegado
      ? `window._executeLegadoSource(${JSON.stringify(sourceCode)},${JSON.stringify(functionName)},${JSON.stringify(argsJson)})`
      : `window._executeSource(${JSON.stringify(sourceCode)},${JSON.stringify(functionName)},${JSON.stringify(argsJson)})`;
    hilog.info(DOMAIN, TAG, 'execute: %s (%s), args=%s', functionName, isLegado ? 'Legado' : 'Tauri', argsJson);

    return new Promise<Object>((resolve, reject) => {
      const id = ++this.requestId;
      // 超时兜底在 webview 内（bridge.html _withExecTimeout，30s 从实际执行起算，
      // 排队未执行不计时）。app 侧不再有 setTimeout：pendingRequests 仅由
      // bridge://result / bridge://error 回调清理，webview 超时会走 error 通道 reject。
      this.pendingRequests.set(id, {
        resolve: (result: string) => {
          this.endRequest();
          hilog.info(DOMAIN, TAG, 'execute OK: %s, resultLen=%d', functionName, result.length);
          try {
            resolve(JSON.parse(result));
          } catch {
            resolve(result);
          }
        },
        reject: (error: Error) => {
          this.endRequest();
          if (lazyMounted) { this.disableReleaseForever('first request after lazy mount failed: ' + error.message); }
          hilog.error(DOMAIN, TAG, 'execute ERR: %s', error.message);
          reject(error);
        },
      });

      const js = [
        jsFunc + '.then(function(r){var i=document.createElement("iframe");i.style.display="none";i.src="bridge://result?id=' + id + '&data="+encodeURIComponent(r);document.body.appendChild(i);setTimeout(function(){if(i.parentNode)i.parentNode.removeChild(i);},500);})',
        '.catch(function(e){var i=document.createElement("iframe");i.style.display="none";i.src="bridge://error?id=' + id + '&data="+encodeURIComponent(e.message||String(e));document.body.appendChild(i);setTimeout(function(){if(i.parentNode)i.parentNode.removeChild(i);},500);});',
      ].join('');

      this.controller.runJavaScript(js).catch((e: Error) => {
        this.pendingRequests.delete(id);
        this.endRequest();
        if (lazyMounted) { this.disableReleaseForever('runJavaScript failed after lazy mount: ' + e.message); }
        reject(e);
      });
    });
  }

  async search(sourceCode: string, keyword: string, page: number = 1): Promise<BookItem[]> {
    if (USE_ARK_ENGINE) { return this.ark.search(sourceCode, keyword, page); }
    const result = await this.execute(sourceCode, 'search', [keyword, page]);
    return extractArray<BookItem>(result);
  }

  async bookInfo(sourceCode: string, bookUrl: string): Promise<BookInfo> {
    if (USE_ARK_ENGINE) { return this.ark.bookInfo(sourceCode, bookUrl); }
    const result = await this.execute(sourceCode, 'bookInfo', [bookUrl]);
    return result as BookInfo;
  }

  async chapterList(sourceCode: string, tocUrl: string): Promise<ChapterItem[]> {
    if (USE_ARK_ENGINE) { return splitMergedChapters(await this.ark.chapterList(sourceCode, tocUrl)); }
    const result = await this.execute(sourceCode, 'chapterList', [tocUrl]);
    const list = extractArray<ChapterItem>(result);
    return splitMergedChapters(list);
  }

  async chapterContent(sourceCode: string, chapterUrl: string): Promise<string> {
    if (USE_ARK_ENGINE) { return this.ark.chapterContent(sourceCode, chapterUrl); }
    const result = await this.execute(sourceCode, 'chapterContent', [chapterUrl]);
    return typeof result === 'string' ? result : String(result);
  }
}