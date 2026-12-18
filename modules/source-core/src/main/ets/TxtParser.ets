import { lineEndAt, lineStartBack, lastLineStart, previousLineStart } from './TxtStreamFlow';

export interface ParsedChapter {
  name: string;
  content: string;
}

// 真机反馈「多章并一章」的根因是旧规则要求数字紧贴「第X章」，且只认半角数字与小写中文数字；
// 「第 1 章」「第１章」「第壹章」「第廿一章」「第〇一章」「001 标题」全部认不出，正文一路累加并成一章。
// 章节序号字符集：半角/全角数字、〇、中文小写/大写、廿卅；「第」与序号、序号与「章节回」之间都允许空格。
const CHAPTER_HEADING_REGEX: RegExp =
  /^(第\s*[0-9０-９〇零一二两三四五六七八九十百千壹贰叁肆伍陆柒捌玖拾佰仟廿卅]+\s*[章节回部篇集]\s*.+|第\s*[0-9０-９〇零一二两三四五六七八九十百千壹贰叁肆伍陆柒捌玖拾佰仟廿卅]+\s*卷\s+.+|(?:序章|楔子|前言|引言|序言|尾声|后记|番外)(?=\s|$)|Chapter\s+[0-9０-９]+|卷[0-9０-９〇零一二两三四五六七八九十百千壹贰叁肆伍陆柒捌玖拾佰仟廿卅]+\s*.+|[0-9０-９]{1,5}\s*[.．、:：]\s*.+|[0-9０-９]{1,5}\s+\S)/gim;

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
  // 标准格式：第X章/节/回/部/篇/集，数字可为半角/全角/〇/中文大小写/廿卅，「第」与序号、序号与后缀之间都允许空格
  if (/^第\s*[0-9０-９〇零一二两三四五六七八九十百千壹贰叁肆伍陆柒捌玖拾佰仟廿卅]+\s*[章节回部篇集]/.test(trimmed)) return true;
  // 扩展格式：任意前缀+第X章（如"大雄的性事上卷第001章标题"）
  if (/^.*第\s*[0-9０-９〇零一二两三四五六七八九十百千壹贰叁肆伍陆柒捌玖拾佰仟廿卅]+\s*[章节回]/.test(trimmed)) return true;
  // 卷：卷X / 第X卷 / 上卷X / 下卷X，数字字符集同上
  if (/^(?:第\s*)?[上下]?卷\s*[0-9０-９〇零一二两三四五六七八九十百千壹贰叁肆伍陆柒捌玖拾佰仟廿卅]+/.test(trimmed)) return true;
  // 序章/楔子/尾声等无编号标题
  if (/^(序章|楔子|前言|引言|序言|尾声|后记|番外)(\s|$)/.test(trimmed)) return true;
  if (/^Chapter\s+[0-9０-９]+/i.test(trimmed)) return true;
  // 纯数字编号：001 标题 / 1. 标题 / 1、标题 / 裸编号。
  // 必须有空白或标点分隔才认，避免把「2023年…」这类正文误判为标题。
  if (trimmed.length <= 50 && /^[0-9０-９]{1,5}\s+\S/.test(trimmed)) return true;
  if (/^[0-9０-９]{1,5}\s*[.．、:：]\s*\S/.test(trimmed)) return true;
  if (/^[0-9０-９]{1,5}\s*[.．、:：]?$/.test(trimmed)) return true;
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

/**
 * 检测尾部目录列表：连续多个标题行之间没有正文内容。
 *
 * 为什么改成行游标而不是传 lines 数组：旧实现要求先把整篇内容按换行符全量切成行数组，
 * 几十万行时这份行数组本身就是一大块常驻内存；这里从目录候选行起始偏移开始
 * 向后逐行扫描，任意时刻只看当前行，逻辑与旧版逐行遍历逐条等价。
 */
function isTailDirectoryAt(content: string, startOffset: number): boolean {
  let consecutiveHeadings = 0;
  let pos = startOffset;
  while (true) {
    const end = lineEndAt(content, pos);
    const line = content.substring(pos, end).trim();
    if (line.length > 0) {
      if (isHeading(line) || isJunkLine(line)) {
        consecutiveHeadings++;
        if (consecutiveHeadings >= 5) return true;
      } else {
        // 有正文内容，不是目录
        return false;
      }
    }
    if (end >= content.length) {
      return consecutiveHeadings >= 5;
    }
    pos = end + 1;
  }
}

/**
 * 目录命中后确定正文结束偏移：从目录候选行往前找第一个"正文行"，
 * 返回该行结束位置（等价旧实现的 contentEnd = j + 1）；全是标题/垃圾行则返回 0。
 */
function findTailDirectoryBodyEnd(content: string, fromOffset: number): number {
  let pos = fromOffset;
  while (true) {
    const end = lineEndAt(content, pos);
    const trimmed = content.substring(pos, end).trim();
    if (trimmed.length > 0 && !isHeading(trimmed) && !isJunkLine(trimmed)) {
      return end;
    }
    const prev = previousLineStart(content, pos);
    if (prev < 0) {
      return 0;
    }
    pos = prev;
  }
}

/**
 * 计算正文结束位置（偏移，独占）。
 *
 * 与旧实现从后往前的三段语义一一对应：
 * 1. 跳过尾部空行，找到最后一个非空行；
 * 2. 若它是标题/垃圾行，先做尾部目录判定，命中则把目录起点之前的正文结束位置定下来；
 * 3. 若它是正文行，正文就到这里结束。
 * 为什么用偏移而不是行号：游标扫描不需要知道总行数，也不需要保存行号↔偏移映射表。
 */
function findContentEndOffset(content: string): number {
  let pos = lastLineStart(content);
  while (pos >= 0) {
    const end = lineEndAt(content, pos);
    const trimmed = content.substring(pos, end).trim();
    if (trimmed.length === 0) {
      pos = previousLineStart(content, pos);
      continue;
    }
    if (isHeading(trimmed) || isJunkLine(trimmed)) {
      if (isTailDirectoryAt(content, lineStartBack(content, pos, 10))) {
        return findTailDirectoryBodyEnd(content, pos);
      }
      pos = previousLineStart(content, pos);
      continue;
    }
    // 最后一个非标题非垃圾行，正文到这里结束
    return end;
  }
  return content.length;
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
  // 为什么不用整篇按换行符切分的方式：一本 50MB 的 TXT 有几十万行，切分会额外常驻
  // 一整份行字符串数组（每个字符串对象头 + 字符数据，通常是 content 的 1~2 倍）；
  // 这里改用"行首游标 + indexOf/lastIndexOf"逐行扫描，任意时刻只持有当前行和当前章节正文。
  // 行语义与按换行符切分完全一致：行不含 '\n'，行尾 '\r' 保留交给 trim 处理。

  // 1. 检测尾部目录列表，找到正文结束位置（偏移）
  const contentEndOffset = findContentEndOffset(content);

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

  let pos = 0;
  while (pos < contentEndOffset) {
    const end = lineEndAt(content, pos);
    const line = content.substring(pos, end);
    const trimmed = line.trim();
    // 先推进游标再处理，保证下面任何分支都不会漏掉换行/死循环
    pos = end + 1;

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
        }
      }
    } else if (isHeading(trimmed)) {
      // 检查是否是章节标题行
      flushChapter();
      currentTitle = extractHeadingName(trimmed);
    } else {
      // 正文内容，积累
      currentContent.push(line);
    }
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
