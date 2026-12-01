
export function toggleSelection(selectedUrls: string[], url: string, checked: boolean): string[] {
  const exists = selectedUrls.indexOf(url) >= 0;
  if (checked && !exists) {
    return [...selectedUrls, url];
  } else if (!checked && exists) {
    return selectedUrls.filter((u: string) => u !== url);
  }
  return [...selectedUrls];
}

export function selectAll(allUrls: string[], selectAll: boolean): string[] {
  if (selectAll) {
    return [...allUrls];
  }
  return [];
}

export function canBatchDelete(selectedCount: number): boolean {
  return selectedCount > 0;
}
