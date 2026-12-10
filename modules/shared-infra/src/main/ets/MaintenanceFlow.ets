/**
 * MaintenanceFlow.ets — 存储与日志卫生相关的纯函数。
 * 处理历史 preferences 死键和日志滚动，供 Storage、FileLogger 与 Node UT 复用。
 */

/**
 * 历史版本遗留的 preferences 键前缀。
 * 搜索缓存、换源候选缓存在 v2.3.0 换源重构后已无任何代码引用（grep 零命中），
 * 但它们还躺在 preferences 里，每次 put/flush 都要被全量重写一遍。
 */
const LEGACY_PREF_PREFIXES: string[] = ['search_cache_', 'switch_source_cache_'];

/** 完全匹配的历史键（非前缀型） */
const LEGACY_PREF_KEYS: string[] = ['search_cache_index'];

export function isLegacyPrefKey(key: string): boolean {
  for (let i = 0; i < LEGACY_PREF_KEYS.length; i++) {
    if (key === LEGACY_PREF_KEYS[i]) { return true; }
  }
  for (let i = 0; i < LEGACY_PREF_PREFIXES.length; i++) {
    if (key.startsWith(LEGACY_PREF_PREFIXES[i])) { return true; }
  }
  return false;
}

/** 从 preferences 全量键里挑出该清理的历史键（保持传入顺序，便于日志核对） */
export function pickLegacyPrefKeys(keys: string[]): string[] {
  const doomed: string[] = [];
  for (let i = 0; i < keys.length; i++) {
    if (isLegacyPrefKey(keys[i])) { doomed.push(keys[i]); }
  }
  return doomed;
}

/** 单个日志文件是否该滚动（>= 上限就滚，避免"刚好等于"时继续追加） */
export function shouldRotateLog(sizeBytes: number, maxBytes: number): boolean {
  if (maxBytes <= 0) { return false; }
  return sizeBytes >= maxBytes;
}

/**
 * 是否本 App 的日志文件（含滚动副本 app_YYYYMMDD.log.1 / .2）。
 * 「清空日志」按这个名字前缀删，同目录还有在线 TTS 的音频暂存，不能按扩展名乱删。
 */
export function isLogFileName(name: string): boolean {
  return name.startsWith('app_') && name.indexOf('.log') >= 0;
}

/** 日志占用的人类可读文本（统计口径与清空提示共用，避免两处各算一套） */
export function formatLogSize(bytes: number): string {
  if (!(bytes > 0)) { return '0 B'; }
  if (bytes < 1024) { return `${bytes} B`; }
  const kb = bytes / 1024;
  if (kb < 1024) { return `${kb.toFixed(1)} KB`; }
  return `${(kb / 1024).toFixed(1)} MB`;
}
