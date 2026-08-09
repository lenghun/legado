import type { BookSourceEngine } from './BookSourceEngine';

/**
 * BridgeObject — proxy object exposed to WebView JS.
 * JS calls bridgeRequest/notifyReady/resolveResult/resolveError;
 * ArkTS processes async and sends results back via runJavaScript.
 * Extracted from BookSourceEngine for single-responsibility files.
 */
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
