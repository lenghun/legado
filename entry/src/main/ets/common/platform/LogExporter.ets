import { fileIo, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger, formatLogSize } from '@audiobook/shared-infra';

const TAG = 'LogExporter';
const DOMAIN = 0x9901;

export const EXPORT_LINE_LIMIT = 500;

export interface ExportResult {
  success: boolean;
  message: string;
  filePath: string;
}

/** 日志占用摘要（设置页副标题）：文案在中间层拼好，UI 只做展示 */
export interface LogUsage {
  fileCount: number;
  totalBytes: number;
  sizeText: string;
  /** 有文件才允许清空；空目录时按钮置灰 */
  hasFiles: boolean;
  subtitle: string;
}

/** 清空结果：删了几个、释放多少（清空前先量，删完就量不到了） */
export interface ClearLogResult {
  deleted: number;
  freedText: string;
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

/** 副标题与置灰判定（纯函数，供 UT 钉住文案口径） */
export function buildLogUsage(fileCount: number, totalBytes: number): LogUsage {
  const sizeText = formatLogSize(totalBytes);
  return {
    fileCount: fileCount,
    totalBytes: totalBytes,
    sizeText: sizeText,
    hasFiles: fileCount > 0,
    subtitle: fileCount > 0 ? `${fileCount} 个文件 · ${sizeText}` : '暂无日志文件',
  };
}

/** 清空前的确认文案：说清删什么、不删什么 */
export function buildClearLogMessage(fileCount: number, sizeText: string): string {
  return `• 将删除 ${fileCount} 个日志文件（${sizeText}）\n• 清空后从新文件重新记录\n• 已导出到下载目录的日志不受影响`;
}

export function buildClearLogDoneMessage(deleted: number, freedText: string): string {
  if (deleted <= 0) { return '没有可清空的日志文件'; }
  return `已清空 ${deleted} 个日志文件（${freedText}）`;
}

export function getLogUsage(): LogUsage {
  const stats = FileLogger.getInstance().getLogStats();
  return buildLogUsage(stats.fileCount, stats.totalBytes);
}

/** 清空全部日志（含滚动副本与待写队列）；先量后删，否则释放量永远是 0 */
export function clearAllLogs(): ClearLogResult {
  const logger = FileLogger.getInstance();
  const before = logger.getLogStats();
  const deleted = logger.clearLogs();
  hilog.info(DOMAIN, TAG, 'clearAllLogs deleted=%d freed=%s', deleted, formatLogSize(before.totalBytes));
  return { deleted: deleted, freedText: formatLogSize(before.totalBytes) };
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
