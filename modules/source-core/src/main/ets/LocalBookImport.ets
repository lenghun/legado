
export function extractBookNameFromUri(uri: string): string {
  if (!uri) return '未知';
  const parts = uri.split('/');
  const rawName = parts.length > 0 ? parts[parts.length - 1] : '未知';
  let decoded: string;
  try {
    decoded = decodeURI(rawName);
  } catch (e) {
    decoded = rawName;
  }
  return decoded.replace(/\.txt$/i, '');
}
