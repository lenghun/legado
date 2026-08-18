/**
 * LocalBookImport — pure helper for local file import name extraction.
 * Extracted from BookshelfView.pickLocalFile so the URL-decode logic
 * is testable without UI coupling.
 *
 * BUG-006 fix: HarmonyOS document picker returns URIs where the filename
 * segment is percent-encoded (e.g. %E8%AE%B0%E5%BD%95 for "记录").
 * The old code split on '/' and used the last segment directly — showing
 * %XX sequences instead of Chinese characters on the bookshelf.
 */

/** Extract and URI-decode the filename from a picker URI, then strip the .txt extension. */
export function extractBookNameFromUri(uri: string): string {
  if (!uri) return '未知';
  const parts = uri.split('/');
  const rawName = parts.length > 0 ? parts[parts.length - 1] : '未知';
  // Picker URIs encode the filename segment — decode it so Chinese
  // characters show correctly instead of %XX sequences.
  let decoded: string;
  try {
    decoded = decodeURI(rawName);
  } catch (e) {
    // Malformed percent sequence — fall back to raw name.
    decoded = rawName;
  }
  return decoded.replace(/\.txt$/i, '');
}
