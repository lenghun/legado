/**
 * SourceRateLimiter — 书源并发限流纯函数模块
 *
 * 业界最佳实践：同一 URL 同时只允许一个请求在飞行中，
 * 避免重复请求浪费带宽和触发反爬限制。
 */

/** 内部状态：记录当前正在飞行中的 URL（key=url, value=true） */
const inFlightUrls: Map<string, boolean> = new Map<string, boolean>();

/**
 * 检查是否可以对该 URL 发起请求。
 * 如果该 URL 已有请求在飞行中，返回 false（拒绝）。
 * 首次请求返回 true（允许），并将 URL 加入飞行集合。
 *
 * @param url 请求的 URL
 * @returns true = 允许请求，false = 已有重复请求在飞行中
 */
export function canRequest(url: string): boolean {
  if (inFlightUrls.has(url)) {
    return false;
  }
  inFlightUrls.set(url, true);
  return true;
}

/**
 * 请求完成后释放 URL 占用，允许后续请求。
 *
 * @param url 已完成的请求 URL
 */
export function releaseRequest(url: string): void {
  inFlightUrls.delete(url);
}

/**
 * 查询某 URL 是否正在飞行中（用于调试/测试）。
 *
 * @param url 请求的 URL
 * @returns true = 正在飞行中
 */
export function isInFlight(url: string): boolean {
  return inFlightUrls.has(url);
}

/**
 * 清空所有飞行记录（用于测试重置）。
 */
export function clearAllInFlight(): void {
  inFlightUrls.clear();
}
