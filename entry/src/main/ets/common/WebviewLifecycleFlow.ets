/**
 * WebviewLifecycleFlow.ets — WebView 按需挂载/空闲释放的决策纯函数（2026-11-03 方案B）
 *
 * 背景：bridge WebView 目前随 MainPage 常驻，render 进程约 48MB + 桥接约 13MB，
 * 但真正干活只在"搜索/开书/目录/换章抓正文"这几秒。方案B = 空闲就卸、要用再挂。
 *
 * 为什么把判定抽成纯函数：挂载/释放一旦判错就是"搜索全挂"，必须能被 node UT 全覆盖，
 * 不能只靠真机点一遍。
 */

/** 总开关：出问题可一键关掉（关掉即回到"常驻"旧行为） */
export const ENABLE_WEBVIEW_IDLE_RELEASE: boolean = true;

/**
 * 空闲多久才释放。必须大于"单章朗读时长"，否则听书时会变成每章重建一次浏览器，
 * 内存省了、体验和耗电都更差（单章通常 3~6 分钟，这里取 60 秒是因为正文预取已提前 5 章，
 * 真实调用间隔是"每 5 章一次"，60 秒足够避开连读节奏）。
 */
export const WEBVIEW_IDLE_RELEASE_MS: number = 60 * 1000;

export type WebviewAction = 'none' | 'mount' | 'release';

/** 是否可以释放：已挂载 + 没有在飞请求 + 空闲超过阈值 + 阈值有效 */
export function shouldReleaseWebview(attached: boolean, inflight: number, idleMs: number, thresholdMs: number): boolean {
  if (!attached) { return false; }
  if (inflight > 0) { return false; }
  if (thresholdMs <= 0) { return false; }
  return idleMs >= thresholdMs;
}

/** 是否需要请上层把 Web 组件挂上（已挂就不重复请求，未就绪只需等待） */
export function shouldRequestWebview(attached: boolean): boolean {
  return !attached;
}

/**
 * 生命周期决策（引擎侧唯一入口）：
 * - 未挂载 → mount（要重新挂上并等桥就绪）
 * - 已挂载但桥未就绪 → none（等 readyPromise，别重复挂）
 * - 已挂载且空闲够久且无在飞请求 → release
 * - 其余 → none
 */
export function decideWebviewAction(attached: boolean, ready: boolean, inflight: number,
  idleMs: number, thresholdMs: number): WebviewAction {
  if (!attached) { return 'mount'; }
  if (!ready) { return 'none'; }
  if (shouldReleaseWebview(attached, inflight, idleMs, thresholdMs)) { return 'release'; }
  return 'none';
}
