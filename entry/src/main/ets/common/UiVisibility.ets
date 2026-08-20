/**
 * UiVisibility — pure functions controlling fixed-frame UI visibility.
 *
 * INVARIANT (用户要求): 页面框架固定 — 任何状态下搜索按钮、菜单栏、翻页区域等
 * 框架组件保持显示，只是内容区域显示"暂无..."或空。
 *
 * Extracted from BookshelfView/ReaderPage build() for testable boundary verification,
 * following the same pattern as ReadingFlow.ts (pure logic, no @Component deps).
 */

/**
 * 搜索按钮是否保持可点击。
 * 用户要求：无书源时搜索按钮保持可点击（点击后提示"请先导入书源"），不能禁用/隐藏。
 * 仅在搜索进行中时禁用（防止重复点击）。
 */
export function shouldSearchButtonBeEnabled(searching: boolean, sourcesLength: number): boolean {
  // 框架固定：无书源也不禁用搜索按钮（仅搜索中禁用以防重复点击）
  return !searching;
}

/**
 * 无书源时点击搜索按钮应提示的消息。
 * 返回空字符串表示有书源、可正常搜索。
 */
export function getNoSourceHint(sourcesLength: number): string {
  if (sourcesLength === 0) return '请先导入书源';
  return '';
}

/**
 * ReaderPage 是否应显示"暂无章节"空状态。
 * 条件：目录加载完成、非加载中、无错误、总章节为0、无内容。
 */
export function shouldShowEmptyChapterState(
  totalChapters: number, content: string,
  loading: boolean, listLoading: boolean, errorMsg: string
): boolean {
  return totalChapters === 0 && !content && !loading && !listLoading && !errorMsg;
}

/**
 * ReaderPage 顶部菜单栏（返回/目录/换源 + 章节标题）是否可见。
 * 框架固定：只要用户点击切换了 showControls，或加载/错误状态，顶部栏就显示。
 * 与原有逻辑一致 — 顶部栏不依赖 content。
 */
export function shouldShowReaderTopBar(
  showControls: boolean, listLoading: boolean, loading: boolean, errorMsg: string
): boolean {
  return showControls || listLoading || loading || !!errorMsg;
}

/**
 * ReaderPage 顶部栏内"目录/换源"按钮组是否可见。
 * 仅在非加载、非错误时显示（加载/错误时只显示返回按钮）。
 * 与原有逻辑一致。
 */
export function shouldShowReaderActionButtons(
  listLoading: boolean, loading: boolean, errorMsg: string
): boolean {
  return !listLoading && !loading && !errorMsg;
}

/**
 * ReaderPage 底部播放控制栏（听书/暂停/定时）是否可见。
 * 框架固定：底部栏依赖 showControls + content（无内容时无播放栏是合理的，
 * 因为没有内容可播放）。但返回按钮栏（顶部）始终保持。
 */
export function shouldShowReaderBottomBar(
  showControls: boolean, content: string, loading: boolean
): boolean {
  return showControls && !!content && !loading;
}

/**
 * 搜索防抖：判断在快速连续点击场景下搜索按钮是否应禁用。
 * searching=true 时禁用（防止重复提交），searching=false 时启用。
 * UT 验证：快速连续搜索时，首次点击后按钮立即禁用，后续点击被拦截。
 *
 * @param searching 当前是否正在搜索中
 * @param lastSearchTime 上次搜索发起的时间戳（ms）
 * @param now 当前时间戳（ms）
 * @param debounceMs 防抖窗口（默认 300ms）
 * @returns true=允许搜索, false=应禁用（防抖拦截）
 */
export function shouldAllowSearch(
  searching: boolean, lastSearchTime: number, now: number, debounceMs: number = 300
): boolean {
  if (searching) return false;
  return (now - lastSearchTime) >= debounceMs;
}
