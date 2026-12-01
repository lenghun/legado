
export function shouldSearchButtonBeEnabled(searching: boolean, sourcesLength: number): boolean {
  return !searching;
}

export function getNoSourceHint(sourcesLength: number): string {
  if (sourcesLength === 0) return '请先导入书源';
  return '';
}

export function shouldShowEmptyChapterState(
  totalChapters: number, content: string,
  loading: boolean, listLoading: boolean, errorMsg: string
): boolean {
  return totalChapters === 0 && !content && !loading && !listLoading && !errorMsg;
}

export function shouldShowReaderTopBar(
  showControls: boolean, listLoading: boolean, loading: boolean, errorMsg: string
): boolean {
  return showControls || listLoading || loading || !!errorMsg;
}

export function shouldShowReaderActionButtons(
  listLoading: boolean, loading: boolean, errorMsg: string
): boolean {
  return !listLoading && !loading && !errorMsg;
}

export function shouldShowReaderBottomBar(
  showControls: boolean, content: string, loading: boolean
): boolean {
  return showControls && !!content && !loading;
}

/**
 * 阅读页覆盖层（加载/空态/错误占位）是否显示。
 * 自动跳空章期间整层不渲染：否则每跳一章闪一次（真机 5.6s 闪 63 次）。
 * loading/totalChapters 的三种组合都被 !content 覆盖，故只需三项。
 */
export function shouldShowReaderOverlay(
  isAutoSkipping: boolean, listLoading: boolean, content: string, errorMsg: string
): boolean {
  if (isAutoSkipping) return false;
  return listLoading || !content || !!errorMsg;
}

export function shouldAllowSearch(
  searching: boolean, lastSearchTime: number, now: number, debounceMs: number = 300
): boolean {
  if (searching) return false;
  return (now - lastSearchTime) >= debounceMs;
}
