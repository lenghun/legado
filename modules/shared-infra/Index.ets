// 由 entry 与 ohosTest 的实际 import 生成；新增使用点时同步补充，避免整包 export *。
export { FileLogger, LogStats } from './src/main/ets/FileLogger';
export { formatLogSize, isLogFileName } from './src/main/ets/MaintenanceFlow';
export { MEM_SLIM_KEEP_CHAPTERS, MEM_SLIM_KEEP_TOCS, configureMemorySlimmer, slimMemory } from './src/main/ets/MemorySlimmer';
export { NativeMemSnapshot, VMMemSnapshot, MemLimitSnapshot, formatMemDetailLine, formatMemVMLine, formatCpuLine, buildMemLimitReport } from './src/main/ets/MemWatermark';
export { Storage } from './src/main/ets/Storage';
export { TimerRegistry } from './src/main/ets/TimerRegistry';
export { ThemeColors, THEME_DARK, THEME_KEY_PRESET, THEME_KEY_BG, THEME_KEY_TEXT,
  normalizePreset, normalizeHexColor, resolveColors, isLightTheme,
  presetColors, presetIds, presetLabel } from './src/main/ets/ThemeSpec';
export { BackupPayload, BACKUP_FORMAT_VERSION, BACKUP_FILE_PREFIX, BACKUP_LAST_DATE_KEY,
  BACKUP_AUTO_KEY, BACKUP_KEEP_COUNT, BACKUP_SOURCE_FILE, BACKUP_BOOKSHELF_KEY, BACKUP_ONLINE_KEY,
  isBackupSettingKey, backupFileName, isBackupFileName, backupDateFromName, shouldAutoBackup,
  pruneBackupNames, serializeBackup, parseBackup, backupSummary, bookshelfCount,
  onlineVoiceEnabled } from './src/main/ets/ConfigBackup';
