
const BRIDGE_PREFIX_REQ = 'bridge://req?';
const BRIDGE_PREFIX_RESULT = 'bridge://result?';
const BRIDGE_PREFIX_ERROR = 'bridge://error?';

export type BridgeUrlType = 'ready' | 'req' | 'result' | 'error' | 'other';

export interface BridgeUrlInfo {
  type: BridgeUrlType;
    query: string;
}

export function classifyBridgeUrl(url: string): BridgeUrlInfo {
  if (!url) return { type: 'other', query: '' };
  if (url.startsWith('bridge://ready')) return { type: 'ready', query: '' };
  if (url.startsWith(BRIDGE_PREFIX_REQ)) return { type: 'req', query: url.substring(BRIDGE_PREFIX_REQ.length) };
  if (url.startsWith(BRIDGE_PREFIX_RESULT)) return { type: 'result', query: url.substring(BRIDGE_PREFIX_RESULT.length) };
  if (url.startsWith(BRIDGE_PREFIX_ERROR)) return { type: 'error', query: url.substring(BRIDGE_PREFIX_ERROR.length) };
  return { type: 'other', query: '' };
}

export function parseBridgeId(query: string): number {
  const match = query.match(/(?:^|&)id=(\d+)/);
  return match ? parseInt(match[1], 10) : 0;
}

export function parseBridgeData(query: string): string {
  const match = query.match(/(?:^|&)data=(.*)$/);
  return match ? decodeURIComponent(match[1]) : '';
}
