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

export function validateChapterResult(list: ChapterItem[], content: string): boolean {
  if (!list || list.length === 0) return false;
  if (!content || content.trim().length === 0) return false;
  return true;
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
    hilog.info(DOMAIN, TAG, 'Source verified OK: %d chapters, content len=%d', list.length, testContent ? testContent.length : 0);
    return { ok: true, chapters: list, firstContent: testContent };
  } catch (e) {
    hilog.warn(DOMAIN, TAG, 'Source failed: %s', (e as Error).message);
    return { ok: false, chapters: [], firstContent: '' };
  }
}
