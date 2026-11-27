// 阅读域公共出口：只暴露 entry 与测试实际使用的纯函数/类型。
export { paginate, PageResult, AdvanceMeasurer } from './src/main/ets/Pagination';
export { shouldAdvanceOnComplete, getNextReadingTarget, sleepTimerNextState, clampChapterIndex,
  MAX_EMPTY_SKIP, decideEmptyChapterAction } from './src/main/ets/ReadingFlow';
export { READER_FONT_MIN, READER_FONT_MAX, READER_FONT_STEP, READER_FONT_DEFAULT,
  READER_FONT_SIZE_KEY, PageLayoutResult, estimateAdvance, lineHeightForFontSize,
  clampFontSize, stepFontSize, shouldCommitFontSize, parseStoredFontSize,
  locatePageByParagraph, captureReadingAnchor, calcLayoutForScreen } from './src/main/ets/ReaderLayoutFlow';
