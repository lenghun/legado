import { fileIo, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from '@audiobook/shared-infra';

const TAG = 'LogExporter';
const DOMAIN = 0x9901;

export const EXPORT_LINE_LIMIT = 500;

export interface ExportResult {
  success: boolean;
  message: string;
  filePath: string;
}

export function truncateToLatestLines(content: string, maxLines: number): string {
  if (content.length === 0) return '';
  const lines = content.split('\n');
  let end = lines.length;
  while (end > 0 && lines[end - 1].length === 0) { end--; }
  if (end === 0) return '';
  const effectiveLines: string[] = [];
  const startIdx = end > maxLines ? end - maxLines : 0;
  for (let i = startIdx; i < end; i++) { effectiveLines.push(lines[i]); }
  return effectiveLines.join('\n');
}

export function buildExportFileName(date: Date): string {
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const day = String(date.getDate()).padStart(2, '0');
  return `app_${date.getFullYear()}${m}${day}.log`;
}

export function getLogFileName(fullPath: string): string {
  const idx = fullPath.lastIndexOf('/');
  return idx >= 0 ? fullPath.substring(idx + 1) : fullPath;
}

export function formatExportResultMessage(success: boolean, path: string, error: string): string {
  if (success && path.length > 0) {
    return `日志已导出到：\n${path}`;
  }
  if (!success && error.length > 0) {
    return `日志导出失败：${error}`;
  }
  return '暂无日志';
}

export function getAvailableLogFiles(): string[] {
  return FileLogger.getInstance().getLogFiles();
}

export class LogExporter {
    static async exportLog(ctx: common.UIAbilityContext): Promise<ExportResult> {
    FileLogger.getInstance().flushNow();
    // 2026-11-05：只读尾部 256KB（约 1~2 万行），导出 500 行的场景不必把 8MB 全量读进堆
    const fullContent = FileLogger.getInstance().readTail();
    const exportContent = truncateToLatestLines(fullContent, EXPORT_LINE_LIMIT);
    if (exportContent.length === 0) {
      return { success: false, message: '暂无日志', filePath: '' };
    }

    const fileName = buildExportFileName(new Date());

    try {
      const saveOptions = new picker.DocumentSaveOptions();
      saveOptions.newFileNames = [fileName];
      saveOptions.fileSuffixChoices = ['.log'];
      const documentPicker = new picker.DocumentViewPicker(ctx);
      const uris: string[] = await documentPicker.save(saveOptions);
      if (uris.length === 0) {
        return { success: false, message: '用户取消了导出', filePath: '' };
      }
      const destUri = uris[0];
      const destFile = fileIo.openSync(destUri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(destFile.fd, exportContent);
      } finally {
        try { fileIo.closeSync(destFile); } catch (e) {}
      }

      const lineCount = exportContent.split('\n').length;
      hilog.info(DOMAIN, TAG, 'exportLog success: %d lines → %s', lineCount, destUri);
      return { success: true, message: formatExportResultMessage(true, destUri, ''), filePath: destUri };
    } catch (e) {
      const errMsg = (e as Error).message;
      hilog.error(DOMAIN, TAG, 'exportLog failed: %s', errMsg);
      return { success: false, message: formatExportResultMessage(false, '', errMsg), filePath: '' };
    }
  }
}
