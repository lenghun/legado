// C2: 本地 TXT 导入改造的 Node 层 UT —— 分块流式解码 / 编码探测 / 行游标 / parseChapters 行为回归
//
// 为什么能在这里测：改造把"按块解码 + 行缓冲切分"的纯逻辑抽到了 TxtStreamFlow.ets，
// 它不依赖 fileIo / util.TextDecoder 等设备能力，run.mjs 的 transpile 加载器可直接加载；
// parseChapters 本身也是纯函数，可用"旧实现参照版本"做逐篇差分，锁住行为零变化。
import { loadEtsModule } from './run.mjs';
import { fileURLToPath } from 'node:url';
import fs from 'node:fs';
import path from 'node:path';

const here = path.dirname(fileURLToPath(import.meta.url));
const COMMON = path.join(here, '..', '..', 'modules', 'source-core', 'src', 'main', 'ets');
const flow = loadEtsModule(path.join(COMMON, 'TxtStreamFlow.ets'));
const parser = loadEtsModule(path.join(COMMON, 'TxtParser.ets'));

/** 用 Node 自带 TextDecoder 实现 ArkTS 侧的 ChunkDecodeFn 回调（第二参数即 SDK 的 stream 选项）。 */
function chunkDecoderOf(encoding) {
  const td = new TextDecoder(encoding);
  return (input, stream) => td.decode(input, { stream: stream });
}

function decodeWhole(encoding, bytes) {
  return new TextDecoder(encoding).decode(bytes);
}

function encodeUtf8(text) {
  return new TextEncoder().encode(text);
}

function decodeWithChunks(encoding, bytes, chunkSize) {
  const chunked = new flow.ChunkedTextDecoder(chunkDecoderOf(encoding));
  for (let i = 0; i < bytes.length; i += chunkSize) {
    chunked.push(bytes.subarray(i, Math.min(i + chunkSize, bytes.length)));
  }
  return chunked.finish();
}

// ---------------------------------------------------------------------------
// 旧 parseChapters 的参照实现（逐行照抄改造前的逻辑，仅作差分预言机）
// ---------------------------------------------------------------------------

const SPAM_TITLE_REGEX = /为了方便下次阅读.*?正文(.+?)的阅读记录/;
const JUNK_PATTERNS = [
  '为了方便下次阅读', 'txt下载地址', '手机阅读', 'httpi', 'httpswww',
  '笨蛋英子', '海岸线文学网', '小说首页', '请向你的朋友',
];

function refIsJunkLine(line) {
  const trimmed = line.trim();
  if (trimmed.length === 0) return true;
  for (const pattern of JUNK_PATTERNS) {
    if (trimmed.includes(pattern)) return true;
  }
  if (/^https?:\/\//.test(trimmed)) return true;
  return false;
}

// 章节序号：半角/全角数字、〇、中文小写/大写、廿卅；「第」与序号、序号与「章节回」之间都允许空格
const REF_NUM = '[0-9０-９〇零一二两三四五六七八九十百千壹贰叁肆伍陆柒捌玖拾佰仟廿卅]';
function refIsHeading(line) {
  const trimmed = line.trim();
  if (trimmed.length === 0) return false;
  if (new RegExp(`^第\\s*${REF_NUM}+\\s*[章节回部篇集]`).test(trimmed)) return true;
  if (new RegExp(`^.*第\\s*${REF_NUM}+\\s*[章节回]`).test(trimmed)) return true;
  if (new RegExp(`^(?:第\\s*)?[上下]?卷\\s*${REF_NUM}+`).test(trimmed)) return true;
  if (/^(序章|楔子|前言|引言|序言|尾声|后记|番外)(\s|$)/.test(trimmed)) return true;
  if (/^Chapter\s+[0-9０-９]+/i.test(trimmed)) return true;
  // 纯数字编号：必须有空白或标点分隔，避免把「2023年…」正文误判为标题
  if (trimmed.length <= 50 && /^[0-9０-９]{1,5}\s+\S/.test(trimmed)) return true;
  if (/^[0-9０-９]{1,5}\s*[.．、:：]\s*\S/.test(trimmed)) return true;
  if (/^[0-9０-９]{1,5}\s*[.．、:：]?$/.test(trimmed)) return true;
  return false;
}

function refExtractSpamTitle(line) {
  const match = SPAM_TITLE_REGEX.exec(line);
  if (match && match[1]) return match[1].trim();
  return '';
}

function refIsTailDirectory(lines, startIdx) {
  let consecutiveHeadings = 0;
  for (let i = startIdx; i < lines.length; i++) {
    const line = lines[i].trim();
    if (line.length === 0) continue;
    if (refIsHeading(line) || refIsJunkLine(line)) {
      consecutiveHeadings++;
      if (consecutiveHeadings >= 5) return true;
    } else {
      return false;
    }
  }
  return consecutiveHeadings >= 5;
}

function refParseChapters(content) {
  const lines = content.split('\n');
  let contentEnd = lines.length;
  for (let i = lines.length - 1; i >= 0; i--) {
    const line = lines[i].trim();
    if (line.length === 0) continue;
    if (refIsHeading(line) || refIsJunkLine(line)) {
      if (refIsTailDirectory(lines, i - 10 >= 0 ? i - 10 : 0)) {
        for (let j = i; j >= 0; j--) {
          const l = lines[j].trim();
          if (l.length > 0 && !refIsHeading(l) && !refIsJunkLine(l)) {
            contentEnd = j + 1;
            break;
          }
          if (j === 0) contentEnd = 0;
        }
        break;
      }
    } else {
      contentEnd = i + 1;
      break;
    }
  }
  const chapters = [];
  let currentTitle = '';
  let currentContent = [];
  const flushChapter = () => {
    const body = currentContent.join('\n').trim();
    if (currentTitle.length > 0 && body.length > 50) {
      chapters.push({ name: currentTitle, content: body });
    } else if (currentTitle.length === 0 && body.length > 50) {
      chapters.push({ name: '序章', content: body });
    }
    currentContent = [];
  };
  for (let i = 0; i < contentEnd; i++) {
    const line = lines[i];
    const trimmed = line.trim();
    if (refIsJunkLine(trimmed)) {
      if (trimmed.includes('为了方便下次阅读')) {
        const spamTitle = refExtractSpamTitle(trimmed);
        if (spamTitle.length > 0) {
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
    if (refIsHeading(trimmed)) {
      flushChapter();
      currentTitle = trimmed;
      continue;
    }
    currentContent.push(line);
  }
  flushChapter();
  if (chapters.length === 0) {
    return refParseChaptersByRegex(content, lines);
  }
  return chapters;
}

// 旧实现兜底分支（正则方案）照抄：只有状态机切不出章节时才会走到
function refParseChaptersByRegex(content, lines) {
  const CHAPTER_HEADING_REGEX =
    /^(第\s*[0-9０-９〇零一二两三四五六七八九十百千壹贰叁肆伍陆柒捌玖拾佰仟廿卅]+\s*[章节回部篇集]\s*.+|第\s*[0-9０-９〇零一二两三四五六七八九十百千壹贰叁肆伍陆柒捌玖拾佰仟廿卅]+\s*卷\s+.+|(?:序章|楔子|前言|引言|序言|尾声|后记|番外)(?=\s|$)|Chapter\s+[0-9０-９]+|卷[0-9０-９〇零一二两三四五六七八九十百千壹贰叁肆伍陆柒捌玖拾佰仟廿卅]+\s*.+|[0-9０-９]{1,5}\s*[.．、:：]\s*.+|[0-9０-９]{1,5}\s+\S)/gim;
  const indices = [];
  let match;
  CHAPTER_HEADING_REGEX.lastIndex = 0;
  while ((match = CHAPTER_HEADING_REGEX.exec(content)) !== null) {
    indices.push(match.index);
  }
  if (indices.length === 0) {
    const chunks = [];
    for (let i = 0; i < content.length; i += 3000) {
      const chunk = content.substring(i, Math.min(i + 3000, content.length)).trim();
      if (chunk) chunks.push({ name: `第${chunks.length + 1}节`, content: chunk });
    }
    return chunks;
  }
  const chapters = [];
  for (let i = 0; i < indices.length; i++) {
    const start = indices[i];
    const end = i + 1 < indices.length ? indices[i + 1] : content.length;
    const section = content.substring(start, end);
    const lineEnd = section.indexOf('\n');
    const name = lineEnd > 0 ? section.substring(0, lineEnd).trim() : section.substring(0, 20).trim();
    const body = lineEnd > 0 ? section.substring(lineEnd + 1).trim() : '';
    chapters.push({ name: name, content: body });
  }
  if (indices[0] > 0) {
    const intro = content.substring(0, indices[0]).trim();
    if (intro.length > 20) chapters.unshift({ name: '序章', content: intro });
  }
  return chapters;
}

function assertSameChapters(expected, actual) {
  expect(expected.length).assertEqual(actual.length);
  for (let i = 0; i < expected.length; i++) {
    expect(expected[i].name).assertEqual(actual[i].name);
    expect(expected[i].content).assertEqual(actual[i].content);
  }
}

// 差分语料：标题/垃圾行/空白/正文/尾部目录混排，覆盖旧实现所有分支
const HEADINGS = [
  '第一章 开始', '第2章 进阶', '第一节 开始', '第三回 继续', '第三卷 结束',
  '卷一 起源', '卷二 发展', '序章', '楔子 起源', '前言', '引言', '序言',
  'Chapter 1 Begin', 'chapter 2 next', '大雄的性事上卷第001章标题',
  '大雄的性事下卷796标题', '第001章', '第一百二十三章 大结局', '第一封信',
  '卷心菜做法', '第一卷心菜的做法', '第一章 第一章 第二章', 'Chapter12',
  // 真机反馈「多章并一章」的格式变体，纳入 fuzz 差分
  '第 1 章 标题', '第 2 卷 起', '第１２３章 大结局', '第壹章 开端',
  '第廿一章 风云', '第〇一章 序', '001 标题', '42. 新篇', '尾声', '番外 一',
];
const JUNK_LINES = [
  '为了方便下次阅读', 'txt下载地址', 'https://a.example.com/x', '手机阅读',
  '小说首页', 'http://a.b', '请向你的朋友', '海岸线文学网', '笨蛋英子', 'httpi',
];
const SPAM_LINES = [
  '为了方便下次阅读，正文 第七章 名字 的阅读记录',
  '为了方便下次阅读，正文的阅读记录',
  '为了方便下次阅读 正文 终章 的阅读记录',
];
const BODY_LINES = [
  '正文内容'.repeat(60),
  '短内容',
  '这是一段普通正文，长度中等，用于覆盖章节正文累积与 trim 的行为。',
  'abc def 123 !@#',
  '  ',
  '',
];

function mulberry32(seed) {
  let a = seed | 0;
  return function () {
    a = (a + 0x6D2B79F5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function pickOne(arr, rnd) {
  return arr[Math.floor(rnd() * arr.length)];
}

function makeFuzzDoc(rnd) {
  const lineCount = Math.floor(rnd() * 70);
  const lines = [];
  for (let i = 0; i < lineCount; i++) {
    const r = rnd();
    if (r < 0.22) lines.push(pickOne(HEADINGS, rnd));
    else if (r < 0.30) lines.push(pickOne(JUNK_LINES, rnd));
    else if (r < 0.34) lines.push(pickOne(SPAM_LINES, rnd));
    else if (r < 0.42) lines.push('');
    else if (r < 0.46) lines.push('   ');
    else lines.push(pickOne(BODY_LINES, rnd));
  }
  const separator = rnd() < 0.2 ? '\r\n' : '\n';
  let text = lines.join(separator);
  if (rnd() < 0.4) text += separator;
  return text;
}

// ---------------------------------------------------------------------------
// 测试
// ---------------------------------------------------------------------------

describe('TxtStreamFlowTest', () => {
  it('chunk_decode_utf8_split_at_every_byte_boundary', 0, () => {
    const text = '中文😀abc混合English。'.repeat(200);
    const bytes = encodeUtf8(text);
    const whole = decodeWhole('utf-8', bytes);
    // 逐字节分块：3/4 字节的汉字、emoji 一定会被切断，验证 stream 续接
    expect(whole).assertEqual(decodeWithChunks('utf-8', bytes, 1));
    for (let split = 2; split < 40; split++) {
      expect(whole).assertEqual(decodeWithChunks('utf-8', bytes, split));
    }
  });

  it('chunk_decode_utf8_64k_chunk_matches_whole', 0, () => {
    const text = '第X章 标题\n正文内容😀混合。'.repeat(50000); // 远超 64KB，跨多块
    const bytes = encodeUtf8(text);
    expect(decodeWhole('utf-8', bytes)).assertEqual(decodeWithChunks('utf-8', bytes, 64 * 1024));
  });

  it('chunk_decode_gbk_split_inside_two_byte_char', 0, () => {
    // "中文" 的 GBK 编码是 D6 D0 CE C4；按 1 字节切块必然把双字节字符切断
    const bytes = new Uint8Array([0xD6, 0xD0, 0xCE, 0xC4]);
    expect('中文').assertEqual(decodeWhole('gbk', bytes));
    expect('中文').assertEqual(decodeWithChunks('gbk', bytes, 1));
    expect('中文').assertEqual(decodeWithChunks('gbk', bytes, 3));
  });

  it('chunk_decode_gbk_64k_chunk_matches_whole', 0, () => {
    const unit = new Uint8Array([0xD6, 0xD0, 0xCE, 0xC4]); // 中文
    const bytes = new Uint8Array(unit.length * 40000);
    for (let i = 0; i < 40000; i++) bytes.set(unit, i * unit.length);
    expect(decodeWhole('gbk', bytes)).assertEqual(decodeWithChunks('gbk', bytes, 64 * 1024));
  });

  it('chunk_decode_empty_content', 0, () => {
    expect('').assertEqual(decodeWithChunks('utf-8', new Uint8Array(0), 64));
  });

  it('chunk_decode_utf8_bom_stripped_like_whole', 0, () => {
    // BOM 在流式续接下也必须只被剥离一次，结果与整解一致
    const bytes = new Uint8Array([0xEF, 0xBB, 0xBF, ...encodeUtf8('中文abc')]);
    expect(decodeWhole('utf-8', bytes)).assertEqual(decodeWithChunks('utf-8', bytes, 2));
  });

  it('chunk_decode_truncated_tail_flushes_replacement_char', 0, () => {
    // 末尾只给 2 字节（汉字 UTF-8 需 3 字节）：finish() 必须 stream=false 冲刷出替换字符，
    // 与"整文件一次性解码"的收尾结果一致
    const full = encodeUtf8('中');
    const truncated = full.subarray(0, 2);
    expect(decodeWhole('utf-8', truncated)).assertEqual(decodeWithChunks('utf-8', truncated, 1));
  });

  it('chunk_decode_ignores_empty_pushes_and_preserves_order', 0, () => {
    const chunked = new flow.ChunkedTextDecoder(chunkDecoderOf('utf-8'));
    chunked.push(new Uint8Array(0));
    chunked.push(encodeUtf8('abc'));
    chunked.push(new Uint8Array(0));
    chunked.push(encodeUtf8('def'));
    expect('abcdef').assertEqual(chunked.finish());
  });

  it('looksLikeGbk_threshold_is_more_than_10_in_first_1000_chars', 0, () => {
    expect(false).assertEqual(flow.looksLikeGbk('\uFFFD'.repeat(10)));
    expect(true).assertEqual(flow.looksLikeGbk('\uFFFD'.repeat(11)));
    expect(false).assertEqual(flow.looksLikeGbk('正常中文'.repeat(500)));
    // 第 1001 个字符起的 U+FFFD 不计入探测窗口
    expect(false).assertEqual(flow.looksLikeGbk('a'.repeat(990) + '\uFFFD'.repeat(11)));
    // 前 1000 个字符内正好 11 个替换字符 → 判 GBK
    expect(true).assertEqual(flow.looksLikeGbk('a'.repeat(988) + '\uFFFD'.repeat(11) + 'a'));
  });

  it('line_cursor_matches_split_semantics', 0, () => {
    const samples = [
      '', 'a', 'a\n', 'a\n\n', '\na', '\n\nx', 'a\nbb\nccc', 'a\r\nbb\r\n',
      '第一章 开始\n正文\n第二章 继续\n正文', '\n\n\n', 'x\n'.repeat(50),
    ];
    for (const content of samples) {
      const expected = content.split('\n');
      const forward = [];
      let pos = 0;
      while (pos <= content.length) {
        const end = flow.lineEndAt(content, pos);
        forward.push(content.substring(pos, end));
        pos = end + 1;
      }
      expect(JSON.stringify(expected)).assertEqual(JSON.stringify(forward));

      const backward = [];
      let cur = flow.lastLineStart(content);
      while (cur >= 0) {
        backward.push(content.substring(cur, flow.lineEndAt(content, cur)));
        cur = flow.previousLineStart(content, cur);
      }
      backward.reverse();
      expect(JSON.stringify(expected)).assertEqual(JSON.stringify(backward));
    }
  });

  it('line_start_back_matches_max_index_minus_10', 0, () => {
    const content = Array.from({ length: 20 }, (_, i) => `line${i}`).join('\n');
    const starts = [];
    let pos = 0;
    while (pos <= content.length) {
      starts.push(pos);
      const end = flow.lineEndAt(content, pos);
      if (end >= content.length) break;
      pos = end + 1;
    }
    for (let i = 0; i < starts.length; i++) {
      const expected = i - 10 >= 0 ? starts[i - 10] : 0;
      expect(expected).assertEqual(flow.lineStartBack(content, starts[i], 10));
    }
  });
});

describe('TxtParserStreamTest', () => {
  it('parse_standard_chapter_headings', 0, () => {
    const chapters = parser.parseChapters('第一章 开始\n内容1\n第二章 继续\n内容2');
    expect(2).assertEqual(chapters.length);
    expect('第一章 开始').assertEqual(chapters[0].name);
  });

  it('parse_mixed_jie_hui_juan', 0, () => {
    const chapters = parser.parseChapters('第一节 开始\n内容1\n第二回 继续\n内容2\n第三卷 结束\n内容3');
    expect(3).assertEqual(chapters.length);
  });

  it('parse_prologue_and_xiezi', 0, () => {
    const prologue = parser.parseChapters('序章 开始\n引言内容\n第一章 正文\n内容');
    expect(2).assertEqual(prologue.length);
    expect('序章 开始').assertEqual(prologue[0].name);
    const xiezi = parser.parseChapters('楔子 起源\n内容\n第一章 正式\n内容');
    expect(2).assertEqual(xiezi.length);
    expect('楔子 起源').assertEqual(xiezi[0].name);
  });

  it('parse_english_chapter_case_insensitive', 0, () => {
    expect(2).assertEqual(parser.parseChapters('Chapter 1 Begin\ncontent1\nChapter 2 End\ncontent2').length);
    expect(2).assertEqual(parser.parseChapters('chapter 1 intro\ncontent\nchapter 2 next\ncontent').length);
  });

  it('parse_standalone_volume', 0, () => {
    const chapters = parser.parseChapters('卷一 起源\n内容1\n卷二 发展\n内容2');
    expect(2).assertEqual(chapters.length);
    expect('卷一 起源').assertEqual(chapters[0].name);
  });

  it('no_false_match_feng_and_juanxincai', 0, () => {
    const feng = parser.parseChapters('第一封信\n内容正文段落\n卷心菜做法\n更多内容');
    expect(true).assertEqual(feng.length >= 1);
    expect('第1节').assertEqual(feng[0].name);
    const juan = parser.parseChapters('第一卷心菜的做法\n详细步骤\n第一章 正式开始\n正文');
    expect(1).assertEqual(juan.length);
    expect('第一章 正式开始').assertEqual(juan[0].name);
  });

  it('parse_empty_content', 0, () => {
    expect(0).assertEqual(parser.parseChapters('').length);
    expect(0).assertEqual(parser.parseChapters('\n\n   \n').length);
  });

  it('parse_intro_as_prologue', 0, () => {
    const intro = '这是故事开始前的引言，介绍背景和设定，超过二十个字才会被识别为序章。';
    const chapters = parser.parseChapters(intro + '\n第一章 开始\n内容');
    expect(2).assertEqual(chapters.length);
    expect('序章').assertEqual(chapters[0].name);
  });

  it('parse_bare_chapter_titles', 0, () => {
    expect(2).assertEqual(parser.parseChapters('第一章\n正文内容一\n第二章\n正文内容二').length);
    expect(1).assertEqual(parser.parseChapters('序章\n正文').length);
    expect(1).assertEqual(parser.parseChapters('第一章\n正文').length);
  });

  it('parse_same_line_two_titles_single_chapter', 0, () => {
    expect(1).assertEqual(parser.parseChapters('第一章 第一章 第二章\n正文').length);
  });

  it('parse_crlf_content_keeps_chapters', 0, () => {
    const chapters = parser.parseChapters('第一章 开始\r\n内容1\r\n第二章 继续\r\n内容2\r\n');
    expect(2).assertEqual(chapters.length);
    expect('第一章 开始').assertEqual(chapters[0].name);
  });

  it('parse_tail_directory_excluded_from_body', 0, () => {
    const body = '正文内容'.repeat(60);
    const lines = [body];
    for (let i = 0; i < 12; i++) lines.push(`第${i + 1}章 标题${i}`);
    const chapters = parser.parseChapters(lines.join('\n'));
    // 尾部十几行连续标题构成目录，正文之前没有标题 → 只有一段"序章"正文
    expect(1).assertEqual(chapters.length);
    expect('序章').assertEqual(chapters[0].name);
    expect(body).assertEqual(chapters[0].content);
  });

  it('parse_no_heading_single_line_becomes_prologue', 0, () => {
    // 单行无换行、无标题：正文积累超过 50 字 → 状态机产出一段"序章"（旧实现同样不走 chunk 兜底）
    const chapters = parser.parseChapters('这是一段很长的文本内容。'.repeat(300));
    expect(1).assertEqual(chapters.length);
    expect('序章').assertEqual(chapters[0].name);
  });

  it('parse_no_heading_short_lines_uses_chunk_fallback', 0, () => {
    const chapters = parser.parseChapters('第一封信\n内容正文段落\n卷心菜做法\n更多内容');
    expect(true).assertEqual(chapters.length >= 1);
    expect('第1节').assertEqual(chapters[0].name);
  });

  it('parse_never_uses_full_content_split', 0, () => {
    // 硬约束：不允许再出现对整篇 content 的 split('\n')（会造出几十万行的中间数组）
    const src = fs.readFileSync(path.join(COMMON, 'TxtParser.ets'), 'utf8');
    expect(false).assertEqual(/\.split\('\\n'\)/.test(src));
  });

  it('parse_spaced_arabic_number_headings', 0, () => {
    // 真机反馈的「多章并一章」主因：数字两侧带空格，旧规则要求紧贴「第X章」→ 认不出
    const chapters = parser.parseChapters('第 1 章 标题\n内容1\n第 2 章 发展\n内容2');
    expect(2).assertEqual(chapters.length);
    expect('第 1 章 标题').assertEqual(chapters[0].name);
  });

  it('parse_fullwidth_and_chinese_uppercase_number_headings', 0, () => {
    expect(3).assertEqual(parser.parseChapters('第１章 标题\n内容\n第２章 发展\n内容\n第３章 结局\n内容').length);
    expect(3).assertEqual(parser.parseChapters('第壹章 标题\n内容\n第贰章 发展\n内容\n第叁章 结局\n内容').length);
    expect(2).assertEqual(parser.parseChapters('第廿一章 标题\n内容\n第廿二章 发展\n内容').length);
    expect(2).assertEqual(parser.parseChapters('第〇一章 标题\n内容\n第〇二章 发展\n内容').length);
  });

  it('parse_chinese_two_in_large_chapter_number', 0, () => {
    // 真机样本：3260 用「三千二百六十」，3261~3276 用「三千两百六十一」（「两」字），
    // 3277 又用回「三千二百七十七」。旧字符集没有「两」，中间 16 章全被并掉，
    // 表现为「只认出 3260，下一章直接跳到 3277」。
    const body = '正文内容'.repeat(20);
    const text = [
      '第三千二百六十章 照面', body,
      '第三千两百六十一章 当场打爆', body,
      '第三千两百七十六章 分胜负', body,
      '第三千二百七十七章 结局', body,
    ].join('\n');
    const chapters = parser.parseChapters(text);
    expect(4).assertEqual(chapters.length);
    expect('第三千两百六十一章 当场打爆').assertEqual(chapters[1].name);
    expect('第三千两百七十六章 分胜负').assertEqual(chapters[2].name);
  });

  it('parse_pure_numeric_numbered_headings', 0, () => {
    expect(3).assertEqual(parser.parseChapters('001 标题\n内容1\n002 发展\n内容2\n003 结局\n内容3').length);
    expect(3).assertEqual(parser.parseChapters('1. 标题\n内容1\n2. 发展\n内容2\n3. 结局\n内容3').length);
  });

  it('extended_headings_do_not_misread_body_lines', 0, () => {
    // 「2023年…」是正文，不能因为以数字开头就被纯数字编号规则吃掉
    const body = '2023年他终于明白，第三章里埋下的伏笔。'.repeat(6);
    const chapters = parser.parseChapters('第一章 开始\n' + body + '\n第二章 继续\n内容');
    expect(2).assertEqual(chapters.length);
    expect(true).assertEqual(chapters[0].content.includes('2023年'));
  });

  it('parse_matches_legacy_implementation_on_fixed_cases', 0, () => {
    const cases = [
      '',
      '\n\n   \n\n',
      '第一章 开始\n内容1\n第二章 继续\n内容2',
      '第一章\n正文内容一\n第二章\n正文内容二',
      '第一卷心菜的做法\n详细步骤\n第一章 正式开始\n正文',
      '第一章 第一节 第二回 第三卷 结束\n内容1\n内容2',
      '第一章 标题\n' + '正文内容'.repeat(60) + '\n为了方便下次阅读，正文 第七章 名字 的阅读记录\n' + '尾巴内容'.repeat(30),
      '正文内容'.repeat(60) + '\n第一章 A\n第二章 B\n第三章 C\n第四章 D\n第五章 E\n第六章 F',
      '第一章 开始\r\n内容1\r\n第二章 继续\r\n内容2\r\n',
      'x'.repeat(100000),
    ];
    for (const content of cases) {
      assertSameChapters(refParseChapters(content), parser.parseChapters(content));
    }
  });

  it('parse_matches_legacy_implementation_on_fuzz_corpus', 0, () => {
    const rnd = mulberry32(20261102);
    for (let i = 0; i < 400; i++) {
      const content = makeFuzzDoc(rnd);
      const expected = refParseChapters(content);
      const actual = parser.parseChapters(content);
      expect(expected.length).assertEqual(actual.length);
      for (let k = 0; k < expected.length; k++) {
        expect(expected[k].name).assertEqual(actual[k].name);
        expect(expected[k].content).assertEqual(actual[k].content);
      }
    }
  });

  it('parse_matches_legacy_implementation_on_tail_heading_mixes', 0, () => {
    const rnd = mulberry32(777);
    const body = '正文内容'.repeat(60);
    for (let i = 0; i < 120; i++) {
      const tail = Math.floor(rnd() * 15) + 1;
      const lines = [body];
      for (let k = 0; k < tail; k++) {
        lines.push(`第${k + 1}章 标题${k}`);
        if (rnd() < 0.3) lines.push(rnd() < 0.5 ? '' : '手机阅读');
      }
      const text = lines.join('\n');
      assertSameChapters(refParseChapters(text), parser.parseChapters(text));
    }
  });
});
