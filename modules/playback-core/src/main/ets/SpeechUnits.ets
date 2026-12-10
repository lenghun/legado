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
    units.push(carry + lines[0].trim());
    unitLines.push(0);
    i = 1;
  }
  for (; i <= lastIdx; i++) {
    const text: string = stripLeadingIndent(lines[i], indentChars);
    if (text.length === 0) { continue; }
    units.push(text);
    unitLines.push(i);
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
  for (let i = 0; i < lines.length; i++) {
    const t: string = lines[i].trim();
    if (t.length === 0) { continue; }
    units.push(t);
    unitLines.push(i);
  }
  return { units: units, unitLines: unitLines };
}
