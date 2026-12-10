import { display } from '@kit.ArkUI';
import { paginate, estimateAdvance, PageLayoutResult, calcLayoutForScreen } from '@audiobook/reader-core';
import { buildPageSpeechUnits, SpeechUnitPlan } from '@audiobook/playback-core';
import { TTSManager } from '@audiobook/playback-adapter';
import { AVSessionManager } from '@audiobook/playback-adapter';
import { preloadAdjacentChapters } from './ChapterListLoader';
import { ContentCache } from './ContentCache';
import { LocalBookManager } from '../bookshelf/LocalBookManager';
import { prepareChapterText } from './TextPurifySetting';
import { BookSourceEngine, ChapterItem } from '../source/BookSourceEngine';
import { ReaderPageControls } from './ReaderPageControls';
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

/**
 * 读某一页。返回 false = 这一页没有可朗读的段落（空页，或只有分隔线与页码），
 * 调用方必须跳页 —— 否则朗读会静默停在这一页（在线通道连请求都不会发）。
 */
export function speakChapterPage(tts: TTSManager, controls: ReaderPageControls, pageContent: string[],
  currentPage: number, bookName: string, chapterList: ChapterItem[], currentIdx: number,
  indentChars: number): boolean {
  const pageText = pageContent[currentPage] || '';
  if (!pageText) { return false; }
  controls.updateAVSession(bookName, chapterList, currentIdx, pageContent);
  const readChars = calcReadChars(pageContent, currentPage);
  // 朗读单元 = 完整自然段（跨页被切断的段在这里合并成整段，读一次）。
  const plan: SpeechUnitPlan = buildPageSpeechUnits(pageContent, currentPage, indentChars);
  if (plan.units.length === 0) { return false; }
  if (tts.isEngineReady()) {
    tts.speakUnits(plan); AVSessionManager.getInstance().setPlaying(true, readChars);
  } else {
    tts.init().then(() => {
      // 2026-11-02审计A6：旧代码冷启动分支只 speak 不 setPlaying → 无心跳、无长时任务、无保活流，
      // 退后台必掉保活（比"会话为空"更隐蔽）。这里与引擎就绪分支对齐。
      tts.speakUnits(plan);
      AVSessionManager.getInstance().setPlaying(true, readChars);
    }).catch((e: Error) => {
      AVSessionManager.getInstance().setPlaying(false, readChars);
    });
  }
  return true;
}

export function preloadNextPageText(tts: TTSManager, pageContent: string[],
  currentPage: number, totalPages: number, chapterIdx: number = 0, indentChars: number = 2): void {
  // 2026-11-02审计A4：预读带「章:页」令牌，消费时校验，防止翻页/换章后把陈旧队列当下一页读
  if (currentPage < totalPages - 1) {
    const nextPage: number = currentPage + 1;
    const plan: SpeechUnitPlan = buildPageSpeechUnits(pageContent, nextPage, indentChars);
    tts.preloadNextUnits(plan, `${chapterIdx}:${nextPage}`);
    // 双保险：直接把下一页单元交给引擎预热，不依赖 peek 的时序 ——
    // 翻页那一下必须是缓存命中，不能赌队列已就绪。
    tts.warmPageUnits(plan);
  } else {
    tts.clearPreload();
  }
}

/**
 * 章节正文 → 段落数组（首段固定是章节标题）。
 * ReaderContentController 建页与「下一章首页预热」必须用同一份构造规则，否则文本差一个前缀就命中不了缓存。
 */
export function buildChapterParagraphs(text: string, chapterName: string,
  sourceCode: string, chapterIdx: number): string[] {
  const paras: string[] = text ? text.split(/[\n]+/).filter((p: string) => p.trim().length > 0) : [];
  const title: string = (sourceCode === 'local' || chapterName.startsWith('第'))
    ? chapterName : `第${chapterIdx + 1}章 ${chapterName}`;
  paras.unshift(title);
  return paras;
}

export interface NextChapterWarmInput {
  sourceCode: string;
  chapterList: ChapterItem[];
  bookKey: string;
  bookUrl: string;
  currentIdx: number;
  totalChapters: number;
  charsPerLine: number;
  linesPerPage: number;
  indentChars: number;
}

/**
 * 章末预热「下一章首页」的音频。
 *
 * 翻章那一刻的静默由两段组成：加载正文（可能走网络）+ 首页首段合成（实测 2~5 秒）。
 * 正文加载挡不住，但首段合成可以提前做掉：用当前排版把下一章分一次页，取出真正的第一页文本，
 * 交给在线引擎按同样的切段规则预热。翻章后 loadContent → speak 首段直接命中缓存。
 *
 * 只在正文已经在缓存里时出手（ContentCache 命中 / 本地书直读），绝不在这里发网络请求：
 * 预读是优化，不能因为预热把主流程拖慢或引入失败路径。
 */
export function warmNextChapterFirstPage(tts: TTSManager, input: NextChapterWarmInput): boolean {
  if (input.currentIdx >= input.totalChapters - 1) { return false; }
  const next: ChapterItem = input.chapterList[input.currentIdx + 1];
  if (!next) { return false; }
  let raw: string = '';
  if (input.sourceCode === 'local') {
    raw = LocalBookManager.getInstance().getChapterContent(input.bookUrl || input.bookKey, input.currentIdx + 1);
  } else {
    raw = ContentCache.getInstance().getChapterContent(next.url) || '';
  }
  if (!raw) { return false; }
  // 与阅读页同一条净化入口（sanitize + 广告净化）：这里多删/少删一个字，预热音频就接不上翻页首段
  const text: string = prepareChapterText(raw, next.name);
  if (!text.trim()) { return false; }
  const paras: string[] = buildChapterParagraphs(text, next.name, input.sourceCode, input.currentIdx + 1);
  const res = paginate(paras, input.charsPerLine, input.linesPerPage, input.indentChars, estimateAdvance);
  const plan: SpeechUnitPlan = buildPageSpeechUnits(res.content, 0, input.indentChars);
  if (plan.units.length === 0) { return false; }
  tts.warmPageUnits(plan);
  return true;
}
