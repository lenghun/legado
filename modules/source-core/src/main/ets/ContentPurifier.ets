/**
 * ContentPurifier — 正文广告净化（纯函数，无 ohos 依赖）
 *
 * 小说站的正文里常年混两类东西，它们会跟着正文一起分页、一起被 TTS 念出来：
 * 1. 站点推广行：「请记住本站域名 www.xxx.com」「手机版阅读网址 m.xxx.com」「天才一秒记住本站」
 * 2. 采集副作用：整段重复一遍、正文首行又抄一遍章节标题
 *
 * 判定分三级，原则是**宁可漏删，不能误删正文**：
 * - 命中站点强推广词（正文里几乎不会整行出现的组合）→ 整行丢
 * - 行内有网址/域名 → 去掉网址后几乎不剩字、或剩下的不成句 → 整行丢；否则只抹网址片段
 * - 短行（≤30 字）+ 站点弱词 + 句末没有标点 → 整行丢（「本站首发」丢，「他喜欢阅读。」留）
 *
 * 网址识别覆盖 `http(s)://…`、`www.…` 与裸域名（.com/.net/.cn/…），正文里嵌的网址只抹片段、保留句子。
 *
 * 内置规则之上还叠一层**用户自定义规则**（PurifyRules：整段丢弃 / 只抹片段），
 * 用户在阅读页选中正文即可添加，所以这里必须接受外部规则表、不能自己读存储。
 */
import { PurifyRule, NO_RULES, NO_TEXTS, RULE_MODE_LINE, isTextDisabled,
  matchLineRule, applyFragmentRules } from './PurifyRules';

/** 强推广词：整行命中即丢（这些组合在正常叙事里不会成句出现） */
const AD_STRONG: string[] = [
  '请记住本站', '记住本站', '本站域名', '本站地址', '本站网址', '最新网址', '备用网址',
  '永久地址', '发布页', '手机版阅读', '手机阅读网', '无弹窗', '更新最快', '加入书签',
  '一秒记住', '笔趣阁', 'uu看书', '顶点小说', '番茄小说', '请收藏本站', '收藏本站',
  '本章未完', '点击下一页', '章节报错', '求推荐票', '求月票', '投推荐票', '书友群',
  '微信公众号', '微信搜索', '更多精彩小说', '无错小说', '本站所有小说', '转载作品',
  '网友上传', '仅供试阅', '请购买正版', '内容加载失败', '请刷新重试', '手打更新', '正在手打',
];

/** 弱词：只有「短行 + 无句末标点」才认定为广告，避免把正常句子整行删掉 */
const AD_WEAK: string[] = [
  '本站', '首发', '广告', '小说', '阅读', '下载', '书友', '推荐', '收藏', '订阅', '月票', '打赏', '章节',
];

/** 一行最多这么长还带网址，基本只可能是推广（再长就只抹网址、不删行） */
const SHORT_LINE_CHARS: number = 30;

/** 去掉网址后至少要剩这么多字，且成句，才认为这行有正文 */
const URL_LINE_MIN_TEXT: number = 12;

/** 相邻两行完全相同且不短于这个长度 → 判为采集重复，只留一行 */
const MIN_DUP_CHARS: number = 12;

/** 句末标点：出现即认为这行是正常叙述，不按「短行广告」处理 */
const SENTENCE_END: RegExp = /[。！？…；」』"]/;

/** 行内网址片段：协议 / www / 裸域名（常见 TLD），到中文标点或空白为止 */
const URL_SOURCE: string =
  '(?:https?:\\/\\/|www\\.)[^\\s，。！？；：、（）()《》【】「」<>\\u3000]+'
  + '|(?:[a-z0-9][a-z0-9-]{0,40}\\.)+(?:com|net|org|info|top|xyz|vip|club|online|shop|site|wang|ren|link|pro|fun|space|cc|cn|la|me|tv|io|co|biz|tw|hk|us|app)'
  + '(?:\\/[^\\s，。！？；：、（）()《》【】「」<>\\u3000]*)?';

/** 每次都新建 RegExp：带 g 的正则放在模块级会被 lastIndex 记忆污染 */
function urlRegex(flags: string): RegExp {
  return new RegExp(URL_SOURCE, flags);
}

function containsAny(lowerText: string, words: string[]): boolean {
  for (let i = 0; i < words.length; i++) {
    if (lowerText.includes(words[i])) { return true; }
  }
  return false;
}

/** 同 containsAny，但跳过用户已在规则页关掉的词（关掉 = 这个词不再算广告） */
function containsAnyEnabled(lowerText: string, words: string[], disabled: string[]): boolean {
  for (let i = 0; i < words.length; i++) {
    if (!lowerText.includes(words[i])) { continue; }
    if (disabled.length > 0 && isTextDisabled(disabled, words[i])) { continue; }
    return true;
  }
  return false;
}

/**
 * 内置强推广词 → 规则列表。规则页把这份列表作为「内置规则」直接展示，
 * 用户可逐条关闭；净化本身仍用 AD_STRONG + disabled 黑名单，不重复走规则匹配。
 */
export function builtinStrongRules(): PurifyRule[] {
  const out: PurifyRule[] = [];
  for (let i = 0; i < AD_STRONG.length; i++) {
    out.push({ text: AD_STRONG[i], mode: RULE_MODE_LINE });
  }
  return out;
}

/** 行内是否含网址/域名 */
export function containsUrl(text: string): boolean {
  if (!text) { return false; }
  return urlRegex('i').test(text);
}

/** 抹掉行内网址片段，并收拾残留的空括号、双空格、标点前空格；**保留行首缩进**（段落判定的依据） */
export function stripUrls(text: string): string {
  if (!text) { return ''; }
  let out: string = text.replace(urlRegex('gi'), ' ');
  out = out.replace(/[（(]\s*[)）]/g, '');
  out = out.replace(/[【\[]\s*[】\]]/g, '');
  out = out.replace(/[ \t]{2,}/g, ' ');
  out = out.replace(/\s+([，。！？；：、）》」』])/g, '$1');
  return out.replace(/[ \t]+$/, ''); // 只收行尾空白，行首缩进必须留着
}

/** 这一行是否整行都是广告（调用方直接丢弃）。用户规则优先于内置判定。 */
export function isAdLine(line: string, rules: PurifyRule[] = NO_RULES,
  disabled: string[] = NO_TEXTS): boolean {
  const s: string = (line || '').trim();
  if (!s) { return false; }
  if (matchLineRule(rules, s) !== '') { return true; }
  const lower: string = s.toLowerCase();
  if (containsAnyEnabled(lower, AD_STRONG, disabled)) { return true; }

  if (containsUrl(s)) {
    const rest: string = stripUrls(s);
    const dense: number = rest.replace(/\s+/g, '').length;
    // 去掉网址后不剩正文，或剩下的不成句（没有句末标点）→ 整行是推广
    if (dense < URL_LINE_MIN_TEXT || !SENTENCE_END.test(rest)) { return true; }
    return false;
  }

  if (s.length <= SHORT_LINE_CHARS && !SENTENCE_END.test(s) && containsAny(lower, AD_WEAK)) { return true; }
  return false;
}

/** 正文首行常常把章节标题又抄一遍（标题由 buildChapterParagraphs 统一补），这里丢掉重复的那行 */
function isDuplicateTitle(plainLine: string, plainTitle: string): boolean {
  if (!plainTitle) { return false; }
  return plainLine === plainTitle;
}

/**
 * 净化一章正文。
 * @param text 已经过 sanitizeChapterHtml 的纯文本（可含换行）
 * @param chapterName 章节名，用于丢掉正文首行重复的标题（可选）
 * @param rules 用户自定义规则（可选；空表时与内置规则完全一致）
 * @param disabled 用户关掉的内置强推广词（可选；关掉后该词不再触发整行删除）
 */
export function purifyChapterText(text: string, chapterName: string = '',
  rules: PurifyRule[] = NO_RULES, disabled: string[] = NO_TEXTS): string {
  if (!text) { return ''; }
  const plainTitle: string = (chapterName || '').replace(/\s+/g, '');
  const lines: string[] = text.split('\n');
  const out: string[] = [];
  let titleConsumed: boolean = false;

  for (let i = 0; i < lines.length; i++) {
    const line: string = lines[i];
    const s: string = line.trim();
    if (!s) {
      // 连续空行压成一个
      if (out.length > 0 && out[out.length - 1] !== '') { out.push(''); }
      continue;
    }
    if (isAdLine(s, rules, disabled)) { continue; }

    let kept: string = stripUrls(line); // 保留段落缩进
    if (rules.length > 0) {
      // 片段规则：只抹掉用户选中的那几个字，句子其余部分留下
      kept = applyFragmentRules(rules, kept);
    }
    if (!kept.trim()) { continue; }
    if (!titleConsumed && isDuplicateTitle(kept.replace(/\s+/g, ''), plainTitle)) {
      titleConsumed = true;
      continue;
    }
    titleConsumed = true;

    const prev: string = out.length > 0 ? out[out.length - 1] : '';
    const dense: string = kept.replace(/\s+/g, '');
    if (dense.length >= MIN_DUP_CHARS && dense === prev.replace(/\s+/g, '')) { continue; }
    out.push(kept);
  }

  while (out.length > 0 && out[out.length - 1] === '') { out.pop(); }
  return out.join('\n');
}
