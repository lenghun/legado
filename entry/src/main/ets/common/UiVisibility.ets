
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

export function shouldAllowSearch(
  searching: boolean, lastSearchTime: number, now: number, debounceMs: number = 300
): boolean {
  if (searching) return false;
  return (now - lastSearchTime) >= debounceMs;
}
