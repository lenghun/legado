import { AbilityStage, AbilityConstant } from '@kit.AbilityKit';
import { hilog, hidebug } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from '@audiobook/shared-infra';
import { slimMemory, configureMemorySlimmer, MEM_SLIM_KEEP_CHAPTERS, MEM_SLIM_KEEP_TOCS } from '@audiobook/shared-infra';
import { ContentCache } from '../common/reader/ContentCache';
import { LocalBookManager } from '../common/bookshelf/LocalBookManager';
import { TTSManager } from '@audiobook/playback-adapter';
import { CHAPTER_CACHE_MAX, INDEX_CACHE_MAX } from '../common/platform/CacheTrimFlow';

const DOMAIN = 0x9900;
const TAG = 'MyAbilityStage';

/**
 * 21号崩溃取证③：系统内存分级预警（module.json5 module.srcEntry 指向本文件）。
 * 系统杀进程前会先给 onMemoryLevel 分级回调——这是最接近死因的证词
 * （SIGKILL 不走 onDestroy，CRITICAL 级别是落盘的最后机会）。
 * 注: 本类先于 EntryAbility.onCreate 加载，FileLogger 未 init 前日志静默丢弃不崩溃。
 *
 * C1（2026-11-01 13:37 被系统 SIGKILL，日志留 8 秒空窗）：只留遗言不动手不合适。
 * CRITICAL 分支现在补一组"低风险降级"动作——只清可重建的缓存，绝不动播放链路。
 */
export default class MyAbilityStage extends AbilityStage {
  onCreate(): void {
    hilog.info(DOMAIN, TAG, 'MyAbilityStage onCreate');
    FileLogger.getInstance().log(TAG, 'MyAbilityStage onCreate');
    // 应用壳组装：shared-infra 只知道"有三个动作"，具体清哪些业务缓存由这里注入
    configureMemorySlimmer(
      (): void => { ContentCache.getInstance().trim(MEM_SLIM_KEEP_CHAPTERS, MEM_SLIM_KEEP_TOCS); },
      (): void => { LocalBookManager.getInstance().trimCaches(CHAPTER_CACHE_MAX, INDEX_CACHE_MAX); },
      (): void => { TTSManager.getInstance().clearPreload(); });
  }

  onMemoryLevel(level: AbilityConstant.MemoryLevel): void {
    // 前台CRITICAL(2)与后台BACKGROUND_CRITICAL(6)都是杀进程前兆 → logCritical+flushNow死前留证；
    // 其余级别（LOW=1等）普通log留痕即可
    try {
      const isCritical = level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_CRITICAL
        || level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_BACKGROUND_CRITICAL;
      if (isCritical) {
        let rss: number = -1;
        try {
          rss = Number(hidebug.getAppNativeMemInfo().rss); // bigint(KB) → number
        } catch (e) {
          FileLogger.getInstance().log(TAG, `[memLevel] getAppNativeMemInfo failed: ${String(e)}`);
        }
        FileLogger.getInstance().logCritical(TAG, `[memLevel] CRITICAL level=${level} rss=${rss}KB`);
        // 顺序很重要：先把"系统已到 CRITICAL"这条遗言同步落盘，再动任何缓存。
        // 后面的降级动作哪怕把进程搞崩，这条证词也已经写到文件里了。
        FileLogger.getInstance().flushNow();

        // C1: 在留证之后做低风险降级。为什么不把所有动作塞进一个 try：
        // 三步之间必须互不牵连——清缓存失败不能阻止 trim，trim 失败也不能阻止最后那次落盘，
        // 否则内存告警路径会退化成"一步出错全不做"，还不如不做。
        this.trimLowRiskCaches();

        // 动作结果（成功/失败）最后再落一次盘：死前最后几行要能回答"这轮到底动了什么"。
        FileLogger.getInstance().flushNow();
      } else {
        FileLogger.getInstance().log(TAG, `[memLevel] level=${level}`);
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'onMemoryLevel failed: %s', String(e));
    }
  }

  /**
   * 低风险降级：只清"可重建"的内存缓存，绝不动播放中的 chunk。
   * 为什么初始化顺序安全（本类早于 EntryAbility.onCreate 执行）：
   * - ContentCache / LocalBookManager 都是懒加载单例，getInstance() 只 new 空对象，不碰 prefs/fileIo；
   *   ContentCache.clearAll() 落盘走 Storage.putFile，Storage 未 init 时内部有 ctx 判空直接 return；
   *   LocalBookManager.trimCaches() 只操作内存 Map，不做任何文件 IO。
   * - FileLogger 未 init 时 log/flushNow 会在 filesDir 为空时静默返回，因此这里最坏是少几行日志，不会崩。
   */
  private trimLowRiskCaches(): void {
    // 2026-11-05：瘦身动作抽到 MemorySlimmer（与 AVSessionManager 的 rss80% 预警共用一份），
    // 三步各自 try/catch，一步失败不影响其余。
    slimMemory('memLevel');
  }

  /**
   * 内存告警路径的日志必须自身不抛：FileLogger 未 init 时静默丢弃是设计行为（不崩），
   * 但万一日志本身抛异常，也不能让它中断后续降级动作或取证——所以再兜一层 hilog。
   */
  private safeLog(message: string): void {
    try {
      FileLogger.getInstance().log(TAG, message);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'safeLog failed: %s', String(e));
    }
  }
}
