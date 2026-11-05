import { ContentCache } from './ContentCache';
import { LocalBookManager } from './LocalBookManager';
import { TTSManager } from './TTSManager';
import { CHAPTER_CACHE_MAX, INDEX_CACHE_MAX } from './CacheTrimFlow';
import { FileLogger } from './FileLogger';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'MemorySlimmer';
const DOMAIN = 0x9905;

/**
 * 低风险内存瘦身（D6：内存水位预警必须伴随处置，否则只是"留下遗言"）。
 *
 * 只清「可重建」的东西，绝不动播放链路：
 * - ContentCache：章节正文/目录二级缓存，清了回落本地文件或网络；
 * - LocalBookManager：按章缓存/索引缓存按插入序削到上限，当前书最近章节在尾部不会被删；
 * - TTSManager.clearPreload()：只清"下一页预读队列"，当前正在播的 chunks 不受影响
 *   （丢了下一次翻页会重新预读）。
 *
 * 三步各自 try/catch：一步失败不影响其余，也不影响最后那次 flushNow。
 * 所有单例都是懒加载（getInstance 只 new 空对象），在 AbilityStage 阶段调用安全。
 */
export function slimMemory(reason: string): void {
  try {
    ContentCache.getInstance().clearAll();
    safeLog(`[slim] ${reason} → ContentCache.clearAll ok`);
  } catch (e) {
    safeLog(`[slim] ${reason} → ContentCache.clearAll failed: ${String(e)}`);
  }
  try {
    LocalBookManager.getInstance().trimCaches(CHAPTER_CACHE_MAX, INDEX_CACHE_MAX);
    safeLog(`[slim] ${reason} → LocalBookManager.trimCaches ok (${CHAPTER_CACHE_MAX}/${INDEX_CACHE_MAX})`);
  } catch (e) {
    safeLog(`[slim] ${reason} → LocalBookManager.trimCaches failed: ${String(e)}`);
  }
  try {
    TTSManager.getInstance().clearPreload();
    safeLog(`[slim] ${reason} → TTSManager.clearPreload ok (playback untouched)`);
  } catch (e) {
    safeLog(`[slim] ${reason} → TTSManager.clearPreload failed: ${String(e)}`);
  }
}

function safeLog(message: string): void {
  try {
    FileLogger.getInstance().log(TAG, message);
  } catch (e) {
    hilog.error(DOMAIN, TAG, 'safeLog failed: %s', String(e));
  }
}
