// 由 entry 与 ohosTest 的实际 import 生成；新增使用点时同步补充，避免整包 export *。
export { FileLogger } from './src/main/ets/FileLogger';
export { MAX_SOURCES_PER_BOOK, keepBookSourceKeys, KEEPALIVE_TONE_HZ, keepaliveHalfPeriod, shouldReleaseBackgroundTask } from './src/main/ets/MaintenanceFlow';
export { MEM_SLIM_KEEP_CHAPTERS, MEM_SLIM_KEEP_TOCS, configureMemorySlimmer, slimMemory } from './src/main/ets/MemorySlimmer';
export { NativeMemSnapshot, VMMemSnapshot, MemLimitSnapshot, formatMemDetailLine, formatMemVMLine, formatCpuLine, buildMemLimitReport } from './src/main/ets/MemWatermark';
export { Storage } from './src/main/ets/Storage';
export { TimerRegistry } from './src/main/ets/TimerRegistry';
