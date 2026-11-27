import { FileLogger } from './FileLogger';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'MemorySlimmer';
const DOMAIN = 0x9905;

/** 低内存时保留的章节/目录数量：够支撑"接着上次读"，又不占内存 */
export const MEM_SLIM_KEEP_CHAPTERS = 8;
export const MEM_SLIM_KEEP_TOCS = 3;

export type MemorySlimAction = () => void;

let trimContentAction: MemorySlimAction | null = null;
let trimLocalAction: MemorySlimAction | null = null;
let clearPreloadAction: MemorySlimAction | null = null;

/**
 * 由应用壳注入三个清理动作。
 * 为什么不直接 import ContentCache/LocalBookManager/TTSManager：本模块在 shared-infra 最底层，
 * 直接依赖会让基础设施反向依赖业务；注入后仍只清可重建缓存，不动正在播放的 chunks。
 */
export function configureMemorySlimmer(trimContent: MemorySlimAction, trimLocal: MemorySlimAction,
  clearPreload: MemorySlimAction): void {
  trimContentAction = trimContent;
  trimLocalAction = trimLocal;
  clearPreloadAction = clearPreload;
}

export function slimMemory(reason: string): void {
  runAction(reason, 'ContentCache.trim', trimContentAction);
  runAction(reason, 'LocalBookManager.trimCaches', trimLocalAction);
  runAction(reason, 'TTSManager.clearPreload', clearPreloadAction);
}

function runAction(reason: string, name: string, action: MemorySlimAction | null): void {
  try {
    if (action) {
      action();
      safeLog(`[slim] ${reason} → ${name} ok`);
    } else {
      safeLog(`[slim] ${reason} → ${name} skipped (not configured)`);
    }
  } catch (e) {
    safeLog(`[slim] ${reason} → ${name} failed: ${String(e)}`);
  }
}

function safeLog(message: string): void {
  try {
    FileLogger.getInstance().log(TAG, message);
  } catch (e) {
    hilog.error(DOMAIN, TAG, 'safeLog failed: %s', String(e));
  }
}
