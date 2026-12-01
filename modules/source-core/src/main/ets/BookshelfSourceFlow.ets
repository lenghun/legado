/**
 * 每本书最多保留多少个"源→书URL"映射。
 * 50 = 活跃源 + 最多 49 个备选：只保留防爆上限，load 不做破坏性裁剪。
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
