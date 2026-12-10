// 由 entry 与 ohosTest 的实际 import 生成；新增使用点时同步补充，避免整包 export *。
export { BookItem, BookInfo, ChapterItem, BookSource, SourceInfo } from './src/main/ets/BookSourceTypes';
export { MAX_SOURCES_PER_BOOK, keepBookSourceKeys } from './src/main/ets/BookshelfSourceFlow';
export { findChapterByName, chapterKey } from './src/main/ets/ChapterMatch';
export { emptyContentHint, isContentRuleScripted } from './src/main/ets/ContentRuleSupport';
export { cleanForMeasure, validateChapterText, validateLocalChapterText, isExternalLinkOnly } from './src/main/ets/ContentValidator';
export { queryAll } from './src/main/ets/CssSelector';
export { DomNode, parseHtml, textContent, innerHtml } from './src/main/ets/HtmlDom';
export { sanitizeChapterHtml } from './src/main/ets/HtmlSanitizer';
export { purifyChapterText, isAdLine, containsUrl, stripUrls, builtinStrongRules } from './src/main/ets/ContentPurifier';
export { PurifyRule, RULE_MODE_LINE, RULE_MODE_FRAGMENT, RULE_MAX_CHARS, RULE_MAX_COUNT, NO_RULES, NO_TEXTS,
  normalizeRuleText, isValidRuleText, parseRules, serializeRules, addRule, removeRuleAt, findRuleIndex,
  matchLineRule, applyFragmentRules, parseTextList, serializeTextList, isTextDisabled, disableRule, enableRule,
  buildRuleView } from './src/main/ets/PurifyRules';
export { IBookSourceEngine } from './src/main/ets/IBookSourceEngine';
export { primeAjaxCache, clearAjaxCache } from './src/main/ets/JsExprRuntime';
export { extractBookNameFromUri } from './src/main/ets/LocalBookImport';
export { handleQRScanResult, extractUrlFromScanResult } from './src/main/ets/QRImport';
export { RuleRoot, docTitle, applyRule, fullUrl, applyItemTemplate, parseSearchUrl } from './src/main/ets/RuleEngineCore';
export { SearchResult, MatchType, getMatchType, makeSearchKey, isSearchNameUsable, normalizeSearchAuthor, sortResults } from './src/main/ets/SearchSort';
export { extractArray, splitMergedChapters } from './src/main/ets/SourceFormatCompat';
export { parseSourceCode } from './src/main/ets/SourceParser';
export { SwitchUpdate, SwitchUpdateBuffer, applySwitchRow } from './src/main/ets/SwitchPanelBatch';
export { STATUS_MISS, PanelRows, splitPanelRows } from './src/main/ets/SwitchPanelFlow';
export { ProbeResult, RefreshSource, RefreshItemInfo, RefreshPorts, RefreshSink, hostOf, groupByHost, runSwitchRefreshPipeline } from './src/main/ets/SwitchRefreshFlow';
export { SourceOption, updateSourceOptionStatus, SourceLookup, TaskSourceEntry, ReplayItem, ReplayPlan, buildSourceOptions, upsertTaskSource, appendTaskMiss, shouldPersistTaskHit, shouldPersistTaskMiss, planTaskReplay, sortSourceOptionsFlocked, isStrictNameMatch, pickSwitchChapterIndex, isNoticeChapter } from './src/main/ets/SwitchSourceFlow';
export { ParsedChapter, findChapterHeadings, parseChapters } from './src/main/ets/TxtParser';
export { ChunkedTextDecoder, looksLikeGbk } from './src/main/ets/TxtStreamFlow';
