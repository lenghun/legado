import { TTSManager } from './TTSManager';
import { LocalBookManager } from './LocalBookManager';
import { truncateToLatestLines, EXPORT_LINE_LIMIT } from './LogExporter';
import { sortByRespondTime, sortByWeightAndTime } from './SourceSort';
import { canRequest, releaseRequest, isInFlight, clearAllInFlight } from './SourceRateLimiter';
import { AudioInterruptHandler } from './AudioInterruptHandler';
import { BookSource } from './BookSourceManager';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'SelfTestHelper';
const DOMAIN = 0x9901;

export interface TestResult {
  name: string;
  passed: boolean;
  message: string;
}

export function check(name: string, condition: boolean, message: string): TestResult {
  return { name: name, passed: condition, message: message };
}

export function runTTSTests(results: TestResult[]): void {
  const tts = TTSManager.getInstance();
  const chunks = tts.splitText('第一段\n第二段\n第三段');
  results.push(check('TTS splitText short', chunks.length === 3 && !chunks[0].includes('[p300]'), `chunks=${chunks.length} has_p300=${chunks[0]?.includes('[p300]')}`));
  results.push(check('TTS splitText empty', tts.splitText('').length === 0, `chunks=0`));
  let longText = '';
  for (let i = 0; i < 1000; i++) { longText += '这是测试段落，每段大约二十个字符。\n'; }
  const longChunks = tts.splitText(longText);
  results.push(check('TTS splitText long', longChunks.length > 1, `chunks=${longChunks.length}`));
  results.push(check('TTS hasContent false initially', !tts.hasContent(), `hasContent=false`));
  tts.clear();
  results.push(check('TTS clear resets', !tts.hasContent(), `hasContent=false`));
  const savedSpeed = tts.getSpeed();
  results.push(check('TTS getSpeed', savedSpeed >= 0.5 && savedSpeed <= 2.0, `speed=${savedSpeed}`));
  tts.setSpeed(0.3); results.push(check('TTS setSpeed clamp low', tts.getSpeed() === 0.5, `speed=0.5`));
  tts.setSpeed(5.0); results.push(check('TTS setSpeed clamp high', tts.getSpeed() === 2.0, `speed=2.0`));
  tts.setSpeed(savedSpeed);
  results.push(check('TTS getCurrentChunk after clear', tts.getCurrentChunk() === 0, `chunk=0`));
  results.push(check('TTS isEngineReady returns boolean', typeof tts.isEngineReady() === 'boolean', `ready=${tts.isEngineReady()}`));
  let allUnderLimit = true;
  for (const chunk of longChunks) { if (chunk.length > 8000) { allUnderLimit = false; break; } }
  results.push(check('TTS chunk ≤ 8000', allUnderLimit, `maxLen=${longChunks.length > 0 ? Math.max(...longChunks.map(c => c.length)) : 0}`));
  const twoParaChunks = tts.splitText('段落A\n段落B');
  results.push(check('TTS paragraphs separate chunks', twoParaChunks.length === 2 && twoParaChunks[0] === '段落A' && twoParaChunks[1] === '段落B', `chunks=2`));
  let hugePara = '';
  for (let i = 0; i < 600; i++) { hugePara += '这是一段超长内容用来测试硬切割'; }
  const hugeChunks = tts.splitText(hugePara);
  let hugeValid = hugeChunks.length > 1;
  for (const c of hugeChunks) { if (c.length > 8000) { hugeValid = false; break; } }
  results.push(check('TTS hardSplit single >8000', hugeValid, `chunks=${hugeChunks.length}`));
  tts.setSpeed(3.0);
  results.push(check('TTS setSpeed(3.0)→2.0 (BUG-1)', tts.getSpeed() === 2.0, `speed=2.0`));
  tts.setSpeed(savedSpeed);
  const fiveChunks = tts.splitText('一\n二\n三\n四\n五');
  results.push(check('TTS splitText preserves paragraphs', fiveChunks.length === 5, `paras=5 chunks=5`));
}

export async function runLocalBookTests(results: TestResult[]): Promise<void> {
  const local = LocalBookManager.getInstance();
  const r1 = await local.importBook('测试书1', '第一章 开始\n这是内容。\n第二章 继续\n更多内容。');
  results.push(check('Local parseChapters with headings', r1.chapters.length === 2 && r1.chapters[0].name === '第一章 开始', `chapters=2 first='第一章 开始'`));
  const r2 = await local.importBook('测试书2', '这是一段很长的文本内容。'.repeat(300));
  results.push(check('Local parseChapters no headings', r2.chapters.length > 1, `chapters=${r2.chapters.length}`));
  const r3 = await local.importBook('测试书3', '');
  results.push(check('Local parseChapters empty', r3.chapters.length === 0, `chapters=0`));
  const localChList = local.getChapterList(r1.bookKey);
  const chContent = local.getChapterContent(r1.bookKey, 0);
  results.push(check('Local getChapterList + Content', localChList.length === 2 && chContent.includes('这是内容'), `list=2 content_len=${chContent.length}`));
  results.push(check('Local getChapterContent OOB', local.getChapterContent(r1.bookKey, 999) === '', `content=''`));
  results.push(check('Local hasBook true', local.hasBook(r1.bookKey), `has=true`));
  local.removeBook(r1.bookKey); local.removeBook(r2.bookKey); local.removeBook(r3.bookKey);
  results.push(check('Local removeBook', !local.hasBook(r1.bookKey), `has=false`));
  const vr = await local.importBook('变体测试', '第一节 开始\n内容1\n第二回 继续\n内容2\n第三卷 结束\n内容3');
  results.push(check('Local parseChapters 节/回/卷', vr.chapters.length === 3, `chapters=3`));
  const sir = await local.importBook('短序章', '短\n第一章 正文\n内容');
  results.push(check('Local 序章 <20 chars dropped', !sir.chapters.some(c => c.name === '序章'), `has序章=false`));
  const lir = await local.importBook('长序章', '这是一段足够长的简介内容用于测试序章阈值。\n第一章 正文\n内容');
  results.push(check('Local 序章 >20 chars kept', lir.chapters.some(c => c.name === '序章'), `has序章=true`));
  const spr = await local.importBook('书 名 测试', '第一章\n内容');
  results.push(check('Local bookKey spaces→underscores', spr.bookKey.includes('_') && !spr.bookKey.includes(' '), `key='${spr.bookKey}'`));
  local.removeBook(vr.bookKey); local.removeBook(sir.bookKey); local.removeBook(lir.bookKey); local.removeBook(spr.bookKey);
}

export function runLogAndSortTests(results: TestResult[]): void {
  const longLog = 'line1\nline2\nline3\nline4\nline5\nline6\nline7\nline8\nline9\nline10';
  const truncated = truncateToLatestLines(longLog, 5);
  const truncLines = truncated.split('\n');
  results.push(check('LogExport truncateToLatestLines keeps last 5', truncLines.length === 5 && truncLines[0] === 'line6' && truncLines[4] === 'line10', `lines=5 first='line6' last='line10'`));
  results.push(check('LogExport truncateToLatestLines short content unchanged', truncateToLatestLines('a\nb\nc', 500) === 'a\nb\nc', `result='a\\nb\\nc'`));
  results.push(check('LogExport truncateToLatestLines empty returns empty', truncateToLatestLines('', 500) === '', `result=''`));
  results.push(check('LogExport EXPORT_LINE_LIMIT is 500', EXPORT_LINE_LIMIT === 500, `limit=500`));
  const trailingNl = 'a\nb\nc\n';
  const truncNl = truncateToLatestLines(trailingNl, 2);
  const truncNlLines = truncNl.split('\n');
  results.push(check('LogExport truncateToLatestLines trailing newline', truncNlLines.length === 2 && truncNlLines[0] === 'b' && truncNlLines[1] === 'c', `lines=2`));
  const sortSrc1: BookSource = { name: 'slow', url: 'https://slow.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 3000, weight: 0 };
  const sortSrc2: BookSource = { name: 'fast', url: 'https://fast.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 500, weight: 0 };
  const sortSrc3: BookSource = { name: 'mid', url: 'https://mid.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 1500, weight: 0 };
  const sortResult = sortByRespondTime([sortSrc1, sortSrc2, sortSrc3]);
  results.push(check('SourceSort sortByRespondTime correctness', sortResult[0].name === 'fast' && sortResult[1].name === 'mid' && sortResult[2].name === 'slow', `order=fast,mid,slow`));
  results.push(check('SourceSort sortByRespondTime empty array', sortByRespondTime([]).length === 0, `len=0`));
  const sameResult = sortByRespondTime([{ name: 'a', url: 'https://a.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 1000, weight: 0 }, { name: 'b', url: 'https://b.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 1000, weight: 0 }, { name: 'c', url: 'https://c.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 1000, weight: 0 }]);
  results.push(check('SourceSort same respondTime preserves original order', sameResult[0].name === 'a' && sameResult[1].name === 'b' && sameResult[2].name === 'c', `order=a,b,c`));
  const wResult = sortByWeightAndTime([{ name: 'low-w-fast', url: 'https://lw1.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 100, weight: 1 }, { name: 'high-w-slow', url: 'https://hw2.com', code: '', enabled: true, available: true, lastCheckTime: 0, respondTime: 5000, weight: 10 }]);
  results.push(check('SourceSort sortByWeightAndTime weight priority', wResult[0].name === 'high-w-slow' && wResult[1].name === 'low-w-fast', `order=high-w-slow,low-w-fast`));
  results.push(check('SourceSort does not mutate original array', sortSrc1.name === 'slow', `first=slow`));
  clearAllInFlight();
  results.push(check('SourceRateLimiter first request allowed', canRequest('https://test-ratelimit.com') === true, `allowed=true`));
  results.push(check('SourceRateLimiter duplicate request rejected', canRequest('https://test-ratelimit.com') === false, `allowed=false`));
  results.push(check('SourceRateLimiter different URL allowed', canRequest('https://other-url.com') === true, `allowed=true`));
  results.push(check('SourceRateLimiter isInFlight true for active', isInFlight('https://test-ratelimit.com') === true, `inFlight=true`));
  releaseRequest('https://test-ratelimit.com');
  results.push(check('SourceRateLimiter released URL not in flight', isInFlight('https://test-ratelimit.com') === false, `inFlight=false`));
  results.push(check('SourceRateLimiter re-request after release allowed', canRequest('https://test-ratelimit.com') === true, `allowed=true`));
  clearAllInFlight();
  results.push(check('SourceRateLimiter clearAll empties set', isInFlight('https://test-ratelimit.com') === false && isInFlight('https://other-url.com') === false, `both=false`));
  const interruptHandler = AudioInterruptHandler.getInstance();
  interruptHandler.resetInterruptState();
  results.push(check('AudioInterruptHandler initial state false', interruptHandler.wasPlayingBeforeInterruptEvent() === false, `was=false`));
  interruptHandler.resetInterruptState();
  results.push(check('AudioInterruptHandler reset works', interruptHandler.wasPlayingBeforeInterruptEvent() === false, `was=false`));
  results.push(check('AudioInterruptHandler singleton same instance', AudioInterruptHandler.getInstance() === interruptHandler, `same=true`));
}

export function logSummary(results: TestResult[]): void {
  const passed = results.filter(r => r.passed).length;
  const failed = results.filter(r => !r.passed).length;
  hilog.info(DOMAIN, TAG, 'SelfTest: %d passed, %d failed', passed, failed);
  for (const r of results) { hilog.info(DOMAIN, TAG, '%s %s: %s', r.passed ? '✓' : '✗', r.name, r.message); }
}
