/**
 * Pagination — pure function for text pagination logic.
 * Extracted from ReaderPage.buildPages so it can be unit-tested.
 *
 * Splits paragraphs into pages, filling each page to capacity.
 * Paragraphs are split across page boundaries when they don't fit.
 */

export interface PageResult {
  content: string[];      // page text per page
  paraStart: number[];    // starting paragraph index per page
}

/**
 * Paginate paragraphs into pages.
 * @param paragraphs - array of paragraph texts (without indent)
 * @param charsPerLine - max characters per visual line
 * @param linesPerPage - max lines per page
 * @param indentChars - indent character count (first line of each paragraph)
 * @returns PageResult with page content and paragraph start indices
 */
export function paginate(
  paragraphs: string[],
  charsPerLine: number,
  linesPerPage: number,
  indentChars: number
): PageResult {
  const content: string[] = [];
  const paraStart: number[] = [];
  if (!paragraphs || paragraphs.length === 0) return { content, paraStart };
  // 守卫：charsPerLine <= 0 或 indentChars >= charsPerLine 会导致死循环
  if (charsPerLine <= 0 || linesPerPage <= 0 || indentChars >= charsPerLine) return { content, paraStart };

  let page = '';
  let pageLines = 0;
  let pageStartIdx = 0;

  for (let i = 0; i < paragraphs.length; i++) {
    let text = paragraphs[i];
    let hasIndent = indentChars > 0;

    while (text.length > 0) {
      const firstCap = hasIndent ? charsPerLine - indentChars : charsPerLine;
      const paraLines = text.length <= firstCap ? 1 : 1 + Math.ceil((text.length - firstCap) / charsPerLine);
      const remaining = linesPerPage - pageLines;

      if (paraLines <= remaining) {
        if (page === '') pageStartIdx = i;
        page += (hasIndent ? '\u3000\u3000' : '') + text + '\n';
        pageLines += paraLines;
        text = '';
      } else if (remaining > 0) {
        if (page === '') pageStartIdx = i;
        const charsFit = firstCap + (remaining - 1) * charsPerLine;
        const splitPos = Math.min(charsFit, text.length);
        page += (hasIndent ? '\u3000\u3000' : '') + text.substring(0, splitPos) + '\n';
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
