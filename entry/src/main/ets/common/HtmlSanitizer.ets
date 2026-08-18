/**
 * HtmlSanitizer — 纯函数：清理章节内容中的 HTML 标签和实体。
 * 提取自 ReaderPage.loadContent，避免 UI 组件包含大量文本处理逻辑。
 *
 * ArkTS 严格模式兼容：无 any/unknown/解构/as any。
 */

/**
 * 清理 HTML 标签和实体，返回纯文本。
 *
 * 处理规则（与原 loadContent 中的 replace 链完全一致）：
 * 1. <br> → \n
 * 2. <p>/</p> → 移除标签，</p> 后补换行
 * 3. 移除其余所有 HTML 标签
 * 4. HTML 实体 → 对应字符（nbsp/ensp/emsp/amp/lt/gt/quot/apos 等）
 * 5. 数字实体（&#123; / &#x1F;）→ 移除
 * 6. Unicode 空格（U+00A0/U+2002/U+2003/U+2009）→ 半角空格
 * 7. 移除页码水印 "(第N/M页)"
 *
 * @param text 原始 HTML 文本
 * @returns 清理后的纯文本
 */
export function sanitizeChapterHtml(text: string): string {
  let result = text
    .replace(/<br\s*\/?>/g, '\n')
    .replace(/<p[^>]*>/g, '')
    .replace(/<\/p>/g, '\n')
    .replace(/<script[\s\S]*?<\/script>/gi, '')
    .replace(/<[^>]+>/g, '')
    .replace(/&nbsp;/g, ' ')
    .replace(/&ensp;/g, ' ')
    .replace(/&emsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&apos;/g, "'")
    .replace(/&#\d+;/g, '')
    .replace(/&#x[0-9a-fA-F]+;/g, '')
    .replace(/\u00a0/g, ' ')
    .replace(/\u2002/g, ' ')
    .replace(/\u2003/g, ' ')
    .replace(/\u2009/g, ' ')
    .replace(/\(第\d+\/\d+页\)/g, '');
  // 清理后验证不含 script 标签残留
  if (result.includes('<script') || result.includes('<SCRIPT')) {
    result = result.replace(/<script[\s\S]*?<\/script>/gi, '');
  }
  return result;
}
