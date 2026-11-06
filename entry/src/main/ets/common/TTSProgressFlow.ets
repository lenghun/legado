/**
 * TTSProgressFlow.ets — TTS 进度与预算的纯函数（从 TTSManager 抽出，可离线单测）
 *
 * 为什么抽出来：这两个判定只在算术层，不碰引擎/回调；放在 TTSManager 里既让主类膨胀，
 * 又不能被 node UT 直接覆盖。抽成纯函数后：TTSManager 只负责取数并调用。
 */

/** 每字基准耗时（毫秒，1.0 倍速）——与 TTSManager 的观测口径一致 */
export const MS_PER_CHAR: number = 300;

/** 推进看门狗预算下限：短段也至少给 60s，防正常长段被误杀 */
export const PROGRESS_MIN_BUDGET_MS: number = 60000;

/** 安全系数：预算 = 字数 × 每字毫秒 ÷ 语速 × 2 */
export const PROGRESS_BUDGET_SAFETY: number = 2;

/** 判定"假完成"的阈值：实际耗时 < 预算的 40% 视为可疑 */
export const SUSPECT_SHORT_RATIO: number = 0.4;

/** 语速归一（非法值按 1.0 处理） */
export function safeSpeed(speed: number): number {
  return speed > 0 ? speed : 1;
}

/**
 * 推进看门狗预算：字数 × 每字毫秒 ÷ 语速 × 安全系数，且不低于下限。
 * 必须按语速折算，否则 2 倍速下"完整读完"的 ratio 只有 ~50%，SUSPECT_SHORT 会误报。
 */
export function progressBudgetMs(chars: number, speed: number): number {
  const raw: number = chars * MS_PER_CHAR / safeSpeed(speed) * PROGRESS_BUDGET_SAFETY;
  return raw > PROGRESS_MIN_BUDGET_MS ? raw : PROGRESS_MIN_BUDGET_MS;
}

export interface ProgressSnapshot {
  reqId: string;
  chunk: number;
  totalChunks: number;
  chars: number;
  elapsedMs: number;   // -1 = 未开始
  speed: number;
}

export interface ProgressReport {
  line: string;        // 日志行
  ratio: number;       // -1 = 未开始
  suspectShort: boolean;
}

/** 生成进度日志行 + 判定是否"可疑过短"（假完成） */
export function describeProgress(snap: ProgressSnapshot): ProgressReport {
  const expect: number = Math.round(snap.chars * MS_PER_CHAR / safeSpeed(snap.speed));
  const elapsed: number = snap.elapsedMs;
  const ratio: number = (elapsed >= 0 && expect > 0) ? Math.round(elapsed * 100 / expect) : -1;
  const suspect: boolean = elapsed >= 0 && expect > 0 && (elapsed * 100 / expect) < (SUSPECT_SHORT_RATIO * 100);
  const head: string = snap.reqId.length > 0 ? '' : '';
  void head;
  return {
    line: `reqId=${snap.reqId} chunk=${snap.chunk}/${snap.totalChunks} chars=${snap.chars} elapsed=${elapsed}ms expect=${expect}ms ratio=${ratio}% ${suspect ? 'SUSPECT_SHORT' : 'ok'}`,
    ratio: ratio,
    suspectShort: suspect,
  };
}
