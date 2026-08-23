
export interface ParsedChapter {
  name: string;
  content: string;
}

const CHAPTER_HEADING_REGEX =
  /^(第[一二三四五六七八九十百千零\d]+[章节回]\s*.+|第[一二三四五六七八九十百千零\d]+卷\s+.+|(?:序章|楔子|前言|引言|序言)(?=\s|$)|Chapter\s+\d+|卷[一二三四五六七八九十百千零\d]+\s*.+)/gim;

export function findChapterHeadings(content: string): number[] {
  const indices: number[] = [];
  let match: RegExpExecArray | null;
  CHAPTER_HEADING_REGEX.lastIndex = 0;
  while ((match = CHAPTER_HEADING_REGEX.exec(content)) !== null) {
    indices.push(match.index);
  }
  return indices;
}

export function splitByHeadings(content: string, indices: number[]): ParsedChapter[] {
  const chapters: ParsedChapter[] = [];
  for (let i = 0; i < indices.length; i++) {
    const start = indices[i];
    const end = i + 1 < indices.length ? indices[i + 1] : content.length;
    const section = content.substring(start, end);
    const lineEnd = section.indexOf('\n');
    const name = lineEnd > 0 ? section.substring(0, lineEnd).trim() : section.substring(0, 20).trim();
    const body = lineEnd > 0 ? section.substring(lineEnd + 1).trim() : '';
    chapters.push({ name: name, content: body });
  }
  return chapters;
}

export function splitByChunkSize(content: string, chunkSize: number): ParsedChapter[] {
  if (chunkSize <= 0) return [];
  const chapters: ParsedChapter[] = [];
  for (let i = 0; i < content.length; i += chunkSize) {
    const chunk = content.substring(i, Math.min(i + chunkSize, content.length)).trim();
    if (chunk) {
      chapters.push({ name: `第${chapters.length + 1}节`, content: chunk });
    }
  }
  return chapters;
}

export function parseChapters(content: string): ParsedChapter[] {
  const indices = findChapterHeadings(content);
  if (indices.length === 0) {
    return splitByChunkSize(content, 3000);
  }
  const chapters = splitByHeadings(content, indices);
  if (indices[0] > 0) {
    const intro = content.substring(0, indices[0]).trim();
    if (intro.length > 20) {
      chapters.unshift({ name: '序章', content: intro });
    }
  }
  return chapters;
}
