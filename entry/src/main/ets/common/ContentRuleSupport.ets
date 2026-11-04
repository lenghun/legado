/**
 * ContentRuleSupport — 判断书源的「正文规则」当前引擎能否处理（纯函数，可单测）
 *
 * 背景：Legado 书源的搜索/目录/正文三段规则可以是不同语法。常见组合是
 * 搜索=CSS、目录=CSS、正文=<js> 脚本块或 @css: 前缀或 java.* 工具调用。
 * 引擎只实现了 CSS / @js: / JSONPath / 模板，遇到后三种会静默返回空串，
 * 表现成"能搜到书、能看目录，但正文一片空白"。本模块用于把这种静默失败
 * 变成可解释的失败。
 */

export interface ContentRuleSupport {
  supported: boolean;
  reason: string;
}

const EMPTY_RULE: ContentRuleSupport = { supported: false, reason: '正文规则为空' };

/** 从书源 JSON 文本里取出正文规则字符串；非 JSON（Tauri JS 源）返回 null 表示"不适用" */
function extractContentRule(sourceCode: string): string | null {
  if (!sourceCode) { return ''; }
  const trimmed = sourceCode.trimStart();
  if (!trimmed.startsWith('{')) { return null; }
  try {
    const src = JSON.parse(trimmed) as Record<string, Object>;
    const rc = src['ruleContent'];
    if (rc === undefined || rc === null) { return ''; }
    if (typeof rc === 'string') { return rc; }
    const rcObj = rc as Record<string, Object>;
    const content = rcObj['content'];
    return content === undefined || content === null ? '' : String(content);
  } catch (e) {
    return '';
  }
}

/**
 * 分析正文规则是否被当前引擎支持。
 * @param sourceCode 书源 code（Legado JSON 文本或 Tauri 源文本）
 */
export function analyzeContentRule(sourceCode: string): ContentRuleSupport {
  const rule = extractContentRule(sourceCode);
  // Tauri（JS）源：整段就是 JS，由 _executeSource 执行，不走 Legado 规则解析
  if (rule === null) { return { supported: true, reason: '' }; }

  const text = rule.trim();
  if (!text) { return EMPTY_RULE; }
  const lower = text.toLowerCase();

  // 脚本类：一律不执行（架构原则）。按出现位置给不同原因，便于用户判断该不该换源。
  if (lower.indexOf('<js>') >= 0) {
    return { supported: false, reason: '正文规则使用 <js> 脚本块（当前版本不执行源脚本）' };
  }
  if (lower.indexOf('@js:') === 0) {
    return { supported: false, reason: '正文规则以 @js: 开头（当前版本不执行源脚本）' };
  }
  if (lower.indexOf('@js:') > 0) {
    return { supported: false, reason: '正文规则在 CSS 之后串联 @js:（当前版本不执行源脚本）' };
  }
  if (lower.indexOf('java.') >= 0) {
    return { supported: false, reason: '正文规则调用 java.* 工具（当前版本未提供兼容层）' };
  }
  // 注意：@css: 前缀已支持（引擎会剥离），所以不再判为不支持。
  // @json: 是另一种前缀（大小写不敏感），当前未实现 —— 不能和 @js: 混淆。
  if (lower.indexOf('@json:') === 0) {
    return { supported: false, reason: '正文规则使用 @json: 前缀（当前版本未实现）' };
  }
  return { supported: true, reason: '' };
}

/** 空正文时给用户看的提示语（纯函数，便于单测） */
export function emptyContentHint(sourceCode: string): string {
  const s = analyzeContentRule(sourceCode);
  if (s.supported) {
    return '本章未获取到正文（源站可能限流或改版），可点重试或换源';
  }
  return '该源无法提供正文：' + s.reason + '。请换源';
}

/** 该源的正文规则是否「注定拿不到」——用于换源面板提前标记，避免用户点进去才发现 */
export function isContentRuleBlocked(sourceCode: string): boolean {
  return !analyzeContentRule(sourceCode).supported;
}

/**
 * 是否「脚本类」正文规则（面板标记只用这个口径）。
 * 不含"规则为空"：空规则可能是导入残缺的临时状态，不适合在换源面板上判死刑。
 */
export function isContentRuleScripted(sourceCode: string): boolean {
  const s = analyzeContentRule(sourceCode);
  if (s.supported) { return false; }
  return s.reason.indexOf('脚本') >= 0 || s.reason.indexOf('java.') >= 0;
}
