/**
 * MemWatermark.ets — 内存水印心跳纯函数（21号崩溃取证①）
 *
 * 背景: 2026-11-01 13:37 听书进程被系统SIGKILL，日志8秒空窗零证词（onDestroy未执行）。
 * 心跳从"rss/pss/vss三个总量"升级为"分布+JS堆+配额对比+CPU"全景，
 * rss超配额80%即CRITICAL预警——低内存被杀的提前哨兵。
 *
 * 约定: hidebug各字段均为bigint(KB)，调用方Number()转number后传入；
 * 本文件零系统能力依赖，纯字符串拼接/数值比较，供UT直测。
 * 设计: _briefs/21_crashforensics.md §A
 */

/** native内存7字段快照（getAppNativeMemInfo，KB）——分布定位泄漏类型（dirty涨=写多，clean涨=映射多） */
export interface NativeMemSnapshot {
  pss: number;
  vss: number;
  rss: number;
  sharedDirty: number;
  privateDirty: number;
  sharedClean: number;
  privateClean: number;
}

/** JS堆3字段快照（getAppVMMemoryInfo，KB）——JS侧泄漏看这行 */
export interface VMMemSnapshot {
  totalHeap: number;
  heapUsed: number;
  allArraySize: number;
}

/** 系统配额4字段快照（getAppMemoryLimit，KB） */
export interface MemLimitSnapshot {
  rssLimit: number;
  vssLimit: number;
  vmHeapLimit: number;
  vmTotalHeapSize: number;
}

/** 配额报告：日志行 + 是否走CRITICAL通道（超80%配额预警） */
export interface MemLimitReport {
  line: string;
  critical: boolean;
}

/** [memDetail] native 7字段分布行 */
export function formatMemDetailLine(n: NativeMemSnapshot): string {
  return `[memDetail] native: pss=${n.pss}KB vss=${n.vss}KB rss=${n.rss}KB sharedDirty=${n.sharedDirty}KB privateDirty=${n.privateDirty}KB sharedClean=${n.sharedClean}KB privateClean=${n.privateClean}KB`;
}

/** [memVM] JS堆3字段行 */
export function formatMemVMLine(v: VMMemSnapshot): string {
  return `[memVM] jsHeap: total=${v.totalHeap}KB used=${v.heapUsed}KB allArray=${v.allArraySize}KB`;
}

/** [cpu] 应用+系统CPU行——CPU尖刺也是被杀前兆 */
export function formatCpuLine(appCpu: number, sysCpu: number): string {
  return `[cpu] app=${appCpu}% system=${sysCpu}%`;
}

/**
 * rss≥配额80%判定（低内存被杀提前预警阈值）。
 * 边界: 恰好80%算超（预警宁早勿晚）；配额无效(≤0)或取值失败(rss<0)一律不误报。
 */
export function isRssOverThreshold(rss: number, rssLimit: number): boolean {
  if (rssLimit <= 0 || rss < 0) {
    return false;
  }
  return rss * 100 >= rssLimit * 80;
}

/**
 * [memLimit] 配额行+预警判定——超80%时行内追加CRITICAL标记并置critical=true，
 * 调用方据此走logCritical通道；真要"死前不丢"必须再显式 flushNow()（2026-11-02 日志降压后
 * logCritical 是 50ms 合并落盘，不再同步写盘）。
 */
export function buildMemLimitReport(l: MemLimitSnapshot, rss: number): MemLimitReport {
  const over = isRssOverThreshold(rss, l.rssLimit);
  const line = `[memLimit] rssLimit=${l.rssLimit}KB vssLimit=${l.vssLimit}KB vmHeapLimit=${l.vmHeapLimit}KB vmTotalHeap=${l.vmTotalHeapSize}KB rss=${rss}KB`
    + (over ? ' — CRITICAL: rss已达配额80%+，低内存被杀前兆' : '');
  const report: MemLimitReport = { line: line, critical: over };
  return report;
}
