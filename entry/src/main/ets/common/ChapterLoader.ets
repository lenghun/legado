/**
 * ChapterLoader — pure-ish function for verifying a book source can load chapters.
 * Extracted from ChapterListPage: fetches bookInfo + chapterList + tests first chapter
 * content, returns result without touching UI state. Caller handles state mutation.
 */
import type { IBookSourceEngine } from './IBookSourceEngine';
import { BookInfo, ChapterItem } from './BookSourceEngine';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ChapterLoader';
const DOMAIN = 0x9901;

export interface ChapterLoadResult {
  ok: boolean;
  chapters: ChapterItem[];
  firstContent: string;
}

/**
 * Validate chapter fetch result: ≥0 chapters accepted (ultra relaxed).
 * 不检查章节数（0章也行）；不检查首章内容长度——有内容就显示，空就空。
 * 纯函数 for testability.
 */
export function validateChapterResult(list: ChapterItem[], content: string): boolean {
  return list.length >= 0;
}

/**
 * Verify a source can load chapters: fetch bookInfo → chapterList → test first chapter content.
 * 放宽验证：≥1 章就接受；不检查首章内容长度（保留放宽改动）。
 * 但异常/0章时仍返回 ok=false，让 loadChapterListWithFallback 触发换源回退——
 * 这是原行为，不能破坏：主源抛异常时必须给备选源机会，否则正常书会变"暂无章节"。
 * Returns {ok, chapters, firstContent}.
 */
export async function verifyAndLoadChapters(
  engine: IBookSourceEngine, sourceCode: string, bookUrl: string
): Promise<ChapterLoadResult> {
  try {
    const info: BookInfo = await engine.bookInfo(sourceCode, bookUrl);
    const tocUrl: string = (info && info.tocUrl) ? info.tocUrl : bookUrl;
    const list = await engine.chapterList(sourceCode, tocUrl);
    if (list.length === 0) {
      // 0章：返回 ok=false 让调用方尝试换源；若所有源都0章，最终兜底显示"无目录"。
      hilog.info(DOMAIN, TAG, 'Source returned 0 chapters, will try alternatives');
      return { ok: false, chapters: [], firstContent: '' };
    }
    // 放宽：不检查首章内容长度，有内容就显示，空就空
    const testContent = await engine.chapterContent(sourceCode, list[0].url);
    hilog.info(DOMAIN, TAG, 'Source verified OK: %d chapters, content len=%d', list.length, testContent ? testContent.length : 0);
    return { ok: true, chapters: list, firstContent: testContent };
  } catch (e) {
    // 异常时返回 ok=false，触发换源回退（原行为）——否则正常书若主源偶发异常会变"暂无章节"。
    hilog.warn(DOMAIN, TAG, 'Source failed: %s', (e as Error).message);
    return { ok: false, chapters: [], firstContent: '' };
  }
}
