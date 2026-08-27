export interface ParsedChapter {
  name: string;
  content: string;
}

const CHAPTER_HEADING_REGEX =
  /^(第[一二三四五六七八九十百千零\d]+[章节回]\s*.+|第[一二三四五六七八九十百千零\d]+卷\s+.+|(?:序章|楔子|前言|引言|序言)(?=\s|$)|Chapter\s+\d+|卷[一二三四五六七八九十百千零\d]+\s*.+)/gim;

// 匹配包含"第X章"的任意行（如"大雄的性事上卷第001章标题"）
const EXTENDED_HEADING_REGEX =
  /^(.*第[\d一二三四五六七八九十百千零]+[章节回].*|[上下]卷[\d]+.*|(?:序章|楔子|前言|引言|序言)(?:\s|$)|Chapter\s+\d+)/im;

// 从"为了方便下次阅读...正文<TITLE>的阅读记录..."提取章节标题
const SPAM_TITLE_REGEX = /为了方便下次阅读.*?正文(.+?)的阅读记录/;

// 垃圾行关键词
const JUNK_PATTERNS = [
  '为了方便下次阅读',
  'txt下载地址',
  '手机阅读',
  'httpi',
  'httpswww',
  '笨蛋英子',
  '海岸线文学网',
  '小说首页',
  '请向你的朋友',
];

function isJunkLine(line: string): boolean {
  const trimmed = line.trim();
  if (trimmed.length === 0) return true;
  for (const pattern of JUNK_PATTERNS) {
    if (trimmed.includes(pattern)) return true;
  }
  // 纯URL行
  if (/^https?:\/\//.test(trimmed)) return true;
  return false;
}

function isHeading(line: string): boolean {
  const trimmed = line.trim();
  if (trimmed.length === 0) return false;
  // 标准格式：第X章标题
  if (/^第[\d一二三四五六七八九十百千零]+[章节回]/.test(trimmed)) return true;
  // 扩展格式：任意前缀+第X章（如"大雄的性事上卷第001章标题"）
  if (/^.*第[\d一二三四五六七八九十百千零]+[章节回]/.test(trimmed)) return true;
  // 扩展格式：上下卷+数字（如"大雄的性事下卷796标题"）
  if (/^.*[上下]卷[\d]+/.test(trimmed)) return true;
  // 序章/楔子等
  if (/^(序章|楔子|前言|引言|序言)(\s|$)/.test(trimmed)) return true;
  if (/^Chapter\s+\d+/i.test(trimmed)) return true;
  return false;
}

function extractHeadingName(line: string): string {
  return line.trim();
}

function extractSpamTitle(line: string): string {
  const match = SPAM_TITLE_REGEX.exec(line);
  if (match && match[1]) return match[1].trim();
  return '';
}

function isTailDirectory(lines: string[], startIdx: number): boolean {
  // 检测尾部目录列表：连续多个标题行之间没有正文内容
  let consecutiveHeadings = 0;
  for (let i = startIdx; i < lines.length; i++) {
    const line = lines[i].trim();
    if (line.length === 0) continue;
    if (isHeading(line) || isJunkLine(line)) {
      consecutiveHeadings++;
      if (consecutiveHeadings >= 5) return true;
    } else {
      // 有正文内容，不是目录
      return false;
    }
  }
  return consecutiveHeadings >= 5;
}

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
  const lines = content.split('\n');

  // 1. 检测尾部目录列表，找到正文结束位置
  let contentEnd = lines.length;
  for (let i = lines.length - 1; i >= 0; i--) {
    const line = lines[i].trim();
    if (line.length === 0) continue;
    if (isHeading(line) || isJunkLine(line)) {
      // 继续往前找，看是否是目录列表
      if (isTailDirectory(lines, i - 10 >= 0 ? i - 10 : 0)) {
        // 找到目录列表的起始位置
        for (let j = i; j >= 0; j--) {
          const l = lines[j].trim();
          if (l.length > 0 && !isHeading(l) && !isJunkLine(l)) {
            contentEnd = j + 1;
            break;
          }
          if (j === 0) contentEnd = 0;
        }
        break;
      }
    } else {
      // 最后一个非标题非垃圾行，正文到这里结束
      contentEnd = i + 1;
      break;
    }
  }

  // 2. 逐行处理，状态机切割章节
  const chapters: ParsedChapter[] = [];
  let currentTitle = '';
  let currentContent: string[] = [];

  const flushChapter = (): void => {
    const body = currentContent.join('\n').trim();
    if (currentTitle.length > 0 && body.length > 50) {
      chapters.push({ name: currentTitle, content: body });
    } else if (currentTitle.length === 0 && body.length > 50) {
      // 无标题的内容块（序章等）
      chapters.push({ name: '序章', content: body });
    }
    currentContent = [];
  };

  for (let i = 0; i < contentEnd; i++) {
    const line = lines[i];
    const trimmed = line.trim();

    // 跳过垃圾行
    if (isJunkLine(trimmed)) {
      // 检查是否是"为了方便下次阅读"行，提取章节标题（end-marker）
      if (trimmed.includes('为了方便下次阅读')) {
        const spamTitle = extractSpamTitle(trimmed);
        if (spamTitle.length > 0) {
          // 这是上一章的结束标记，用标题命名当前积累的内容
          if (currentContent.length > 0 && currentTitle.length === 0) {
            currentTitle = spamTitle;
          }
          flushChapter();
          currentTitle = '';
          continue;
        }
      }
      continue;
    }

    // 检查是否是章节标题行
    if (isHeading(trimmed)) {
      flushChapter();
      currentTitle = extractHeadingName(trimmed);
      continue;
    }

    // 正文内容，积累
    currentContent.push(line);
  }

  // 最后一个章节
  flushChapter();

  // 3. 如果状态机没切出章节，回退到正则方案
  if (chapters.length === 0) {
    const indices = findChapterHeadings(content);
    if (indices.length === 0) {
      return splitByChunkSize(content, 3000);
    }
    const regexChapters = splitByHeadings(content, indices);
    if (indices[0] > 0) {
      const intro = content.substring(0, indices[0]).trim();
      if (intro.length > 20) {
        regexChapters.unshift({ name: '序章', content: intro });
      }
    }
    return regexChapters;
  }

  return chapters;
}
