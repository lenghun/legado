/**
 * TTS 三状态机决策纯函数 v2.0.5 — IDLE/SPEAKING/STOPPING 停稳协议。
 *
 * v2.0.5 重构：TTSManager内部三状态机取代v2.0.4的readChunk内容标识对比。
 * 余波窗口（engine.stop()后旧回调延迟到达，实测11~50ms）内的假onComplete/
 * 假onStop统一由状态机吸收：STOPPING态忽略一切回调，停稳后才执行pendingAction。
 *
 * 状态语义:
 * - IDLE     没在读。任何回调→忽略（天然免疫余波和引擎抽风）
 * - SPEAKING 正在读。onComplete→推进；onStop→系统中断，重读targetChunk
 * - STOPPING 刚发engine.stop()，余波窗口（300ms超时守卫）。
 *            任何回调→忽略；onStop到达或超时→停稳→执行pendingAction
 */
export enum TtsState {
  IDLE = 'IDLE',
  SPEAKING = 'SPEAKING',
  STOPPING = 'STOPPING',
}

export interface OnCompleteDecision {
  /** 是否忽略此次 onComplete（不推进 chunk index） */
  ignore: boolean;
  /** 忽略原因（用于日志） */
  reason: string;
}

/**
 * 决定 SPEAKING 态收到 onComplete 后的动作。
 *
 * @param isListening 用户是否还想听
 * @returns OnCompleteDecision
 */
export function onCompleteInSpeaking(isListening: boolean): OnCompleteDecision {
  if (!isListening) {
    return { ignore: true, reason: 'notListening' };
  }
  return { ignore: false, reason: '' };
}

export interface OnStopDecision {
  /** 是否重播当前 chunk */
  shouldReplay: boolean;
  /** 原因（用于日志） */
  reason: string;
}

/**
 * 决定 SPEAKING 态收到 onStop（系统中断：锁屏/音频抢占）后的动作。
 * - isListening=false → 不重播（用户已暂停）
 * - isListening=true → 重播targetChunk（用户还想听）
 */
export function onStopInSpeaking(isListening: boolean): OnStopDecision {
  if (!isListening) {
    return { shouldReplay: false, reason: 'notListening' };
  }
  return { shouldReplay: true, reason: 'interrupted' };
}

export interface CallbackDispatch {
  /** 回调应触发的处理动作 */
  action: 'ignore' | 'advance' | 'replay' | 'settle';
  /** 动作原因（用于日志） */
  reason: string;
}

/**
 * 回调统一分发：按当前状态机状态决定回调动作。
 *
 * IDLE     → ignore（IGNORED_IDLE：没在读，余波/抽风全忽略）
 * SPEAKING → onComplete: advance(用户还在听)/ignore(已暂停)
 *            onStop:     replay(系统中断，重读)/ignore(已暂停)
 * STOPPING → ignore + settle（余波窗口：忽略回调本身，但onStop触停稳）
 *
 * @param state    当前状态机状态
 * @param callback 回调类型 'onComplete' | 'onStop'
 * @param isListening 用户是否还想听（仅SPEAKING态用到）
 */
export function dispatchCallback(state: TtsState, callback: string, isListening: boolean): CallbackDispatch {
  if (state === TtsState.IDLE) {
    return { action: 'ignore', reason: 'IGNORED_IDLE' };
  }
  if (state === TtsState.STOPPING) {
    // 余波窗口内的回调全部忽略；onStop到达=停稳信号，触发pendingAction
    if (callback === 'onStop') {
      return { action: 'settle', reason: 'SETTLE_onStop' };
    }
    return { action: 'ignore', reason: 'IGNORED_STOPPING_AFTERMATH' };
  }
  // SPEAKING
  if (callback === 'onComplete') {
    if (!isListening) {
      return { action: 'ignore', reason: 'IGNORED_notListening' };
    }
    return { action: 'advance', reason: 'ADVANCE' };
  }
  // SPEAKING + onStop = 系统中断（锁屏/音频抢占）
  if (!isListening) {
    return { action: 'ignore', reason: 'IGNORED_notListening' };
  }
  return { action: 'replay', reason: 'REPLAY_interrupted' };
}

export interface RequestStopDecision {
  /** 是否需要走STOPPING余波窗口（含重启窗口）再执行action */
  needStopPhase: boolean;
  /** 原因（用于日志） */
  reason: string;
}

/**
 * requestStopThen 入口决策：当前状态下是否需要进入/重启STOPPING余波窗口。
 * - IDLE → 不需要：没在读，无余波，直接执行action
 * - SPEAKING（引擎在）→ 需要：engine.stop()后旧回调余波必须被吸收
 * - STOPPING → 需要：快速连翻场景，替换pendingAction+重启300ms窗口，
 *   最后一次请求的action才会被执行
 * - SPEAKING但引擎不在 → 异常态，直接执行action
 *
 * @param state 当前状态机状态
 * @param hasEngine 引擎是否就绪
 */
export function shouldEnterStopping(state: TtsState, hasEngine: boolean): RequestStopDecision {
  if (state === TtsState.IDLE) {
    return { needStopPhase: false, reason: 'IDLE_direct' };
  }
  if (!hasEngine) {
    return { needStopPhase: false, reason: `${state}_noEngine_direct` };
  }
  if (state === TtsState.STOPPING) {
    return { needStopPhase: true, reason: 'STOPPING_replacePending' };
  }
  return { needStopPhase: true, reason: 'SPEAKING→STOPPING' };
}
