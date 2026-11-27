
export function sanitizeChapterHtml(text: string): string {
  if (!text) return '';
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
  if (result.includes('<script') || result.includes('<SCRIPT')) {
    result = result.replace(/<script[\s\S]*?<\/script>/gi, '');
  }
  return result;
}
