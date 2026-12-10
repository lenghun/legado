/**
 * TextPurifySetting — 正文净化开关 + 规则存储 + 唯一入库入口
 *
 * 净化必须在**同一条入口**上做：阅读页排版、TTS 朗读、章末预热三处拿到的文本
 * 差一个字，预热出来的音频就命中不了缓存（同 SpeechUnits 的教训）。
 * 所以：
 * - 阅读页 `loadContent`：sanitize → 判外部链接章节 → `purifyIfEnabled`
 * - 章末预热 `warmNextChapterFirstPage`：`prepareChapterText`（sanitize + 净化一步到位）
 *
 * 存三个键：
 * - `content_purify_v1` 总开关（默认开，只有显式 '0' 才关）
 * - `content_purify_rules_v1` 用户自定义规则（默认空表）
 * - `content_purify_builtin_off_v1` 用户关掉的内置强推广词（默认空表）
 *
 * 内置规则不写进用户规则表：那样会把 38 个词和用户自己加的两三条混在一起，
 * 也没法在词表升级时同步。规则页展示时把内置词和用户规则拼成一个列表，
 * 关掉内置词只记禁用表，净化时跳过该词。
 * 注意：本文件不是 UI 文件，不碰 AppStorage（条数回推由设置页/规则页两个页面自己做）。
 */
import { Storage } from '@audiobook/shared-infra';
import { sanitizeChapterHtml, purifyChapterText, PurifyRule, parseRules, serializeRules,
  addRule, removeRuleAt, buildRuleView, builtinStrongRules, parseTextList, serializeTextList,
  disableRule, enableRule } from '@audiobook/source-core';

export const CONTENT_PURIFY_KEY: string = 'content_purify_v1';
export const CONTENT_PURIFY_RULES_KEY: string = 'content_purify_rules_v1';
export const CONTENT_PURIFY_BUILTIN_OFF_KEY: string = 'content_purify_builtin_off_v1';

export function isContentPurifyEnabled(): boolean {
  return Storage.getInstance().get(CONTENT_PURIFY_KEY, '1') !== '0';
}

export function setContentPurifyEnabled(on: boolean): void {
  Storage.getInstance().put(CONTENT_PURIFY_KEY, on ? '1' : '0');
}

/** 当前自定义规则（坏数据已在 parseRules 里逐条丢弃） */
export function getPurifyRules(): PurifyRule[] {
  return parseRules(Storage.getInstance().get(CONTENT_PURIFY_RULES_KEY, ''));
}

export function savePurifyRules(rules: PurifyRule[]): void {
  Storage.getInstance().put(CONTENT_PURIFY_RULES_KEY, serializeRules(rules));
}

/** 自定义规则条数（设置页副标题用；不含内置） */
export function getUserRuleCount(): number {
  return getPurifyRules().length;
}

/** 被用户关掉的内置强推广词 */
export function getDisabledBuiltin(): string[] {
  return parseTextList(Storage.getInstance().get(CONTENT_PURIFY_BUILTIN_OFF_KEY, ''));
}

function saveDisabledBuiltin(disabled: string[]): void {
  Storage.getInstance().put(CONTENT_PURIFY_BUILTIN_OFF_KEY, serializeTextList(disabled));
}

/** 规则页要展示的列表：用户规则（新加的在前）+ 内置规则（带启用/关闭状态） */
export function getRuleView(): PurifyRule[] {
  return buildRuleView(builtinStrongRules(), getPurifyRules(), getDisabledBuiltin());
}

/** 新增/更新一条（同文本视为改模式）；返回新的列表视图，调用方直接拿去 setState */
export function addPurifyRule(rawText: string, mode: string): PurifyRule[] {
  savePurifyRules(addRule(getPurifyRules(), rawText, mode));
  return getRuleView();
}

/**
 * 删除列表第 index 条：内置 → 记入禁用表（词还在列表里，可再启用）；
 * 自定义 → 从用户规则表移除。列表前段就是用户规则，所以下标可以直接用。
 */
export function removePurifyRuleAt(index: number): PurifyRule[] {
  const view: PurifyRule[] = getRuleView();
  if (index < 0 || index >= view.length) { return view; }
  if (view[index].builtin === true) {
    saveDisabledBuiltin(disableRule(getDisabledBuiltin(), view[index].text));
  } else {
    savePurifyRules(removeRuleAt(getPurifyRules(), index));
  }
  return getRuleView();
}

/** 打开/关闭一条内置规则 */
export function setBuiltinRuleEnabled(text: string, on: boolean): PurifyRule[] {
  const prev: string[] = getDisabledBuiltin();
  saveDisabledBuiltin(on ? enableRule(prev, text) : disableRule(prev, text));
  return getRuleView();
}

/** 对已 sanitize 的正文按开关净化（阅读页用，外链章节判定在净化之前）。 */
export function purifyIfEnabled(text: string, chapterName: string): string {
  if (!isContentPurifyEnabled()) { return text; }
  return purifyChapterText(text, chapterName, getPurifyRules(), getDisabledBuiltin());
}

/** 原始正文 → 可排版文本（章末预热用，与阅读页同一套规则）。 */
export function prepareChapterText(raw: string, chapterName: string): string {
  return purifyIfEnabled(sanitizeChapterHtml(raw), chapterName);
}
