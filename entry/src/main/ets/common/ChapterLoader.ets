/**
 * ChapterLoader — pure-ish function for verifying a book source can load chapters.
 * Extracted from ChapterListPage: fetches bookInfo + chapterList + tests first chapter
 * content, returns result without touching UI state. Caller handles state mutation.
 */
import { BookSourceEngine, BookInfo, ChapterItem } from './BookSourceEngine';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ChapterLoader';
const DOMAIN = 0x9901;

export interface ChapterLoadResult {
  ok: boolean;
  chapters: ChapterItem[];
  firstContent: string;
}

/** Validate chapter fetch result: ≥2 chapters and content ≥100 chars. Pure function for testability. */
export function validateChapterResult(list: ChapterItem[], content: string): boolean {
  return list.length >= 2 && !!content && content.length >= 100;
}

/**
 * Verify a source can load chapters: fetch bookInfo → chapterList → test first chapter content.
 * Returns {ok, chapters, firstContent}. ok=false if <2 chapters or content <100 chars.
 */
export async function verifyAndLoadChapters(
  engine: BookSourceEngine, sourceCode: string, bookUrl: string
): Promise<ChapterLoadResult> {
  try {
    hilog.info(DOMAIN, TAG, '[verify] start: sourceCode=%s bookUrl=%s', sourceCode.substring(0, 30), bookUrl.substring(0, 50));
    hilog.info(DOMAIN, TAG, '[verify] calling bookInfo...');
    const info: BookInfo = await engine.bookInfo(sourceCode, bookUrl);
    hilog.info(DOMAIN, TAG, '[verify] bookInfo returned: tocUrl=%s', info && info.tocUrl ? info.tocUrl.substring(0, 50) : '(none)');
    const tocUrl: string = (info && info.tocUrl) ? info.tocUrl : bookUrl;
    hilog.info(DOMAIN, TAG, '[verify] calling chapterList with tocUrl=%s', tocUrl.substring(0, 50));
    const list = await engine.chapterList(sourceCode, tocUrl);
    hilog.info(DOMAIN, TAG, '[verify] chapterList returned: %d items', list.length);
    if (list.length > 0) {
      hilog.info(DOMAIN, TAG, '[verify] first item: name=%s url=%s', list[0].name || '(empty)', list[0].url || '(empty)');
    }
    if (list.length < 2) {
      hilog.warn(DOMAIN, TAG, 'Source returned too few chapters: %d, skipping', list.length);
      return { ok: false, chapters: [], firstContent: '' };
    }
    hilog.info(DOMAIN, TAG, '[verify] calling chapterContent for first chapter url=%s', list[0].url.substring(0, 50));
    const testContent = await engine.chapterContent(sourceCode, list[0].url);
    hilog.info(DOMAIN, TAG, '[verify] chapterContent returned: %d chars', testContent ? testContent.length : 0);
    if (!validateChapterResult(list, testContent)) {
      hilog.warn(DOMAIN, TAG, 'Source returned short content: %d chars, skipping', testContent ? testContent.length : 0);
      return { ok: false, chapters: [], firstContent: '' };
    }
    hilog.info(DOMAIN, TAG, 'Source verified OK: %d chapters, content len=%d', list.length, testContent.length);
    return { ok: true, chapters: list, firstContent: testContent };
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'Source failed: %s', (e as Error).message);
    return { ok: false, chapters: [], firstContent: '' };
  }
}
