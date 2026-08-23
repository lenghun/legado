
export interface PageResult {
  content: string[];      // page text per page
  paraStart: number[];    // starting paragraph index per page
}

export function paginate(
  paragraphs: string[],
  charsPerLine: number,
  linesPerPage: number,
  indentChars: number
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
