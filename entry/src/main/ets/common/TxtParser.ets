/**
 * TxtParser — TXT 章节解析纯函数。
 * 从 LocalBookManager.parseChapters 提取，支持扩展标题格式。
 *
 * 支持的章节标题（行首匹配）：
 *   • 第X章/节/回    — 允许无分隔符（"第一章标题" / "第一章 标题"）
 *   • 第X卷          — 要求空格分隔符（防"第一卷心菜"误匹配）
 *   • 序章/楔子/前言/引言/序言 — 允许标题
 *   • Chapter X      — 大小写不敏感（"Chapter 1" / "chapter 2 Title"）
 *   • 卷X            — 独立卷标（"卷一" / "卷1"），数字后允许标题
 *
 * 防误匹配：
 *   • "第一封信" — "封"非章节量词，不匹配
 *   • "第一卷心菜" — "第X卷"要求卷后跟空格，"心菜"非空格 → 不匹配
 *   • "卷心菜" — "心"非数字 → 不匹配
 */

export interface ParsedChapter {
  name: string;
  content: string;
}

const CHAPTER_HEADING_REGEX =
  /^(第[一二三四五六七八九十百千零\d]+[章节回]\s*.+|第[一二三四五六七八九十百千零\d]+卷\s+.+|(?:序章|楔子|前言|引言|序言)(?=\s|$)|Chapter\s+\d+|卷[一二三四五六七八九十百千零\d]+\s*.+)/gim;

/** 在全文中查找所有章节标题的起始位置索引 */
export function findChapterHeadings(content: string): number[] {
  const indices: number[] = [];
  let match: RegExpExecArray | null;
  // 重置 lastIndex（模块级正则的 g 标志会保留状态）
  CHAPTER_HEADING_REGEX.lastIndex = 0;
  while ((match = CHAPTER_HEADING_REGEX.exec(content)) !== null) {
    indices.push(match.index);
  }
  return indices;
}

/** 按章节标题索引切分全文为章节列表 */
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

/** 无章节标题时按固定字数切分 */
export function splitByChunkSize(content: string, chunkSize: number): ParsedChapter[] {
  const chapters: ParsedChapter[] = [];
  for (let i = 0; i < content.length; i += chunkSize) {
    const chunk = content.substring(i, Math.min(i + chunkSize, content.length)).trim();
    if (chunk) {
      chapters.push({ name: `第${chapters.length + 1}节`, content: chunk });
    }
  }
  return chapters;
}

/**
 * 解析 TXT 全文为章节列表。
 * 1. 查找章节标题；2. 按标题切分；3. 首标题前的引言作为序章。
 * 无标题时按 3000 字切分。
 */
export function parseChapters(content: string): ParsedChapter[] {
  const indices = findChapterHeadings(content);
  if (indices.length === 0) {
    return splitByChunkSize(content, 3000);
  }
  const chapters = splitByHeadings(content, indices);
  // 首标题前的引言（>20 字）作为序章
  if (indices[0] > 0) {
    const intro = content.substring(0, indices[0]).trim();
    if (intro.length > 20) {
      chapters.unshift({ name: '序章', content: intro });
    }
  }
  return chapters;
}
