/**
 * SourceParser — pure function for parsing book source code.
 * Extracted from BookSourceManager for testable source-code parsing.
 * Supports 3 formats: Legado JSON (bookSourceName/bookSourceUrl),
 * collection metadata (name/url), Tauri JS (@name/@url).
 */
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BookSource } from './BookSourceEngine';

const TAG = 'SourceParser';
const DOMAIN = 0x9901;

/** Parse source code into BookSource. JSON metadata-only (no @name/function) is NOT executable — caller must guard. */
export function parseSourceCode(code: string): BookSource {
  const trimmed = code.trimStart();
  if (trimmed.startsWith('{')) {
    try {
      const src = JSON.parse(trimmed) as Record<string, Object>;
      const url = (src['bookSourceUrl'] as string) || (src['url'] as string) || '';
      const domain = url ? url.replace(/^https?:\/\/([^/]+).*/, '$1') : '';
      return {
        name: (src['bookSourceName'] as string) || (src['name'] as string) || domain || '未命名书源',
        url: url,
        code: trimmed,
        enabled: true,
        available: true,
        lastCheckTime: 0,
      };
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'Parse Legado JSON failed: %s', String(e));
    }
  }
  // Tauri .js format — [ \t]+ 不跨行（修复 @name 空值时 \s+ 抓取下一行的 bug）
  const nameMatch = code.match(/@name[ \t]+([^\r\n]+)/);
  const urlMatch = code.match(/@url[ \t]+([^\r\n]+)/);
  const urlStr = urlMatch ? urlMatch[1].trim() : '';
  const domain = urlStr ? urlStr.replace(/^https?:\/\/([^/]+).*/, '$1') : '';
  return {
    name: nameMatch ? nameMatch[1].trim() : domain || '未命名书源',
    url: urlStr,
    code: code,
    enabled: true,
    available: true,
    lastCheckTime: 0,
  };
}
