/**
 * Cross-chapter flip TTS resume logic.
 *
 * When the user flips past the last page (or before the first page) of the
 * current chapter, the app needs to load the next/previous chapter and then
 * decide whether to auto-resume TTS playback.
 *
 * The core bug was: loadContent() calls tts.pause()+tts.clear() which resets
 * isPlaying to false via the state callback. By the time the .then() callback
 * runs, this.isPlaying is already false, so speakChapter() was never called.
 *
 * The fix: capture wasPlaying BEFORE loadContent(), then use wasPlaying (not
 * this.isPlaying) in the .then() callback.
 */

export interface FlipDecision {
  /** true if a cross-chapter flip is needed (not same-chapter page turn) */
  crossChapter: boolean;
  /** target chapter index after flip */
  targetChapterIdx: number;
  /** target page after flip (0 for next chapter, totalPages-1 for prev chapter) */
  targetPage: number;
  /** whether TTS should resume speaking after content loads */
  shouldResumeTts: boolean;
}

/**
 * Compute the flip decision for a forward (right) flip.
 *
 * @param currentPage  current page index (0-based)
 * @param totalPages   total pages in current chapter
 * @param currentIdx   current chapter index
 * @param totalChapters total number of chapters
 * @param isPlaying    whether TTS is currently playing (captured BEFORE loadContent)
 * @returns FlipDecision describing what action to take
 */
export function computeFlipRight(
  currentPage: number, totalPages: number,
  currentIdx: number, totalChapters: number,
  isPlaying: boolean
): FlipDecision {
  if (currentPage < totalPages - 1) {
    return {
      crossChapter: false,
      targetChapterIdx: currentIdx,
      targetPage: currentPage + 1,
      shouldResumeTts: isPlaying,
    };
  }
  if (currentIdx < totalChapters - 1) {
    return {
      crossChapter: true,
      targetChapterIdx: currentIdx + 1,
      targetPage: 0,
      shouldResumeTts: isPlaying,
    };
  }
  return {
    crossChapter: false,
    targetChapterIdx: currentIdx,
    targetPage: currentPage,
    shouldResumeTts: false,
  };
}

/**
 * Compute the flip decision for a backward (left) flip.
 */
export function computeFlipLeft(
  currentPage: number, totalPages: number,
  currentIdx: number, totalChapters: number,
  isPlaying: boolean
): FlipDecision {
  if (currentPage > 0) {
    return {
      crossChapter: false,
      targetChapterIdx: currentIdx,
      targetPage: currentPage - 1,
      shouldResumeTts: isPlaying,
    };
  }
  if (currentIdx > 0) {
    return {
      crossChapter: true,
      targetChapterIdx: currentIdx - 1,
      targetPage: -1, // caller resolves to totalPages-1 after load
      shouldResumeTts: isPlaying,
    };
  }
  return {
    crossChapter: false,
    targetChapterIdx: currentIdx,
    targetPage: currentPage,
    shouldResumeTts: false,
  };
}

/**
 * Resolve the target page for a flipLeft cross-chapter scenario.
 * After loading the previous chapter, the page should be the last page.
 */
export function resolvePrevChapterPage(totalPages: number): number {
  return Math.max(0, totalPages - 1);
}
