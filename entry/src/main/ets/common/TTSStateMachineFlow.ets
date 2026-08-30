/**
 * TTS 播放状态机纯函数 — wasInterrupted 决策逻辑。
 *
 * 从 TTSManager.onComplete / onStop 回调中提取，用于可测试性。
 *
 * 核心场景：
 * - 锁屏/音频抢占 → onStop → wasInterrupted=true → 后续 onComplete 不推进 index
 * - 用户手动暂停 → isPlaying=false → onStop 不重播（pause已设isPlaying=false）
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
 * @param wasInterrupted  是否处于中断状态（锁屏/音频抢占）
 * @param reqIdMatches    请求 ID 是否匹配当前请求
 * @param alreadyCompleted 该 reqId 是否已处理过
 * @returns OnCompleteDecision
 */
export function shouldSkipOnComplete(
  wasInterrupted: boolean,
  reqIdMatches: boolean,
  alreadyCompleted: boolean
): OnCompleteDecision {
  if (!reqIdMatches) {
    return { skip: true, reason: 'reqIdMismatch' };
  }
  if (alreadyCompleted) {
    return { skip: true, reason: 'alreadyCompleted' };
  }
  if (wasInterrupted) {
    return { skip: true, reason: 'wasInterrupted' };
  }
  return { skip: false, reason: '' };
}

export interface OnStopDecision {
  /** 是否应标记为中断并重播当前 chunk */
  shouldReplay: boolean;
  /** 是否应跳过（非播放状态） */
  skip: boolean;
  /** 原因（用于日志） */
  reason: string;
}

/**
 * 决定 onStop 是否应该标记中断并重播当前 chunk。
 *
 * 内容标识驱动架构：只检查 isPlaying。
 * - pause() 已设 isPlaying=false，所以 pause 的延迟 onStop 不会重播。
 * - 系统中断（锁屏/音频抢占）时 isPlaying 仍为 true，会重播当前 chunk。
 *
 * @param isPlaying    TTS 当前是否在播放
 * @returns OnStopDecision
 */
export function shouldReplayOnStop(
  isPlaying: boolean
): OnStopDecision {
  if (!isPlaying) {
    return { shouldReplay: false, skip: true, reason: 'notPlaying' };
  }
  // 系统中断（锁屏/音频抢占）——标记中断，重播当前 chunk
  return { shouldReplay: true, skip: false, reason: 'interrupted' };
}
