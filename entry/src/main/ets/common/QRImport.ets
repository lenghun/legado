/**
 * QRImport — 二维码导入入口纯函数（提取自 SourceView.ets）。
 *
 * scanBarcode.startScanForResult 是系统 SDK 调用，无法在 UT 中直接测试。
 * 提取二维码扫描结果处理逻辑为纯函数，mock 测试入口逻辑。
 */

/**
 * 处理二维码扫描结果，返回应执行的操作。
 * @param scanResult 扫描结果文本
 * @returns 'import' 表示应执行导入, 'empty' 表示结果为空
 */
export function handleQRScanResult(scanResult: string): string {
  if (!scanResult || scanResult.trim().length === 0) {
    return 'empty';
  }
  return 'import';
}

/**
 * 从扫描结果中提取 URL（去除可能的包装文本）。
 * @param scanResult 扫描结果文本
 * @returns 提取的 URL
 */
export function extractUrlFromScanResult(scanResult: string): string {
  const trimmed = scanResult.trim();
  if (trimmed.length === 0) return '';
  return trimmed;
}
