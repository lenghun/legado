/**
 * 翻页 TTS 操作决策纯函数。
 *
 * 从 ReaderPage.flipLeft / flipRight 中提取，用于可测试性。
 *
 * 核心场景：手动翻页时如果 TTS 正在播放，必须先 pause + clear 再 speakChapter。
 * 如果 TTS 没在播放，翻页不需要操作 TTS。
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
 * @param isPlaying TTS 当前是否在播放
 * @returns FlipTtsAction
 */
export function getFlipTtsAction(isPlaying: boolean): FlipTtsAction {
  if (isPlaying) {
    return { needPause: true, needClear: true, needSpeak: true };
  }
  return { needPause: false, needClear: false, needSpeak: false };
}

/**
 * 决定 togglePlay 恢复时应该走 speakChapter（重新读当前页）还是 resume（继续上次位置）。
 *
 * 核心场景：v1.4.9 修复 — 暂停后恢复从当前页第一段读，而不是从上次段落继续。
 * 所以恢复时必须走 speakChapter，不走 resume。
 *
 * @param isPlaying 当前是否在播放（true=正在播放→要暂停，false=暂停→要恢复）
 * @returns 'pause' | 'speakChapter' | 'none'
 */
export function getTogglePlayAction(isPlaying: boolean): 'pause' | 'speakChapter' | 'none' {
  if (isPlaying) {
    return 'pause';
  }
  // 恢复时从当前页第一段重新读，高亮第一段
  return 'speakChapter';
}
