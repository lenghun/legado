
export interface PageResult {
  content: string[];      // page text per page
  paraStart: number[];    // starting paragraph index per page
}

/** 文本「前进宽度」测量：返回以全角字为单位的宽度（1.0 = 一个全角字宽）。
 * 生产环境按字体实际宽度估算（见 ReaderPageHelper.estimateAdvance），默认 = 字符数（旧行为）。 */
export type AdvanceMeasurer = (text: string) => number;

function defaultAdvance(text: string): number { return text.length; }

// 按「前进宽度 ≤ cap」找切点：二分前缀长度，保证不把行撑爆（宽度只能估少不能估多）。
// 注意必须顶层声明：ArkTS 不允许函数内嵌套函数（arkts-no-nested-funcs）。
function fitPrefix(text: string, cap: number, measure: AdvanceMeasurer): number {
  if (cap <= 0) return 0;
  let lo = 1, hi = text.length, best = 0;
  while (lo <= hi) {
    const mid = (lo + hi) >> 1;
    if (measure(text.substring(0, mid)) <= cap) { best = mid; lo = mid + 1; } else { hi = mid - 1; }
  }
  return best;
}

export function paginate(
  paragraphs: string[],
  charsPerLine: number,
  linesPerPage: number,
  indentChars: number,
  measure: AdvanceMeasurer = defaultAdvance
): PageResult {
  const content: string[] = [];
  const paraStart: number[] = [];
  if (!paragraphs || paragraphs.length === 0) return { content, paraStart };
  if (charsPerLine <= 0 || linesPerPage <= 0 || indentChars >= charsPerLine) return { content, paraStart };

  let page = '';
  let pageLines = 0;
  let pageStartIdx = 0;

  for (let i = 0; i < paragraphs.length; i++) {
    let text = paragraphs[i];
    let hasIndent = indentChars > 0;

    while (text.length > 0) {
      const firstCap = hasIndent ? charsPerLine - indentChars : charsPerLine;
      const adv = measure(text);
      const paraLines = adv <= firstCap ? 1 : 1 + Math.ceil((adv - firstCap) / charsPerLine);
      const remaining = linesPerPage - pageLines;

      if (paraLines <= remaining) {
        if (page === '') pageStartIdx = i;
        page += (hasIndent ? '　　' : '') + text + '\n';
        pageLines += paraLines;
        text = '';
      } else if (remaining > 0) {
        if (page === '') pageStartIdx = i;
        const cap = firstCap + (remaining - 1) * charsPerLine;
        const splitPos = Math.max(1, fitPrefix(text, cap, measure)); // 至少切走 1 字，保证循环必前进
        page += (hasIndent ? '　　' : '') + text.substring(0, splitPos) + '\n';
        content.push(page);
        paraStart.push(pageStartIdx);
        page = '';
        pageLines = 0;
        text = text.substring(splitPos);
        hasIndent = false;
      } else {
        content.push(page);
        paraStart.push(pageStartIdx);
        page = '';
        pageLines = 0;
      }
    }
  }

  if (page) {
    content.push(page);
    paraStart.push(pageStartIdx);
  }

  return { content, paraStart };
}
