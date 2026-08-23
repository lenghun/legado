import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'FileLogger';
const DOMAIN = 0x9905;

/** 应用内文件日志 — 不依赖 USB 连接，关键日志写入文件，后续可读取。 */
export class FileLogger {
  private static instance: FileLogger | null = null;
  private filesDir: string = '';
  private currentDate: string = '';
  private logQueue: string[] = [];
  private flushTimerId: number = -1;
  private periodicFlushTimerId: number = -1;
  private static readonly PERIODIC_FLUSH_MS: number = 5000;

  private constructor() {}

  static getInstance(): FileLogger {
    if (!FileLogger.instance) { FileLogger.instance = new FileLogger(); }
    return FileLogger.instance;
  }

  init(filesDir: string): void {
    this.filesDir = filesDir;
    hilog.info(DOMAIN, TAG, '[init] filesDir=%s', filesDir);
    this.cleanOldLogs();
    this.startPeriodicFlush();
  }

  /** 启动定时flush（每5秒），确保即使进程被kill，最多丢失5秒日志 */
  private startPeriodicFlush(): void {
    if (this.periodicFlushTimerId !== -1) return;
    this.periodicFlushTimerId = setInterval(() => {
      this.flush();
    }, FileLogger.PERIODIC_FLUSH_MS) as number;
    hilog.info(DOMAIN, TAG, '[startPeriodicFlush] interval=%dms', FileLogger.PERIODIC_FLUSH_MS);
  }

  private stopPeriodicFlush(): void {
    if (this.periodicFlushTimerId !== -1) {
      clearInterval(this.periodicFlushTimerId);
      this.periodicFlushTimerId = -1;
    }
  }

  log(tag: string, message: string): void {
    if (!this.filesDir) return;
    const now = new Date();
    const dateStr = this.formatDate(now);
    const timeStr = this.formatTime(now);
    const line = `${timeStr} ${tag}: ${message}\n`;
    if (dateStr !== this.currentDate) { this.currentDate = dateStr; this.flush(); }
    this.logQueue.push(line);
    this.scheduleFlush();
  }

  /** 关键日志（TTS状态变化、AVSession状态、错误）立即flush到文件，防止OOM kill前丢失 */
  logCritical(tag: string, message: string): void {
    if (!this.filesDir) return;
    const now = new Date();
    const dateStr = this.formatDate(now);
    const timeStr = this.formatTime(now);
    const line = `${timeStr} ${tag}: ${message}\n`;
    if (dateStr !== this.currentDate) { this.currentDate = dateStr; }
    this.logQueue.push(line);
    this.flush();  // 立即flush，不等待1秒延迟
  }

  private scheduleFlush(): void {
    if (this.flushTimerId !== -1) return;
    this.flushTimerId = setTimeout(() => { this.flushTimerId = -1; this.flush(); }, 1000) as number;
  }

  private flush(): void {
    if (this.logQueue.length === 0 || !this.filesDir) return;
    if (!/^\d{8}$/.test(this.currentDate)) return;
    const queue = this.logQueue;
    this.logQueue = [];
    try {
      const filePath = `${this.filesDir}/app_${this.currentDate}.log`;
      const content = queue.join('');
      let file: fileIo.File | null = null;
      try {
        if (!fileIo.accessSync(filePath)) {
          file = fileIo.openSync(filePath, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.APPEND);
        } else {
          file = fileIo.openSync(filePath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.APPEND);
        }
        fileIo.writeSync(file.fd, content);
      } finally {
        if (file) { try { fileIo.closeSync(file); } catch (e) {} }
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'flush failed: %s', (e as Error).message);
    }
  }

  flushNow(): void { this.flush(); }

  /** 关闭FileLogger：停止定时器，flush剩余日志。在app退出或组件销毁时调用 */
  shutdown(): void {
    this.stopPeriodicFlush();
    if (this.flushTimerId !== -1) { clearTimeout(this.flushTimerId); this.flushTimerId = -1; }
    this.flush();
    hilog.info(DOMAIN, TAG, '[shutdown] flushed all logs');
  }

  private formatDate(d: Date): string {
    const m = String(d.getMonth() + 1).padStart(2, '0');
    const day = String(d.getDate()).padStart(2, '0');
    return `${d.getFullYear()}${m}${day}`;
  }

  private formatTime(d: Date): string {
    const h = String(d.getHours()).padStart(2, '0');
    const m = String(d.getMinutes()).padStart(2, '0');
    const s = String(d.getSeconds()).padStart(2, '0');
    const ms = String(d.getMilliseconds()).padStart(3, '0');
    return `${h}:${m}:${s}.${ms}`;
  }

  getLogFiles(): string[] {
    if (!this.filesDir) return [];
    try {
      const files = fileIo.listFileSync(this.filesDir);
      const logs: string[] = [];
      for (let i = 0; i < files.length; i++) {
        if (files[i].startsWith('app_') && files[i].endsWith('.log')) {
          logs.push(`${this.filesDir}/${files[i]}`);
        }
      }
      logs.sort().reverse();
      return logs;
    } catch (e) { return []; }
  }

  readLatestLog(maxLines: number = 200): string {
    const files = this.getLogFiles();
    if (files.length === 0) return 'No log files found.';
    try {
      const content = fileIo.readTextSync(files[0]);
      const lines = content.split('\n');
      const start = lines.length > maxLines ? lines.length - maxLines : 0;
      const result: string[] = [];
      for (let i = start; i < lines.length; i++) { result.push(lines[i]); }
      return result.join('\n');
    } catch (e) { return 'Read failed: ' + (e as Error).message; }
  }

  /**
   * 读取最新日志文件的完整内容（用于导出时截取最新部分）。
   * 返回最新日志文件的全部文本内容；无文件时返回空字符串。
   */
  getLatestLogContent(): string {
    const files = this.getLogFiles();
    if (files.length === 0) return '';
    try {
      return fileIo.readTextSync(files[0]);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getLatestLogContent failed: %s', (e as Error).message);
      return '';
    }
  }

  cleanOldLogs(): void {
    const files = this.getLogFiles();
    if (files.length <= 3) return;
    for (let i = 3; i < files.length; i++) {
      try { fileIo.unlinkSync(files[i]); } catch (e) {}
    }
  }
}
