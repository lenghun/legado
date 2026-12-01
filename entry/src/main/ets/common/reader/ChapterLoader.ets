import type { IBookSourceEngine } from '@audiobook/source-core';
import { BookInfo, ChapterItem } from '../source/BookSourceEngine';
import { validateChapterText } from '@audiobook/source-core';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ChapterLoader';
const DOMAIN = 0x9901;

export interface ChapterLoadResult {
  ok: boolean;
  chapters: ChapterItem[];
  firstContent: string;
}

export function validateChapterResult(list: ChapterItem[], content: string): boolean {
  if (!list) return false;
  return list.length >= 0;
}

export async function verifyAndLoadChapters(
  engine: IBookSourceEngine, sourceCode: string, bookUrl: string
): Promise<ChapterLoadResult> {
  try {
    const info: BookInfo = await engine.bookInfo(sourceCode, bookUrl);
    const tocUrl: string = (info && info.tocUrl) ? info.tocUrl : bookUrl;
    const list = await engine.chapterList(sourceCode, tocUrl);
    if (list.length === 0) {
      hilog.info(DOMAIN, TAG, 'Source returned 0 chapters, will try alternatives');
      return { ok: false, chapters: [], firstContent: '' };
    }
    const testContent = await engine.chapterContent(sourceCode, list[0].url);
    // P0-2: 试读第1章做可读性校验（替代恒真校验），不通过 → ok=false 触发备选源 fallback
    const v = validateChapterText(testContent);
    if (!v.ok) {
      hilog.warn(DOMAIN, TAG, 'First chapter failed readability check: %s', v.reason);
      return { ok: false, chapters: [], firstContent: '' };
    }
    hilog.info(DOMAIN, TAG, 'Source verified OK: %d chapters, content len=%d', list.length, testContent ? testContent.length : 0);
    return { ok: true, chapters: list, firstContent: testContent };
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'Source failed: %s', (e as Error).message);
    return { ok: false, chapters: [], firstContent: '' };
  }
}
