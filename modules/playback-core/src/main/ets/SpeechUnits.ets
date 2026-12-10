/**
 * SpeechUnits.ets — 把「一页的排版文本」还原成「待朗读的完整段落」。
 *
 * 为什么需要这一层：
 * 分页算法（reader-core/Pagination）按行装填，一个自然段放不下时会被切成两半，
 * 前半留在第 N 页末尾、后半出现在第 N+1 页开头（且续接行没有段首缩进）。
 * 如果按页各自朗读，同一段就会被拆成两次请求、听起来像"读了两遍/断了半句"。
 *
 * 这里的规则：
 * - 朗读单元 = 一个完整自然段（不再按字数硬切）；
 * - 段首归属于「段落结束的那一页」：本页末尾若续接到下一页，这半句本页不读，
 *   留到下一页与后半合并成整段读一次；
 * - 本页首行若是上一页某段的下半，则向前回溯把所有续接行拼回来，补齐整段。
 * - 纯符号（分隔线、装饰符）与单个字母/数字（页码、选项标记）不进队列：
 *   这类行发出去只会换回一段没内容的声音，还白占一次合成请求。
 *
 * 纯逻辑、无 ohos 依赖，node UT 可测。
 */

const FULL_WIDTH_SPACE = '\u3000';

export interface SpeechUnitPlan {
  /** 待朗读的完整段落，顺序与本页视觉顺序一致。 */
  units: string[];
  /** 每个单元在本页文本行中的起始行号（阅读页高亮换算用，未去除缩进前的行下标）。 */
  unitLines: number[];
}

export function splitPageLines(text: string): string[] {
  if (!text) { return []; }
  return text.split('\n').filter((s: string) => s.length > 0);
}

/** 行首是否有段首缩进：有缩进 = 新段开始；无缩进 = 上一页该段的下半截。 */
export function isParagraphStart(line: string, indentChars: number): boolean {
  if (indentChars <= 0) { return true; }
  if (line.length < indentChars) { return false; }
  for (let i = 0; i < indentChars; i++) {
    if (line.charAt(i) !== FULL_WIDTH_SPACE) { return false; }
  }
  return true;
}

/** 去掉段首缩进（续接行没有缩进，直接 trim）。 */
export function stripLeadingIndent(line: string, indentChars: number): string {
  if (isParagraphStart(line, indentChars)) {
    return line.substring(indentChars).trim();
  }
  return line.trim();
}

/**
 * 可朗读性判定：纯符号与单个字母/数字不进朗读队列。
 *
 * 正文里真的会出现这类行 —— 分隔线 `***`/`——`/`……`、装饰符 `◆◆◆`、页码 `1`、选项标记 `A`。
 * 发给语音服务只会换回一段没有内容的声音，还白占一次合成请求。
 *
 * 口径 = 去掉空白/标点/符号后还剩几个「承载语义的字形」：
 * - 0 个 → 纯符号，跳过；
 * - 1 个且是字母/数字 → 页码或标记，跳过；
 * - 1 个但是汉字/假名 → 保留（单字成段是正文，诗歌与强调都这么写）；
 * - ≥2 个 → 保留（两个字母的 "OK" 是台词，照读）。
 */
export function isReadableGlyph(code: number): boolean {
  if (code >= 0x4E00 && code <= 0x9FFF) { return true; }   // 汉字基本区
  if (code >= 0x3400 && code <= 0x4DBF) { return true; }   // 汉字扩展 A
  if (code >= 0x3040 && code <= 0x30FF) { return true; }   // 日文假名
  if (code >= 0xAC00 && code <= 0xD7AF) { return true; }   // 谚文
  if (code >= 0x0E00 && code <= 0x0E7F) { return true; }   // 泰文
  if (code >= 0x0400 && code <= 0x04FF) { return true; }   // 西里尔
  if (code >= 0x0370 && code <= 0x03FF) { return true; }   // 希腊
  if (code >= 0x00C0 && code <= 0x024F) { return code !== 0x00D7 && code !== 0x00F7; } // 拉丁扩展，去掉 × ÷
  if (code >= 0x30 && code <= 0x39) { return true; }       // 0-9
  if (code >= 0x41 && code <= 0x5A) { return true; }       // A-Z
  if (code >= 0x61 && code <= 0x7A) { return true; }       // a-z
  if (code >= 0xFF10 && code <= 0xFF19) { return true; }   // 全角 ０-９
  if (code >= 0xFF21 && code <= 0xFF3A) { return true; }   // 全角 Ａ-Ｚ
  if (code >= 0xFF41 && code <= 0xFF5A) { return true; }   // 全角 ａ-ｚ
  return false;
}

/** 单个拉丁字母或数字：页码、选项标记、分卷编号，读出来没有意义。 */
function isLatinOrDigitGlyph(code: number): boolean {
  if (code >= 0x30 && code <= 0x39) { return true; }
  if (code >= 0x41 && code <= 0x5A) { return true; }
  if (code >= 0x61 && code <= 0x7A) { return true; }
  if (code >= 0xFF10 && code <= 0xFF19) { return true; }
  if (code >= 0xFF21 && code <= 0xFF3A) { return true; }
  return code >= 0xFF41 && code <= 0xFF5A;
}

/** 该段是否值得朗读：见本段开头的口径说明。 */
export function isSpeakableUnit(text: string): boolean {
  if (!text) { return false; }
  let count: number = 0;
  let firstCode: number = -1;
  for (let i: number = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (!isReadableGlyph(code)) { continue; }
    count++;
    if (count === 1) {
      firstCode = code;
    } else {
      return true;
    }
  }
  if (count === 0) { return false; }
  return !isLatinOrDigitGlyph(firstCode);
}

/** 只把说得出来的段落放进队列；unitLines 同步跳过，行号仍指向原文行（高亮换算不受影响）。 */
function appendUnit(units: string[], unitLines: number[], text: string, line: number): void {
  if (!isSpeakableUnit(text)) { return; }
  units.push(text);
  unitLines.push(line);
}

/**
 * 向前回溯，把「本页之前、属于同一段」的续接行全部拼回来。
 * 从上一页末行往回收，遇到段首行（有缩进）就停 —— 那就是这一段的开头。
 */
export function collectCarryBefore(pageContent: string[], page: number, indentChars: number): string {
  const parts: string[] = [];
  let p = page - 1;
  while (p >= 0) {
    const lines: string[] = splitPageLines(pageContent[p]);
    for (let i = lines.length - 1; i >= 0; i--) {
      if (isParagraphStart(lines[i], indentChars)) {
        parts.unshift(stripLeadingIndent(lines[i], indentChars));
        return parts.join('');
      }
      parts.unshift(lines[i].trim());
    }
    p--;
  }
  return parts.join('');
}

/**
 * 生成一页的朗读单元。
 *
 * @param pageContent 整章分页结果（需要下一页首行来判断本页末行是否被切断）
 * @param page 目标页
 * @param indentChars 段首缩进字数（与分页时的入参一致）
 */
export function buildPageSpeechUnits(pageContent: string[], page: number,
  indentChars: number): SpeechUnitPlan {
  const units: string[] = [];
  const unitLines: number[] = [];
  if (page < 0 || page >= pageContent.length) { return { units: units, unitLines: unitLines }; }
  const lines: string[] = splitPageLines(pageContent[page]);
  if (lines.length === 0) { return { units: units, unitLines: unitLines }; }

  // 1) 首行是续接行 → 本页首段开始于上一页，先把前半拼回来
  const headContinues: boolean = !isParagraphStart(lines[0], indentChars);
  const carry: string = headContinues ? collectCarryBefore(pageContent, page, indentChars) : '';

  // 2) 末行续接到下一页 → 这半句本页不读（否则下一页会把整段再读一遍）
  const nextLines: string[] = page + 1 < pageContent.length ? splitPageLines(pageContent[page + 1]) : [];
  const tailContinues: boolean = nextLines.length > 0 && !isParagraphStart(nextLines[0], indentChars);
  let lastIdx: number = tailContinues ? lines.length - 2 : lines.length - 1;
  if (lastIdx < 0) {
    // 极端排版：整页只有「上一段的下半 + 下一段的上半」，剔除后一段都不剩。
    // 此时保留末行：宁可多读半句，也不能返回空队列让朗读停在这一页。
    lastIdx = lines.length - 1;
  }

  let i: number = 0;
  if (headContinues) {
    appendUnit(units, unitLines, carry + lines[0].trim(), 0);
    i = 1;
  }
  for (; i <= lastIdx; i++) {
    appendUnit(units, unitLines, stripLeadingIndent(lines[i], indentChars), i);
  }
  return { units: units, unitLines: unitLines };
}

export function emptySpeechUnitPlan(): SpeechUnitPlan {
  return { units: [], unitLines: [] };
}

/**
 * 纯文本 → 单元（每行一段，不做字数切，也不做跨页合并）。
 * 用于非阅读页入口（试听文本、跨章 flipToPage 的纯文本调用）。
 */
export function planFromText(text: string): SpeechUnitPlan {
  const units: string[] = [];
  const unitLines: number[] = [];
  const lines: string[] = splitPageLines(text);
  for (let i: number = 0; i < lines.length; i++) {
    appendUnit(units, unitLines, lines[i].trim(), i);
  }
  return { units: units, unitLines: unitLines };
}
