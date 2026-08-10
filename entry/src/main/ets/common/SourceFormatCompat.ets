/**
 * SourceFormatCompat — 书源返回值格式兼容函数。
 * 从 BookSourceEngine 提取，纯函数可独立测试。
 */

import { hilog } from '@kit.PerformanceAnalysisKit';
import { ChapterItem } from './BookSourceTypes';

const TAG = 'SourceFormatCompat';
const DOMAIN = 0x9901;

/**
 * 从书源返回值中提取数组 — 兼容多种格式：
 * 1. 直接数组：[{name, url}, ...]
 * 2. 对象包含数组：{data: [...], total: 100}
 * 3. JSON 字符串："[...]" 或 "{\"data\":[...]}"
 * 4. 字符串（非JSON）：返回空
 */
export function extractArray<T>(result: Object): T[] {
  // 1. 直接数组
  if (Array.isArray(result)) return result as T[];
  // 2. 对象包含数组
  if (result && typeof result === 'object') {
    const obj = result as Record<string, Object>;
    for (const key of Object.keys(obj)) {
      if (Array.isArray(obj[key])) return obj[key] as T[];
    }
  }
  // 3. JSON 字符串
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

/**
 * 拆分合并格式的章节列表 — 兼容多种书源返回格式。
 *
 * 已知场景：
 * 1. 标准格式：[{name:"第1章",url:"u1"},{name:"第2章",url:"u2"}}] → 直接返回
 * 2. 单元素合并：[{name:"第1章\n第2章",url:"u1\nu2"}] → 拆分为多条
 * 3. 多元素部分合并：逐个拆分
 * 4. 对象含合并：由 extractArray 提取后再拆分
 */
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
      if (names.length > 1 && names.length === urls.length) {
        // 提取第一个完整 URL 的域名前缀，补全相对路径
        let baseUrl = '';
        const firstUrl = urls[0].trim();
        if (firstUrl.startsWith('http://') || firstUrl.startsWith('https://')) {
          const match = firstUrl.match(/^https?:\/\/[^\/]+/);
          if (match) baseUrl = match[0];
        }
        for (let i = 0; i < names.length; i++) {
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
