/**
 * TTS 播放状态机纯函数 — wasInterrupted / isUserPaused 决策逻辑。
 *
 * 从 TTSManager.onComplete / onStop 回调中提取，用于可测试性。
 *
 * 核心场景：
 * - 锁屏/音频抢占 → onStop → wasInterrupted=true → 后续 onComplete 不推进 index
 * - 用户手动暂停 → isUserPaused=true → onStop 不重播当前 chunk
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
  /** 是否应跳过（用户暂停或非播放状态） */
  skip: boolean;
  /** 原因（用于日志） */
  reason: string;
}

/**
 * 决定 onStop 是否应该标记中断并重播当前 chunk。
 *
 * @param isPlaying    TTS 当前是否在播放
 * @param isUserPaused 用户是否手动暂停
 * @returns OnStopDecision
 */
export function shouldReplayOnStop(
  isPlaying: boolean,
  isUserPaused: boolean
): OnStopDecision {
  if (!isPlaying) {
    return { shouldReplay: false, skip: true, reason: 'notPlaying' };
  }
  if (isUserPaused) {
    return { shouldReplay: false, skip: true, reason: 'isUserPaused' };
  }
  // 系统中断（锁屏/音频抢占）——标记中断，重播当前 chunk
  return { shouldReplay: true, skip: false, reason: 'interrupted' };
}
