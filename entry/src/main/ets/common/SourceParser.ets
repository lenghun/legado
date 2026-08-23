import { hilog } from '@kit.PerformanceAnalysisKit';
import { BookSource } from './BookSourceEngine';

const TAG = 'SourceParser';
const DOMAIN = 0x9901;

function nonEmpty(s: string | undefined): boolean {
  return !!(s && s.trim());
}

export function parseSourceCode(code: string): BookSource | null {
  if (!code || code.trim().length === 0) return null;
  const trimmed = code.trimStart();
  if (trimmed.startsWith('{')) {
    try {
      const src = JSON.parse(trimmed) as Record<string, Object>;
      const url = ((src['bookSourceUrl'] as string) || (src['url'] as string) || '').trim();
      if (!nonEmpty(url)) {
        hilog.warn(DOMAIN, TAG, 'JSON source has no URL field');
        return null;
      }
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
        respondTime: 0,
        weight: 0,
      };
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'Parse Legado JSON failed: %s', String(e));
      return null;
    }
  }
  const nameMatch = code.match(/@name[ \t]+([^\r\n]+)/);
  const urlMatch = code.match(/@url[ \t]+([^\r\n]+)/);
  const urlStr = urlMatch ? urlMatch[1].trim() : '';
  if (!nonEmpty(urlStr)) {
    hilog.warn(DOMAIN, TAG, 'Tauri source has no @url');
    return null;
  }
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
    respondTime: 0,
    weight: 0,
  };
}
