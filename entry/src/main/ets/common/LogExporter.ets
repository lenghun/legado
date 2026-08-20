import { fileIo, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from './FileLogger';

const TAG = 'LogExporter';
const DOMAIN = 0x9901;

/** 导出结果 */
export interface ExportResult {
  success: boolean;
  message: string;
  filePath: string;
}

/**
 * 根据日期构建导出文件名 — 纯函数，便于 UT。
 * 返回格式: app_YYYYMMDD.log
 */
export function buildExportFileName(date: Date): string {
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const day = String(date.getDate()).padStart(2, '0');
  return `app_${date.getFullYear()}${m}${day}.log`;
}

/**
 * 从完整路径提取文件名 — 纯函数，便于 UT。
 */
export function getLogFileName(fullPath: string): string {
  const idx = fullPath.lastIndexOf('/');
  return idx >= 0 ? fullPath.substring(idx + 1) : fullPath;
}

/**
 * 构建导出结果消息 — 纯函数，便于 UT。
 * success=true 且 path 非空 → "日志已导出到：\n{path}"
 * success=false 且 error 非空 → "日志导出失败：{error}"
 * success=false 且 error 为空 → "暂无日志"
 */
export function formatExportResultMessage(success: boolean, path: string, error: string): string {
  if (success && path.length > 0) {
    return `日志已导出到：\n${path}`;
  }
  if (!success && error.length > 0) {
    return `日志导出失败：${error}`;
  }
  return '暂无日志';
}

/**
 * 检查是否有日志文件可导出 — 调用 FileLogger 获取文件列表。
 */
export function getAvailableLogFiles(): string[] {
  return FileLogger.getInstance().getLogFiles();
}

/**
 * LogExporter — 将应用沙盒内的日志文件导出到用户可访问目录。
 * 使用系统 DocumentViewPicker.save() 让用户选择保存位置（如 Downloads）。
 */
export class LogExporter {
  /**
   * 导出最新日志文件到用户选择的目录。
   * ctx 必须是 UIAbilityContext（SettingsView 中 getContext(this) as common.UIAbilityContext）。
   */
  static async exportLog(ctx: common.UIAbilityContext): Promise<ExportResult> {
    // 1. 刷新日志缓冲区，确保最新日志已写入文件
    FileLogger.getInstance().flushNow();

    // 2. 检查是否有日志文件
    const logFiles = getAvailableLogFiles();
    if (logFiles.length === 0) {
      return { success: false, message: '暂无日志', filePath: '' };
    }

    const srcPath = logFiles[0];
    const fileName = getLogFileName(srcPath);

    try {
      // 3. 使用系统 DocumentViewPicker 让用户选择保存位置
      const saveOptions = new picker.DocumentSaveOptions();
      saveOptions.newFileNames = [fileName];
      saveOptions.fileSuffixChoices = ['.log'];
      const documentPicker = new picker.DocumentViewPicker(ctx);
      const uris: string[] = await documentPicker.save(saveOptions);
      if (uris.length === 0) {
        // 用户取消了保存
        return { success: false, message: '用户取消了导出', filePath: '' };
      }

      // 4. 将日志文件内容复制到目标 URI
      const destUri = uris[0];
      fileIo.copyFileSync(srcPath, destUri);

      hilog.info(DOMAIN, TAG, 'exportLog success: %s → %s', srcPath, destUri);
      return { success: true, message: formatExportResultMessage(true, destUri, ''), filePath: destUri };
    } catch (e) {
      const errMsg = (e as Error).message;
      hilog.error(DOMAIN, TAG, 'exportLog failed: %s', errMsg);
      return { success: false, message: formatExportResultMessage(false, '', errMsg), filePath: '' };
    }
  }
}
