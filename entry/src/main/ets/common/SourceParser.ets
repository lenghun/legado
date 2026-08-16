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

/** Returns true when s is a non-empty trimmed string. */
function nonEmpty(s: string | undefined): boolean {
  return !!(s && s.trim());
}

/**
 * Parse source code into BookSource. Returns null if content does not satisfy
 * the minimum requirements of a valid book source:
 *   - Has a non-empty sourceUrl (bookSourceUrl/url/@url) — the search address.
 *   - Has a non-empty name (bookSourceName/name/@name); domain fallback is NOT
 *     accepted — garbage content without a name is rejected.
 *   - Parses as one of the known formats: Legado JSON, collection metadata, or Tauri JS.
 *
 * This is a content-only check. It does not inspect WHERE the content came from
 * (any URL) — only whether the content itself is a valid book source.
 */
export function parseSourceCode(code: string): BookSource | null {
  const trimmed = code.trimStart();
  if (trimmed.startsWith('{')) {
    try {
      const src = JSON.parse(trimmed) as Record<string, Object>;
      const url = ((src['bookSourceUrl'] as string) || (src['url'] as string) || '').trim();
      if (!nonEmpty(url)) {
        hilog.warn(DOMAIN, TAG, 'JSON source has no URL field');
        return null;
      }
      // Name is required — reject content that has a URL but no name field.
      const name = ((src['bookSourceName'] as string) || (src['name'] as string) || '').trim();
      if (!nonEmpty(name)) {
        hilog.warn(DOMAIN, TAG, 'JSON source has URL but no name — rejected');
        return null;
      }
      return {
        name: name,
        url: url,
        code: trimmed,
        enabled: true,
        available: true,
        lastCheckTime: 0,
      };
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'Parse Legado JSON failed: %s', String(e));
      return null;
    }
  }
  // Tauri .js format — [ \t]+ 不跨行（修复 @name 空值时 \s+ 抓取下一行的 bug）
  const nameMatch = code.match(/@name[ \t]+([^\r\n]+)/);
  const urlMatch = code.match(/@url[ \t]+([^\r\n]+)/);
  const urlStr = urlMatch ? urlMatch[1].trim() : '';
  if (!nonEmpty(urlStr)) {
    hilog.warn(DOMAIN, TAG, 'Tauri source has no @url');
    return null;
  }
  // Name is required for Tauri JS format too.
  const name = nameMatch ? nameMatch[1].trim() : '';
  if (!nonEmpty(name)) {
    hilog.warn(DOMAIN, TAG, 'Tauri source has @url but no @name — rejected');
    return null;
  }
  return {
    name: name,
    url: urlStr,
    code: code,
    enabled: true,
    available: true,
    lastCheckTime: 0,
  };
}
