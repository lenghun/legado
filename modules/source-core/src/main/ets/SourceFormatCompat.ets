
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ChapterItem } from './BookSourceTypes';

const TAG = 'SourceFormatCompat';
const DOMAIN = 0x9901;

export function extractArray<T>(result: Object): T[] {
  if (Array.isArray(result)) return result as T[];
  if (result && typeof result === 'object') {
    const obj = result as Record<string, Object>;
    for (const key of Object.keys(obj)) {
      if (Array.isArray(obj[key])) return obj[key] as T[];
    }
  }
  if (typeof result === 'string') {
    try {
      const parsed: Object = JSON.parse(result);
      if (Array.isArray(parsed)) return parsed as T[];
      if (parsed && typeof parsed === 'object') {
        const obj = parsed as Record<string, Object>;
        for (const key of Object.keys(obj)) {
          if (Array.isArray(obj[key])) return obj[key] as T[];
        }
      }
    } catch (e) { /* not JSON */ }
  }
  return [];
}

export function splitMergedChapters(list: ChapterItem[]): ChapterItem[] {
  if (list.length === 0) return [];
  const result: ChapterItem[] = [];
  for (const item of list) {
    if (!item.name || !item.url) {
      result.push(item);
      continue;
    }
    if (item.name.includes('\n') && item.url.includes('\n')) {
      const names = item.name.split('\n').filter((s: string) => s.trim().length > 0);
      const urls = item.url.split('\n').filter((s: string) => s.trim().length > 0);
      // 原来要求 name/url 数量完全相等才拆，差一条就整条放弃（目录退化成 1 章、URL 是拼串 → 请求 414）。
      // 改为按 min 对齐拆，多余项丢弃并记日志：数量差通常来自尾部多出来的"下一页"之类链接。
      if (names.length > 1 && urls.length > 1) {
        if (names.length !== urls.length) {
          hilog.info(DOMAIN, TAG, 'splitMergedChapters: count mismatch name=%{public}d url=%{public}d, align to min',
            names.length, urls.length);
        }
        const pairCount = Math.min(names.length, urls.length);
        let baseUrl = '';
        const firstUrl = urls[0].trim();
        if (firstUrl.startsWith('http://') || firstUrl.startsWith('https://')) {
          const match = firstUrl.match(/^https?:\/\/[^\/]+/);
          if (match) baseUrl = match[0];
        }
        for (let i = 0; i < pairCount; i++) {
          let url = urls[i].trim();
          if (baseUrl && url.startsWith('/') && !url.startsWith('http')) {
            url = baseUrl + url;
          }
          result.push({ name: names[i].trim(), url: url });
        }
        continue;
      }
    }
    result.push(item);
  }
  if (result.length !== list.length) {
    hilog.info(DOMAIN, TAG, 'splitMergedChapters: %d → %d', list.length, result.length);
  }
  return result;
}
