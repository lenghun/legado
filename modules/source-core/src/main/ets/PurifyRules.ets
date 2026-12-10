/**
 * PurifyRules — 用户自定义净化规则（纯函数，无 ohos 依赖）
 *
 * 内置规则（ContentPurifier 的 AD_STRONG / 网址判定）只能覆盖常见站点；每个源都有自己
 * 那几句推广词，所以规则要能编辑、也要能在阅读时选中正文直接加。规则只有两种语义：
 *
 * - `line`：**整段丢弃**。行内出现这段文字 → 这一整行（自然段）都不进正文、不朗读。
 *   适合「本章未完请点击下一页」「天才一秒记住本站」这类混在段落之间/段落里的整句广告。
 * - `fragment`：**只抹这段**。行内出现就把这几个字删掉，句子其余部分保留。
 *   适合正文里嵌的推广尾巴（网址、公众号、书友群号）。
 *
 * 归一化口径很关键：规则与正文都按 `normalizeRuleText` 压空白后再比对，
 * 这样用户连全角缩进一起选中也能命中，而正文本身一个字都不用改（缩进是 SpeechUnits
 * 判断跨页段落归属的依据，见 ContentPurifier 顶部说明）。
 */

export interface PurifyRule {
  /** 归一化后的规则文本（1~RULE_MAX_CHARS 字） */
  text: string;
  /** RULE_MODE_LINE 整行丢 / RULE_MODE_FRAGMENT 只抹片段 */
  mode: string;
  /** 列表标记：来自内置强推广词（只用于 UI 区分，不入库） */
  builtin?: boolean;
  /** 列表标记：内置规则已被用户关掉（只用于 UI，真实状态在 disabled 表里） */
  disabled?: boolean;
}

export const RULE_MODE_LINE: string = 'line';
export const RULE_MODE_FRAGMENT: string = 'fragment';

/** 单条规则最长字数：再长基本是误选整段正文，只会把正文删没 */
export const RULE_MAX_CHARS: number = 80;

/** 规则条数上限：这是逐行逐条的 includes，300 条足够覆盖几十个源 */
export const RULE_MAX_COUNT: number = 300;

/** 零宽字符：从网页复制来的文本常带，肉眼看不见但会让 includes 永远不命中 */
const ZERO_WIDTH: RegExp = /[\u200b-\u200f\ufeff]/g;

/** 至少含一个文字/数字，纯标点（用户只选中了「。」）不算规则 */
const HAS_WORD: RegExp = /[\u4e00-\u9fa5A-Za-z0-9]/;

/** 空规则表常量：默认参数用它，避免每次调用都新建数组 */
export const NO_RULES: PurifyRule[] = [];

/** 空文本表：内置禁用表的默认参数 */
export const NO_TEXTS: string[] = [];

/** 归一化：去零宽字符、空白（含全角空格）压成一个半角空格、去首尾空白 */
export function normalizeRuleText(raw: string): string {
  if (!raw) { return ''; }
  return raw.replace(ZERO_WIDTH, '').replace(/\s+/g, ' ').trim();
}

/** 是否可入库：归一化后 1~80 字且含文字/数字 */
export function isValidRuleText(raw: string): boolean {
  const s: string = normalizeRuleText(raw);
  if (s.length < 1 || s.length > RULE_MAX_CHARS) { return false; }
  return HAS_WORD.test(s);
}

function safeMode(mode: string): string {
  return mode === RULE_MODE_FRAGMENT ? RULE_MODE_FRAGMENT : RULE_MODE_LINE;
}

function sameText(a: string, b: string): boolean {
  return a.toLowerCase() === b.toLowerCase();
}

/** 追加一条（不存在才返回新数组）；同文本已存在时按新模式替换并置顶 */
function pushUnique(out: PurifyRule[], text: string, mode: string): void {
  if (out.length >= RULE_MAX_COUNT) { return; }
  for (let i = 0; i < out.length; i++) {
    if (sameText(out[i].text, text)) { return; }
  }
  const rule: PurifyRule = { text: text, mode: safeMode(mode) };
  out.push(rule);
}

/**
 * 宽容解析：接受 `[{text,mode}]`，也接受旧格式 `["纯字符串"]` 与缺字段的对象；
 * 坏 JSON 返回空表（不让一条脏数据把整份规则废掉）。重复文本只留第一条。
 */
export function parseRules(raw: string): PurifyRule[] {
  const out: PurifyRule[] = [];
  const s: string = (raw || '').trim();
  if (!s) { return out; }
  try {
    const arr = JSON.parse(s) as Object[];
    if (!arr || !Array.isArray(arr)) { return out; }
    for (let i = 0; i < arr.length; i++) {
      const item: Object = arr[i];
      if (typeof item === 'string') {
        pushUnique(out, normalizeRuleText(item), RULE_MODE_LINE);
        continue;
      }
      const rec = item as Record<string, Object>;
      const tv: Object | undefined = rec['text'];
      if (typeof tv !== 'string') { continue; }
      const text: string = normalizeRuleText(tv);
      if (!isValidRuleText(text)) { continue; }
      const mv: Object | undefined = rec['mode'];
      pushUnique(out, text, typeof mv === 'string' ? mv : RULE_MODE_LINE);
    }
  } catch (e) {
    return [];
  }
  return out;
}

export function serializeRules(rules: PurifyRule[]): string {
  // 只落 text/mode：builtin/disabled 是列表标记，写进存储会在下次解析时变成脏字段
  const out: PurifyRule[] = [];
  for (let i = 0; i < rules.length; i++) {
    out.push({ text: rules[i].text, mode: safeMode(rules[i].mode) });
  }
  return JSON.stringify(out);
}

/** 新增/更新规则：返回**新数组**（旧数组不动，UI 才能靠引用变化重渲染） */
export function addRule(rules: PurifyRule[], rawText: string, mode: string): PurifyRule[] {
  const text: string = normalizeRuleText(rawText);
  if (!isValidRuleText(text)) { return rules; }
  const out: PurifyRule[] = [];
  const rule: PurifyRule = { text: text, mode: safeMode(mode) };
  out.push(rule); // 新加的置顶，列表第一屏就能看到
  for (let i = 0; i < rules.length; i++) {
    if (sameText(rules[i].text, text)) { continue; } // 同文本=改模式，不重复入库
    if (out.length >= RULE_MAX_COUNT) { break; }
    out.push(rules[i]);
  }
  return out;
}

/** 删除第 index 条；越界返回原数组 */
export function removeRuleAt(rules: PurifyRule[], index: number): PurifyRule[] {
  if (index < 0 || index >= rules.length) { return rules; }
  const out: PurifyRule[] = [];
  for (let i = 0; i < rules.length; i++) {
    if (i !== index) { out.push(rules[i]); }
  }
  return out;
}

/** 文本是否已存在（同文本不同模式也算存在，用于提示「更新模式」） */
export function findRuleIndex(rules: PurifyRule[], rawText: string): number {
  const text: string = normalizeRuleText(rawText);
  for (let i = 0; i < rules.length; i++) {
    if (sameText(rules[i].text, text)) { return i; }
  }
  return -1;
}

// ── 内置规则的「关闭表」────────────────────────────────────────────────────
// 内置强推广词（ContentPurifier.AD_STRONG）直接作为默认规则展示在列表里，让用户看得见、
// 也关得掉。关掉不删词表（那是代码），只把文本记进 disabled 表，净化时跳过它。

/** 宽容解析禁用表：`["本站域名","记 住 本站"]`，坏 JSON 当空表，重复只留一条 */
export function parseTextList(raw: string): string[] {
  const out: string[] = [];
  const s: string = (raw || '').trim();
  if (!s) { return out; }
  try {
    const arr = JSON.parse(s) as Object[];
    if (!arr || !Array.isArray(arr)) { return out; }
    for (let i = 0; i < arr.length; i++) {
      const item: Object = arr[i];
      if (typeof item !== 'string') { continue; }
      const text: string = normalizeRuleText(item);
      if (!isValidRuleText(text) || isTextDisabled(out, text)) { continue; }
      out.push(text);
    }
  } catch (e) {
    return [];
  }
  return out;
}

export function serializeTextList(list: string[]): string {
  return JSON.stringify(list);
}

/** 这条规则是否被关掉（大小写不敏感） */
export function isTextDisabled(disabled: string[], text: string): boolean {
  if (disabled.length === 0) { return false; }
  const needle: string = normalizeRuleText(text).toLowerCase();
  if (!needle) { return false; }
  for (let i = 0; i < disabled.length; i++) {
    if (normalizeRuleText(disabled[i]).toLowerCase() === needle) { return true; }
  }
  return false;
}

/** 关掉一条（已在表里则原样返回，UI 靠引用变化判断要不要重渲染） */
export function disableRule(disabled: string[], text: string): string[] {
  const clean: string = normalizeRuleText(text);
  if (!isValidRuleText(clean) || isTextDisabled(disabled, clean)) { return disabled; }
  const out: string[] = [];
  for (let i = 0; i < disabled.length; i++) { out.push(disabled[i]); }
  out.push(clean);
  return out;
}

/** 重新启用一条；本来就没关则原样返回 */
export function enableRule(disabled: string[], text: string): string[] {
  const needle: string = normalizeRuleText(text).toLowerCase();
  let found: boolean = false;
  const out: string[] = [];
  for (let i = 0; i < disabled.length; i++) {
    if (normalizeRuleText(disabled[i]).toLowerCase() === needle) {
      found = true;
      continue;
    }
    out.push(disabled[i]);
  }
  return found ? out : disabled;
}

/**
 * 规则页列表 = 用户规则（新加的在前）+ 内置规则（builtin=true，带 disabled 状态）。
 * 用户规则与内置规则文本重复时只留用户那条（用户已经能自己管，不必看两遍）。
 */
export function buildRuleView(builtin: PurifyRule[], user: PurifyRule[],
  disabled: string[]): PurifyRule[] {
  const out: PurifyRule[] = [];
  for (let i = 0; i < user.length; i++) {
    out.push({ text: user[i].text, mode: safeMode(user[i].mode) });
  }
  for (let i = 0; i < builtin.length; i++) {
    if (findRuleIndex(user, builtin[i].text) >= 0) { continue; }
    const off: boolean = isTextDisabled(disabled, builtin[i].text);
    out.push({ text: builtin[i].text, mode: safeMode(builtin[i].mode), builtin: true, disabled: off });
  }
  return out;
}

/**
 * 行内是否命中「整段丢弃」规则；命中返回规则文本，未命中返回 ''。
 * 正文与规则都归一化后比对，所以带不带全角缩进、中间夹几个空格都能对上。
 */export function matchLineRule(rules: PurifyRule[], line: string): string {
  if (rules.length === 0) { return ''; }
  const normLine: string = normalizeRuleText(line).toLowerCase();
  if (!normLine) { return ''; }
  for (let i = 0; i < rules.length; i++) {
    if (rules[i].mode !== RULE_MODE_LINE) { continue; }
    const needle: string = rules[i].text.toLowerCase();
    if (needle.length > 0 && normLine.includes(needle)) { return rules[i].text; }
  }
  return '';
}

/** 大小写不敏感地全量替换（不用正则，省掉转义踩坑） */
function replaceAllCI(hay: string, needle: string, repl: string): string {
  if (!needle) { return hay; }
  const lowHay: string = hay.toLowerCase();
  const lowNeedle: string = needle.toLowerCase();
  let out: string = '';
  let from: number = 0;
  while (from <= hay.length) {
    const at: number = lowHay.indexOf(lowNeedle, from);
    if (at < 0) { out += hay.substring(from); break; }
    out += hay.substring(from, at) + repl;
    from = at + needle.length;
  }
  return out;
}

/** 抹掉所有「片段」规则；**保留行首缩进**（缩进是跨页段落归属的判据，见 ContentPurifier） */
export function applyFragmentRules(rules: PurifyRule[], text: string): string {
  if (rules.length === 0 || !text) { return text; }
  let out: string = text;
  for (let i = 0; i < rules.length; i++) {
    if (rules[i].mode !== RULE_MODE_FRAGMENT) { continue; }
    out = replaceAllCI(out, rules[i].text, '');
  }
  return out;
}
