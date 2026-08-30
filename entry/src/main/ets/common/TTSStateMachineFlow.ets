/**
 * TTS 播放状态机纯函数 v2.0.0 — isListening 驱动决策逻辑。
 *
 * v2.0.0 重构：从6个标志位（wasInterrupted/isUserPaused/needSkipNextOnStop/
 * lastStopTime/lastStartTime/lastCompletedReqId）简化为2个状态
 * （isListening + targetChunk）。
 *
 * 核心场景：
 * - 锁屏/音频抢占 → onStop → isListening仍true → 重播targetChunk
 * - 用户手动暂停 → pause()设isListening=false → onStop不重播
 * - onComplete → if isListening → targetChunk++ → 读targetChunk
 */

export interface OnCompleteDecision {
  /** 是否跳过此次 onComplete（不推进 chunk index） */
  skip: boolean;
  /** 跳过原因（用于日志） */
  reason: string;
}

/**
 * 决定 onComplete 是否应该推进 chunk index。
 *
 * v2.0.0: 只检查 isListening + reqId匹配。
 * - isListening=false → 跳过（用户暂停或中断后不推进）
 * - reqId不匹配 → 跳过（旧请求的延迟回调）
 * - isListening=true + reqId匹配 → 推进
 *
 * @param isListening  用户是否想听
 * @param reqIdMatches 请求 ID 是否匹配当前请求
 * @returns OnCompleteDecision
 */
export function shouldSkipOnComplete(
  isListening: boolean,
  reqIdMatches: boolean
): OnCompleteDecision {
  if (!reqIdMatches) {
    return { skip: true, reason: 'reqIdMismatch' };
  }
  if (!isListening) {
    return { skip: true, reason: 'notListening' };
  }
  return { skip: false, reason: '' };
}

export interface OnStopDecision {
  /** 是否应重播当前 chunk */
  shouldReplay: boolean;
  /** 原因（用于日志） */
  reason: string;
}

/**
 * 决定 onStop 是否应该重播当前 chunk。
 *
 * v2.0.0: 只检查 isListening。
 * - isListening=false → 不重播（用户暂停，pause已设isListening=false）
 * - isListening=true → 重播targetChunk（系统中断，用户还想听）
 *
 * @param isListening  用户是否想听
 * @returns OnStopDecision
 */
export function shouldReplayOnStop(
  isListening: boolean
): OnStopDecision {
  if (!isListening) {
    return { shouldReplay: false, reason: 'notListening' };
  }
  // 系统中断（锁屏/音频抢占）——用户还想听，重播targetChunk
  return { shouldReplay: true, reason: 'interrupted' };
}
