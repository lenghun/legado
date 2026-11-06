/**
 * MaintenanceFlow.ets — 存储卫生相关的纯函数（2026-11-02 内存/存储审计）
 *
 * 为什么抽成纯函数文件：手机实测发现 preferences 660KB 里 357KB 是历史死键，
 * 书架单本 59KB（94 个源的 URL 全存着），日志 3 天 11.8MB 无上限。
 * 这几条都要在启动/写入路径上执行，不能只靠人肉 review，所以判定逻辑放这里供 node UT 直测。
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

/**
 * 每本书最多保留多少个"源→书URL"映射。
 * 50 = 活跃源 + 最多 49 个备选：一本书在 194 个启用源里命中几十个是常态，
 * 裁到 4 会让用户"几十个书源莫名其妙消失"（真机反馈），只保留防爆上限。
 */
export const MAX_SOURCES_PER_BOOK: number = 50;

/**
 * 算出书架上该保留哪些源（顺序 = 活跃源优先，其后按"最近加入"倒序）。
 * 只返回 key 列表，具体 Record 的裁剪由调用方做，保证纯函数零副作用。
 */
export function keepBookSourceKeys(sourceUrls: string[], activeSourceUrl: string, keep: number): string[] {
  if (keep <= 0) { return []; }
  const kept: string[] = [];
  if (activeSourceUrl !== '' && sourceUrls.indexOf(activeSourceUrl) >= 0) {
    kept.push(activeSourceUrl);
  }
  for (let i = sourceUrls.length - 1; i >= 0 && kept.length < keep; i--) {
    const url: string = sourceUrls[i];
    if (kept.indexOf(url) < 0) { kept.push(url); }
  }
  return kept;
}

/** 保活音目标频率（Hz）：远低于人耳可闻域，只为了让系统判定"有有效播放" */
export const KEEPALIVE_TONE_HZ: number = 40;

/**
 * 算出方波的半周期（样本数）。
 * 2026-11-02 审计：旧实现把半周期写死 400 样本，但保活 renderer 实际跑 44100Hz
 * → 真实频率 110.25Hz（注释却写 40Hz）。按采样率反推，参数才和注释一致。
 */
export function keepaliveHalfPeriod(sampleRate: number, hz: number): number {
  if (sampleRate <= 0 || hz <= 0) { return 1; }
  const half = Math.round(sampleRate / hz / 2);
  return half > 0 ? half : 1;
}

/** 暂停后多久释放长时任务配额（毫秒）。docs/design/15 §6.5 已声明"暂停不释放"是权衡，这里是超时兜底 */
export const BG_RELEASE_IDLE_MS: number = 10 * 60 * 1000;

/** 暂停态是否已超过空闲阈值、该释放后台任务了 */
export function shouldReleaseBackgroundTask(pausedMs: number, thresholdMs: number): boolean {
  if (thresholdMs <= 0) { return false; }
  return pausedMs >= thresholdMs;
}

/** 单个日志文件是否该滚动（>= 上限就滚，避免"刚好等于"时继续追加） */
export function shouldRotateLog(sizeBytes: number, maxBytes: number): boolean {
  if (maxBytes <= 0) { return false; }
  return sizeBytes >= maxBytes;
}
