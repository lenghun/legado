
export function handleQRScanResult(scanResult: string): string {
  if (!scanResult || scanResult.trim().length === 0) {
    return 'empty';
  }
  return 'import';
}

export function extractUrlFromScanResult(scanResult: string): string {
  const trimmed = scanResult.trim();
  if (trimmed.length === 0) return '';
  return trimmed;
}
