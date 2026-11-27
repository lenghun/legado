import { display } from '@kit.ArkUI';
import { paginate } from '@audiobook/playback-core';
import { TTSManager } from '@audiobook/playback-tts';
import { AVSessionManager } from '@audiobook/playback-tts';
import { preloadAdjacentChapters } from '../common/ChapterListLoader';
import { BookSourceEngine, ChapterItem } from '../common/BookSourceEngine';
import { ReaderPageControls } from '../common/ReaderPageControls';
import { READER_FONT_MIN, READER_FONT_MAX, READER_FONT_DEFAULT } from '../common/StyleSpec';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'ReaderPageHelper';

export interface PagePara { text: string; isReading: boolean; }

export interface PageLayoutResult { charsPerLine: number; linesPerPage: number; }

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

/**
 * 排版前进宽度估算（以全角字宽 = 1.0 为单位）。
 * 为什么不再用「字符数 = 行宽」：中文全角字宽 ≈ fontSize，但 ASCII 字母/数字/半角标点
 * 实际只有约一半宽。旧算法把它们也按全角算，等于高估了每行所需行数，
 * 于是「小字号 + 大量英文/数字/标点」的书每页都填不满，底部空出约 1/4。
 * 这里按字符类别给出保守（偏宽）的估计：宁可少排一行，也不能把行撑破。
 */
export function estimateAdvance(text: string): number {
  let units = 0;
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i);
    if (code >= 0x2E80 && code <= 0x9FFF) { units += 1; }        // CJK 表意/假名/谚文
    else if (code >= 0xFF00 && code <= 0xFF60) { units += 1; }   // 全角 ASCII/标点
    else if (code >= 0x3000 && code <= 0x303F) { units += 1; }   // CJK 标点（。、，等）
    else if (code >= 0x2018 && code <= 0x201D) { units += 1; }     // 中文弯引号在正文里按全角
    else if (code === 0x2014 || code === 0x2026) { units += 1; }   // 破折号/省略号（中文排版全角）
    else if (code >= 0x2000 && code <= 0x206F) { units += 0.6; }   // 其余常用标点
    else if (code === 0x20) { units += 0.5; }                    // 空格
    else if (code < 0x80) { units += 0.52; }                     // 半角字母/数字/符号
    else { units += 1; }                                         // 其它按全角兜底（保守）
  }
  return units;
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

// === v2.3 字号调节（设计27，简报16） ===
export const READER_FONT_SIZE_KEY: string = 'reader_font_size';

/** 行距随字号等比缩放（1.75 倍）：24 号 → 42，与旧硬编码 LINE_HEIGHT=42 完全一致 */
export function lineHeightForFontSize(fontSize: number): number {
  return Math.round(fontSize * 1.75);
}

/** 字号夹取 [16,32]；NaN 回落默认 24 */
export function clampFontSize(size: number): number {
  if (isNaN(size)) { return READER_FONT_DEFAULT; }
  const rounded = Math.round(size);
  return Math.max(READER_FONT_MIN, Math.min(READER_FONT_MAX, rounded));
}

/** A−/A+ 步进（先夹取再步进，越界自然停住） */
export function stepFontSize(size: number, delta: number): number {
  return clampFontSize(clampFontSize(size) + delta);
}

/** 提交门（简报19 B4）：拖动预览值与已提交值 clamp 后相等 → 松手不落盘不重排 */
export function shouldCommitFontSize(previewed: number, committed: number): boolean {
  return clampFontSize(previewed) !== clampFontSize(committed);
}

/** 存储值解析：非数字/越界回落默认 24 */
export function parseStoredFontSize(raw: string): number {
  const parsed = parseInt(raw, 10);
  if (isNaN(parsed)) { return READER_FONT_DEFAULT; }
  if (parsed < READER_FONT_MIN || parsed > READER_FONT_MAX) { return READER_FONT_DEFAULT; }
  return parsed;
}

/** 段落锚点反查页码：paraStart 单调不减，取最后一个起始段 ≤ paraIdx 的页（空/越界 → 0） */
export function locatePageByParagraph(pageParaStart: number[], paraIdx: number): number {
  let page = 0;
  for (let i = 0; i < pageParaStart.length; i++) {
    if (pageParaStart[i] <= paraIdx) { page = i; } else { break; }
  }
  return page;
}

/** 朗读/阅读锚点捕获：当前页 + 页内段下标 → 全局段下标（暂停态 readingParaIdx=-1 → 页首段；空内容 → 0） */
export function captureReadingAnchor(pageParaStart: number[], currentPage: number, readingParaIdx: number): number {
  if (pageParaStart.length === 0) { return 0; }
  const base = pageParaStart[currentPage] || 0;
  return readingParaIdx >= 0 ? base + readingParaIdx : base;
}

/** calcPageLayout 纯核心：固定屏幕尺寸直测（node 下无 display，走此入口） */
export function calcLayoutForScreen(screenW: number, screenH: number, statusBarInset: number,
  fontSize: number, lineHeight: number, paddingH: number, paddingTop: number,
  paddingBottom: number, pageIndicatorHeight: number): PageLayoutResult {
  const cpl = Math.floor((screenW - paddingH * 2) / fontSize);
  const lpp = Math.floor((screenH - statusBarInset - paddingTop - paddingBottom - pageIndicatorHeight) / lineHeight) - 1;
  return { charsPerLine: cpl, linesPerPage: lpp };
}
