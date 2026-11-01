import { AbilityStage, AbilityConstant } from '@kit.AbilityKit';
import { hilog, hidebug } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from '../common/FileLogger';

const DOMAIN = 0x9900;
const TAG = 'MyAbilityStage';

/**
 * 21号崩溃取证③：系统内存分级预警（module.json5 module.srcEntry 指向本文件）。
 * 系统杀进程前会先给 onMemoryLevel 分级回调——这是最接近死因的证词
 * （SIGKILL 不走 onDestroy，CRITICAL 级别是落盘的最后机会）。
 * 注: 本类先于 EntryAbility.onCreate 加载，FileLogger 未 init 前日志静默丢弃不崩溃。
 */
export default class MyAbilityStage extends AbilityStage {
  onCreate(): void {
    hilog.info(DOMAIN, TAG, 'MyAbilityStage onCreate');
    FileLogger.getInstance().log(TAG, 'MyAbilityStage onCreate');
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
        FileLogger.getInstance().flushNow();
      } else {
        FileLogger.getInstance().log(TAG, `[memLevel] level=${level}`);
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'onMemoryLevel failed: %s', String(e));
    }
  }
}
