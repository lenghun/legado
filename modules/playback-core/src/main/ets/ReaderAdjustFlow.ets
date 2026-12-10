/**
 * 阅读页两个「可拖可点」调节项的纯逻辑：语速（0.1 一步）与睡眠定时（1 分钟一步）。
 *
 * 为什么单独成文件：ReaderControls 只管画滑杆/加减按钮，ReaderPage 只管接线，
 * 夹取/步进/取整/标签文案全在这里 —— 无 ohos 依赖，node UT 可直接覆盖，
 * 也避免「滑杆能给 0.7、引擎只认 0.5~2.0」这种口径分裂。
 *
 * 定时取值域：-1 = 本节后（不走向倒计时），0 = 关闭，1~120 = 倒计时分钟数。
 */

/** 语速下限（倍速） */
export const SPEED_MIN: number = 0.5;

/** 语速上限（倍速） */
export const SPEED_MAX: number = 2.0;

/** 语速步进：滑杆拖动与左右加减按钮都是 0.1 */
export const SPEED_STEP: number = 0.1;

/** 语速默认值 */
export const SPEED_DEFAULT: number = 1.0;

/** 定时「本节后」档：不走向倒计时，当前章节播完即停 */
export const SLEEP_AFTER_SECTION: number = -1;

/** 定时上限（分钟） */
export const SLEEP_MAX_MINUTES: number = 120;

/** 定时步进（分钟） */
export const SLEEP_STEP_MINUTES: number = 1;

/** 语速取整到 0.1 并夹进 [SPEED_MIN, SPEED_MAX]；NaN 回落默认。 */
export function clampSpeedStep(speed: number): number {
  if (isNaN(speed)) { return SPEED_DEFAULT; }
  const rounded: number = Math.round(speed * 10) / 10; // 0.1 精度，消掉 1.7000000000000002 这类浮点尾巴
  return Math.max(SPEED_MIN, Math.min(SPEED_MAX, rounded));
}

/** 语速加减：delta 为步数（-1 = 减 0.1，+1 = 加 0.1），结果仍夹在合法区间。 */
export function stepSpeed(speed: number, delta: number): number {
  return clampSpeedStep(clampSpeedStep(speed) + delta * SPEED_STEP);
}

/** 语速标签（如 `1.0x` / `1.3x`），固定一位小数，拖到哪个值就显示哪个值。 */
export function speedText(speed: number): string {
  return `${clampSpeedStep(speed).toFixed(1)}x`;
}

/** 定时分钟数取整并夹进 [-1, 120]；NaN 回落 0（关闭）。 */
export function clampSleepMinutes(minutes: number): number {
  if (isNaN(minutes)) { return 0; }
  const rounded: number = Math.round(minutes);
  return Math.max(SLEEP_AFTER_SECTION, Math.min(SLEEP_MAX_MINUTES, rounded));
}

/** 定时加减：delta 为分钟数（±1），-1 与 120 是两端（-1 再减仍是 -1）。 */
export function stepSleepMinutes(minutes: number, delta: number): number {
  return clampSleepMinutes(clampSleepMinutes(minutes) + delta * SLEEP_STEP_MINUTES);
}

/** 定时是否处于生效态：-1（本节后）与 >0（倒计时）都算，0 是关闭。 */
export function sleepTimerActive(minutes: number): boolean {
  const v: number = clampSleepMinutes(minutes);
  return v === SLEEP_AFTER_SECTION || v > 0;
}

/**
 * 通用步进（在线语音设置页的语速/音调/音量/预取四行共用）：
 * 把 cur 先归到 step 的格点，加减 delta 步后夹进 [min, max]，最后按 step 的小数位取整。
 * `delta = 0` 用于滑杆拖动：只做「归格点 + 夹取」，把滑杆给的 1.0500000001 收敛成 1.05。
 */
export function stepNumber(cur: number, delta: number, step: number, min: number, max: number): number {
  if (isNaN(cur) || isNaN(delta) || isNaN(step) || step <= 0) { return min; }
  const snapped: number = Math.round(cur / step) * step;
  const moved: number = snapped + delta * step;
  const bounded: number = Math.max(min, Math.min(max, moved));
  const scale: number = Math.pow(10, stepDecimals(step));
  return Math.round(bounded * scale) / scale; // 0.05×21 = 1.0500000000000003 不能漏到 UI
}

/** step 的小数位数（0.05 → 2，0.1 → 1，1 → 0）。 */
function stepDecimals(step: number): number {
  const text: string = step.toString();
  const dot: number = text.indexOf('.');
  return dot < 0 ? 0 : text.length - dot - 1;
}
