/**
 * BatchEdit — 批量编辑纯函数（提取自 SourceView.ets）。
 *
 * SourceView 的批量编辑模式中，checkbox onChange、全选、删除等逻辑
 * 内联在 @Component 中不可测试。提取为纯函数后可在 UT 中验证。
 */

/**
 * 切换单个 URL 的选中状态（增/删）。
 * @param selectedUrls 当前已选 URL 数组
 * @param url 要切换的 URL
 * @param checked checkbox 新状态
 * @returns 新的选中 URL 数组
 */
export function toggleSelection(selectedUrls: string[], url: string, checked: boolean): string[] {
  const exists = selectedUrls.indexOf(url) >= 0;
  if (checked && !exists) {
    return [...selectedUrls, url];
  } else if (!checked && exists) {
    return selectedUrls.filter((u: string) => u !== url);
  }
  return [...selectedUrls];
}

/**
 * 全选/取消全选。
 * @param allUrls 所有可选 URL
 * @param selectAll true=全选, false=取消全选
 * @returns 选中后的 URL 数组
 */
export function selectAll(allUrls: string[], selectAll: boolean): string[] {
  if (selectAll) {
    return [...allUrls];
  }
  return [];
}

/**
 * 判断批量删除按钮是否可点击（至少选了 1 项）。
 */
export function canBatchDelete(selectedCount: number): boolean {
  return selectedCount > 0;
}
