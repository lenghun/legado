import { display } from '@kit.ArkUI';
import { paginate } from '../common/Pagination';
import { TTSManager } from '../common/TTSManager';
import { AVSessionManager } from '../common/AVSessionManager';
import { preloadAdjacentChapters } from '../common/ChapterListLoader';
import { BookSourceEngine, ChapterItem } from '../common/BookSourceEngine';
import { ReaderPageControls } from '../common/ReaderPageControls';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ReaderPageHelper';

export interface PagePara { text: string; isReading: boolean; }

export interface PageLayoutResult { charsPerLine: number; linesPerPage: number; }

export function calcPageLayout(statusBarInset: number, fontSize: number, lineHeight: number,
  paddingH: number, paddingTop: number, paddingBottom: number, pageIndicatorHeight: number): PageLayoutResult {
  let cpl = 38;
  let lpp = 20;
  try {
    const disp = display.getDefaultDisplaySync();
    const sw = disp.width / disp.densityPixels;
    const sh = disp.height / disp.densityPixels;
    cpl = Math.floor((sw - paddingH * 2) / fontSize);
    lpp = Math.floor((sh - statusBarInset - paddingTop - paddingBottom - pageIndicatorHeight) / lineHeight) - 1;
  } catch (e) { hilog.error(0x9901, TAG, 'calcPageLayout failed: %s', (e as Error).message); }
  return { charsPerLine: cpl, linesPerPage: lpp };
}

export interface PageState {
  paragraphs: string[];
  pageContent: string[];
  pageParaStart: number[];
  totalPages: number;
}

export function buildPages(state: PageState, paragraphs: string[], charsPerLine: number,
  linesPerPage: number, indentChars: number): void {
  const result = paginate(paragraphs, charsPerLine, linesPerPage, indentChars);
  state.pageContent = result.content;
  state.pageParaStart = result.paraStart;
  state.totalPages = state.pageContent.length;
}

export function updatePageParas(pageContent: string[], currentPage: number,
  readingParaIdx: number): PagePara[] {
  const raw = pageContent[currentPage] || '';
  const paras = raw.split('\n').filter((s: string) => s.length > 0);
  const highlightIdx = (readingParaIdx >= 0 && readingParaIdx < paras.length) ? readingParaIdx : -1;
  return paras.map((p: string, idx: number): PagePara => {
    return { text: p, isReading: idx === highlightIdx };
  });
}

export function preloadAdjacent(engine: BookSourceEngine, sourceCode: string,
  chapterList: ChapterItem[], currentIdx: number, totalChapters: number, preloadForward: boolean): void {
  preloadAdjacentChapters(engine, sourceCode, chapterList, currentIdx, totalChapters, preloadForward);
}

export function calcReadChars(pageContent: string[], upToPage: number): number {
  let readChars = 0;
  for (let i = 0; i < upToPage; i++) { readChars += (pageContent[i] || '').replace(/\s/g, '').length; }
  return readChars;
}

export function speakChapterPage(tts: TTSManager, controls: ReaderPageControls, pageContent: string[],
  currentPage: number, bookName: string, chapterList: ChapterItem[], currentIdx: number): void {
  const pageText = pageContent[currentPage] || '';
  if (!pageText) return;
  controls.updateAVSession(bookName, chapterList, currentIdx, pageContent);
  const readChars = calcReadChars(pageContent, currentPage);
  if (tts.isEngineReady()) {
    tts.speak(pageText); AVSessionManager.getInstance().setPlaying(true, readChars);
  } else {
    tts.init().then(() => { tts.speak(pageText); }).catch((e: Error) => {
      AVSessionManager.getInstance().setPlaying(false, readChars);
    });
  }
}

export function preloadNextPageText(tts: TTSManager, pageContent: string[],
  currentPage: number, totalPages: number): void {
  if (currentPage < totalPages - 1) {
    const t = pageContent[currentPage + 1] || '';
    if (t) tts.preloadNextChunks(t);
  }
}

/**
 * handlePageComplete 用户导航豁免判定（纯函数，可UT）。
 * 用户手势跨章（flipLeft/flipRight 跨章分支）后，落在的"最后一页"读完时不自动跳章、
 * 不自动翻页，停在本页。pending=true → 跳过自动推进（消费一次性豁免标记）。
 */
export function shouldSkipAutoAdvance(userNavPending: boolean): boolean {
  return userNavPending;
}
