/**
 * BridgeProtocol — pure functions for WebView bridge URL parsing.
 * Extracted from BookSourceEngine for testable URL routing + query parsing.
 * The bridge uses URL interception (bridge:// protocol) since javaScriptProxy is unavailable.
 */

const BRIDGE_PREFIX_REQ = 'bridge://req?';
const BRIDGE_PREFIX_RESULT = 'bridge://result?';
const BRIDGE_PREFIX_ERROR = 'bridge://error?';

export type BridgeUrlType = 'ready' | 'req' | 'result' | 'error' | 'unknown';

export interface BridgeUrlInfo {
  type: BridgeUrlType;
  /** The substring after the bridge://xxx? prefix (empty for ready/unknown). */
  query: string;
}

/** Classify a bridge:// URL and extract its query payload. */
export function classifyBridgeUrl(url: string): BridgeUrlInfo {
  if (url.startsWith('bridge://ready')) return { type: 'ready', query: '' };
  if (url.startsWith(BRIDGE_PREFIX_REQ)) return { type: 'req', query: url.substring(BRIDGE_PREFIX_REQ.length) };
  if (url.startsWith(BRIDGE_PREFIX_RESULT)) return { type: 'result', query: url.substring(BRIDGE_PREFIX_RESULT.length) };
  if (url.startsWith(BRIDGE_PREFIX_ERROR)) return { type: 'error', query: url.substring(BRIDGE_PREFIX_ERROR.length) };
  return { type: 'unknown', query: '' };
}

/** Extract the request id from a bridge query string (e.g. "id=123&data=..."). Returns 0 if not found. */
export function parseBridgeId(query: string): number {
  const match = query.match(/(?:^|&)id=(\d+)/);
  return match ? parseInt(match[1], 10) : 0;
}

/** Extract and URI-decode the data payload from a bridge query string. Returns '' if not found. */
export function parseBridgeData(query: string): string {
  const match = query.match(/(?:^|&)data=(.*)$/);
  return match ? decodeURIComponent(match[1]) : '';
}
