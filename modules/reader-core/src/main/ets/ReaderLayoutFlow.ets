/** 阅读排版纯逻辑：不依赖 display/TTS/UI，node UT 可直接加载。 */

export const READER_FONT_MIN: number = 16;
export const READER_FONT_MAX: number = 32;
export const READER_FONT_STEP: number = 2;
export const READER_FONT_DEFAULT: number = 24;
export const READER_FONT_SIZE_KEY: string = 'reader_font_size';

export interface PageLayoutResult { charsPerLine: number; linesPerPage: number; }

/** 排版前进宽度估算（以全角字宽 = 1.0 为单位）。
 * 中文全角字宽 ≈ fontSize，ASCII/半角标点只有约一半宽；按字符类别给保守估计，
 * 宁可少排一行，也不能把行撑破。 */
export function estimateAdvance(text: string): number {
  let units = 0;
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i);
    if (code >= 0x2E80 && code <= 0x9FFF) { units += 1; }
    else if (code >= 0xFF00 && code <= 0xFF60) { units += 1; }
    else if (code >= 0x3000 && code <= 0x303F) { units += 1; }
    else if (code >= 0x2018 && code <= 0x201D) { units += 1; }
    else if (code === 0x2014 || code === 0x2026) { units += 1; }
    else if (code >= 0x2000 && code <= 0x206F) { units += 0.6; }
    else if (code === 0x20) { units += 0.5; }
    else if (code < 0x80) { units += 0.52; }
    else { units += 1; }
  }
  return units;
}

/** 行距随字号等比缩放（1.75 倍）：24 号 → 42。 */
export function lineHeightForFontSize(fontSize: number): number {
  return Math.round(fontSize * 1.75);
}

/** 字号夹取 [16,32]；NaN 回落默认 24。 */
export function clampFontSize(size: number): number {
  if (isNaN(size)) { return READER_FONT_DEFAULT; }
  const rounded = Math.round(size);
  return Math.max(READER_FONT_MIN, Math.min(READER_FONT_MAX, rounded));
}

export function stepFontSize(size: number, delta: number): number {
  return clampFontSize(clampFontSize(size) + delta);
}

export function shouldCommitFontSize(previewed: number, committed: number): boolean {
  return clampFontSize(previewed) !== clampFontSize(committed);
}

export function parseStoredFontSize(raw: string): number {
  const parsed = parseInt(raw, 10);
  if (isNaN(parsed)) { return READER_FONT_DEFAULT; }
  if (parsed < READER_FONT_MIN || parsed > READER_FONT_MAX) { return READER_FONT_DEFAULT; }
  return parsed;
}

/** 段落锚点反查页码：paraStart 单调不减，取最后一个起始段 ≤ paraIdx 的页。 */
export function locatePageByParagraph(pageParaStart: number[], paraIdx: number): number {
  let page = 0;
  for (let i = 0; i < pageParaStart.length; i++) {
    if (pageParaStart[i] <= paraIdx) { page = i; } else { break; }
  }
  return page;
}

/** 朗读/阅读锚点捕获：当前页 + 页内段下标 → 全局段下标。 */
export function captureReadingAnchor(pageParaStart: number[], currentPage: number, readingParaIdx: number): number {
  if (pageParaStart.length === 0) { return 0; }
  const base = pageParaStart[currentPage] || 0;
  return readingParaIdx >= 0 ? base + readingParaIdx : base;
}

/** 固定屏幕尺寸的排版计算（node UT 直接调用；display 读取留在 ReaderPageHelper）。 */
export function calcLayoutForScreen(screenW: number, screenH: number, statusBarInset: number,
  fontSize: number, lineHeight: number, paddingH: number, paddingTop: number,
  paddingBottom: number, pageIndicatorHeight: number): PageLayoutResult {
  const cpl = Math.floor((screenW - paddingH * 2) / fontSize);
  const lpp = Math.floor((screenH - statusBarInset - paddingTop - paddingBottom - pageIndicatorHeight) / lineHeight) - 1;
  return { charsPerLine: cpl, linesPerPage: lpp };
}
