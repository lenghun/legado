import { display } from '@kit.ArkUI';
import { paginate, estimateAdvance, PageLayoutResult, calcLayoutForScreen } from '@audiobook/reader-core';
import { TTSManager } from '@audiobook/playback-tts';
import { AVSessionManager } from '@audiobook/playback-tts';
import { preloadAdjacentChapters } from '../common/ChapterListLoader';
import { BookSourceEngine, ChapterItem } from '../common/BookSourceEngine';
import { ReaderPageControls } from '../common/ReaderPageControls';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ReaderPageHelper';

export interface PagePara { text: string; isReading: boolean; }

export function calcPageLayout(statusBarInset: number, fontSize: number, lineHeight: number,
  paddingH: number, paddingTop: number, paddingBottom: number, pageIndicatorHeight: number): PageLayoutResult {
  let result: PageLayoutResult = { charsPerLine: 38, linesPerPage: 20 };
  try {
    const disp = display.getDefaultDisplaySync();
    const sw = disp.width / disp.densityPixels;
    const sh = disp.height / disp.densityPixels;
    result = calcLayoutForScreen(sw, sh, statusBarInset, fontSize, lineHeight,
      paddingH, paddingTop, paddingBottom, pageIndicatorHeight);
  } catch (e) { hilog.error(0x9901, TAG, 'calcPageLayout failed: %s', (e as Error).message); }
  return result;
}

export interface PageState {
  paragraphs: string[];
  pageContent: string[];
  pageParaStart: number[];
  totalPages: number;
}

export function buildPages(state: PageState, paragraphs: string[], charsPerLine: number,
  linesPerPage: number, indentChars: number): void {
  const result = paginate(paragraphs, charsPerLine, linesPerPage, indentChars, estimateAdvance);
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
    tts.init().then(() => {
      // 2026-11-02审计A6：旧代码冷启动分支只 speak 不 setPlaying → 无心跳、无长时任务、无保活流，
      // 退后台必掉保活（比"会话为空"更隐蔽）。这里与引擎就绪分支对齐。
      tts.speak(pageText);
      AVSessionManager.getInstance().setPlaying(true, readChars);
    }).catch((e: Error) => {
      AVSessionManager.getInstance().setPlaying(false, readChars);
    });
  }
}

export function preloadNextPageText(tts: TTSManager, pageContent: string[],
  currentPage: number, totalPages: number, chapterIdx: number = 0): void {
  // 2026-11-02审计A4：预读带「章:页」令牌，消费时校验，防止翻页/换章后把陈旧队列当下一页读
  if (currentPage < totalPages - 1) {
    const nextPage: number = currentPage + 1;
    const t: string = pageContent[nextPage] || '';
    tts.preloadNextChunksWithToken(t, `${chapterIdx}:${nextPage}`);
  } else {
    tts.clearPreload();
  }
}
