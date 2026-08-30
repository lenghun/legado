/**
 * 翻页 TTS 操作决策纯函数 v2.0.0。
 *
 * v2.0.0: 参数从 isPlaying 改为 isListening（状态机驱动）。
 *
 * 核心场景：手动翻页时如果用户在听，必须先 pause 再 speakChapter。
 * 如果用户没在听，翻页不需要操作 TTS。
 */

export interface FlipTtsAction {
  /** 是否需要调用 tts.pause() */
  needPause: boolean;
  /** 是否需要调用 tts.clear() */
  needClear: boolean;
  /** 是否需要调用 speakChapter() */
  needSpeak: boolean;
}

/**
 * 计算翻页时需要的 TTS 操作。
 *
 * @param isListening 用户是否在听
 * @returns FlipTtsAction
 */
export function getFlipTtsAction(isListening: boolean): FlipTtsAction {
  if (isListening) {
    return { needPause: true, needClear: true, needSpeak: true };
  }
  return { needPause: false, needClear: false, needSpeak: false };
}

/**
 * 决定 togglePlay 恢复时应该走 speakChapter（重新读当前页）还是 pause。
 *
 * v2.0.0: 参数从 isPlaying 改为 isListening。
 *
 * @param isListening 当前用户是否在听（true=在听→要暂停，false=没听→要恢复）
 * @returns 'pause' | 'speakChapter' | 'none'
 */
export function getTogglePlayAction(isListening: boolean): 'pause' | 'speakChapter' | 'none' {
  if (isListening) {
    return 'pause';
  }
  // 恢复时从当前页第一段重新读，高亮第一段
  return 'speakChapter';
}
