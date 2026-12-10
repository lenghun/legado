import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { shouldRotateLog, isLogFileName } from './MaintenanceFlow';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { TimerRegistry } from './TimerRegistry';

const TAG = 'FileLogger';
const DOMAIN = 0x9905;
const EVT_TAG = 'EVT';

/** 日志占用统计（设置页「清空日志」的副标题与确认文案共用） */
export interface LogStats {
  fileCount: number;
  totalBytes: number;
}

/**
 * [ST] 状态变迁行拼接（纯函数，供UT直接测试）。设计: docs/design/播放状态机与事件溯源日志设计.md §4.1
 * 格式: [ST] <HH:MM:SS.mmm> | <FROM>→<TO> | src=<USER|SYSTEM|LIFECYCLE> cause=<原因码> | <上下文快照>
 */
export function formatStLine(time: string, from: string, to: string, src: string, cause: string, ctx: string): string {
  return `[ST] ${time} | ${from}→${to} | src=${src} cause=${cause} | ${ctx}`;
}

/**
 * [EV] 非变迁事件行拼接（纯函数，供UT直接测试）。设计 §4.2
 * 格式: [EV] <HH:MM:SS.mmm> | <事件名> | <一句话上下文>
 */
export function formatEvLine(time: string, eventName: string, ctx: string): string {
  return `[EV] ${time} | ${eventName} | ${ctx}`;
}

/**
 * 上下文快照拼接（纯函数，供UT直接测试）。设计 §4.1
 * 固定字段: chunk=<n>/<total> fg=<0|1> bgTask=<OK|NONE|PENDING> focus=<none|duck|loss> rss=<MB>
 */
export function snapshotCtx(chunk: number, total: number, fg: boolean, bgTask: string, focus: string, rssMB: number): string {
  return `chunk=${chunk}/${total} fg=${fg ? 1 : 0} bgTask=${bgTask} focus=${focus} rss=${rssMB}`;
}

export class FileLogger {
  private static instance: FileLogger | null = null;
  private filesDir: string = '';
  private currentDate: string = '';
  private logQueue: string[] = [];
  private timers: TimerRegistry = new TimerRegistry();
  private static readonly PERIODIC_FLUSH_MS: number = 5000;
  // critical 行只做短防抖而非逐行同步落盘：朗读时 ST/EV/心跳/巡检会连发多行，
  // 50ms 既能把一批行并成一次 writeSync，崩溃最坏也只丢这 50ms 内的行。
  private static readonly CRITICAL_FLUSH_MS: number = 50;
  // 2026-11-02 存储审计：实测单日日志 6.7MB、三天 11.8MB 且无上限（只按"文件个数≤3"清）。
  // 加单文件上限 + 滚动（app_xxx.log → .1 → .2），把磁盘占用钉死在 3 天 × (8MB + 16MB) 以内。
  private static readonly MAX_LOG_BYTES: number = 8 * 1024 * 1024;
  private static readonly MAX_ROTATIONS: number = 2;

  private constructor() {}

  static getInstance(): FileLogger {
    if (!FileLogger.instance) { FileLogger.instance = new FileLogger(); }
    return FileLogger.instance;
  }

  /** 供需要落临时文件的模块复用同一目录（如在线 TTS 的音频暂存）。 */
  getFilesDirValue(): string { return this.filesDir; }

  init(filesDir: string): void {
    this.filesDir = filesDir;
    hilog.info(DOMAIN, TAG, '[init] filesDir=%s', filesDir);
    this.cleanOldLogs();
    this.startPeriodicFlush();
  }

    private startPeriodicFlush(): void {
    if (this.timers.has('periodic')) { return; }
    this.timers.every('periodic', FileLogger.PERIODIC_FLUSH_MS, (): void => { this.flush(); });
    hilog.info(DOMAIN, TAG, '[startPeriodicFlush] interval=%dms', FileLogger.PERIODIC_FLUSH_MS);
  }

  private stopPeriodicFlush(): void {
    this.timers.cancel('periodic');
  }

  log(tag: string, message: string): void {
    if (!this.filesDir) return;
    const now = new Date();
    const dateStr = this.formatDate(now);
    const timeStr = this.formatTime(now);
    const line = `${timeStr} ${tag}: ${message}\n`;
    if (dateStr !== this.currentDate) { this.flush(); this.currentDate = dateStr; }
    this.logQueue.push(line);
    this.scheduleFlush();
  }

    logCritical(tag: string, message: string): void {
    if (!this.filesDir) return;
    const now = new Date();
    const dateStr = this.formatDate(now);
    const timeStr = this.formatTime(now);
    const line = `${timeStr} ${tag}: ${message}\n`;
    if (dateStr !== this.currentDate) { this.flush(); this.currentDate = dateStr; }
    this.logQueue.push(line);
    // 改走 50ms 短防抖：仍走 critical 通道，但不逐行做同步四连IO（主线程毛刺源）；
    // 需要"立即落盘"的崩溃取证路径统一调 flushNow()，语义由它保证。
    this.scheduleCriticalFlush();
  }

  /**
   * 结构化事件日志（v2.2.9 播放状态机事件溯源，设计 §4.3）。
   * - type='ST': 状态变迁行。from=旧态 to=新态，src/cause 必填（src为空强制UNKNOWN——设计§3来源强制）。
   * - type='EV': 事件行。事件名放 from 参数位（设计示例 logEvent('EV','interruptHint_DUCK','',...)），to/src/cause忽略。
   * 双通道落盘: FileLogger.logCritical（文件）+ hilog（沿用现有纪律）。字段拼接走纯函数，格式变更只改一处。
   */
  logEvent(type: string, from: string, to: string, src: string, cause: string, ctx: string): void {
    const timeStr = this.formatTime(new Date());
    let line = '';
    if (type === 'ST') {
      const safeSrc = src === '' ? 'UNKNOWN' : src;
      if (src === '') {
        hilog.error(DOMAIN, TAG, 'logEvent ST with empty src — forced UNKNOWN (cause=%s)', cause);
      }
      line = formatStLine(timeStr, from, to, safeSrc, cause, ctx);
    } else {
      line = formatEvLine(timeStr, from, ctx);
    }
    this.logCritical(EVT_TAG, line);
    hilog.info(DOMAIN, TAG, '%s', line);
  }

  private scheduleFlush(): void {
    if (this.timers.has('flush')) { return; }
    this.timers.after('flush', 1000, (): void => { this.flush(); });
  }

  private scheduleCriticalFlush(): void {
    if (this.timers.has('critical')) { return; }
    this.timers.after('critical', FileLogger.CRITICAL_FLUSH_MS, (): void => { this.flush(); });
  }

  private cancelCriticalFlush(): void {
    this.timers.cancel('critical');
  }

  private flush(): void {
    // 一次落盘会清空整条队列，此时挂着的短防抖已无事可做——顺手取消，避免遗留空转定时器
    // （flushNow 已先显式取消，这里兜住周期 flush 等其它入口）。
    this.cancelCriticalFlush();
    if (this.logQueue.length === 0 || !this.filesDir) return;
    if (!/^\d{8}$/.test(this.currentDate)) return;
    const queue = this.logQueue;
    this.logQueue = [];
    try {
      const filePath = `${this.filesDir}/app_${this.currentDate}.log`;
      this.rotateIfNeeded(filePath);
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

  /**
   * 单文件超过上限就滚动：app_YYYYMMDD.log → .1 → .2（最旧的删掉）。
   * 只在 flush 前检查一次，避免每行都 stat；8MB 一天顶多滚几次。
   */
  private rotateIfNeeded(filePath: string): void {
    try {
      if (!fileIo.accessSync(filePath)) return;
      const st = fileIo.statSync(filePath);
      if (!shouldRotateLog(st.size, FileLogger.MAX_LOG_BYTES)) return;
      for (let i = FileLogger.MAX_ROTATIONS; i >= 1; i--) {
        const dst = `${filePath}.${i}`;
        const src = i === 1 ? filePath : `${filePath}.${i - 1}`;
        if (i === FileLogger.MAX_ROTATIONS && fileIo.accessSync(dst)) {
          fileIo.unlinkSync(dst);
        }
        if (fileIo.accessSync(src)) {
          fileIo.renameSync(src, dst);
        }
      }
      hilog.info(DOMAIN, TAG, 'log rotated: %s (was %d bytes)', filePath, st.size);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'rotateIfNeeded failed: %s', (e as Error).message);
    }
  }

  /**
   * 崩溃取证专用：必须同步落盘，不能等短防抖。
   * 先取消待触发的 critical 定时器，再全量 flush——保证调用时队列里所有行
   * （含刚 logCritical 的）一次 writeSync 落盘。
   */
  flushNow(): void {
    this.cancelCriticalFlush();
    this.flush();
  }

    shutdown(): void {
    this.stopPeriodicFlush();
    this.timers.cancel('flush');
    this.cancelCriticalFlush();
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

  /**
   * 只读最新日志文件的尾部（默认 256KB）。
   * 导出/取证不应该把整个 8MB 文件读进堆（原实现 readTextSync 全量读，导出瞬时 40~60MB）。
   * 尾部起点可能切断多字节字符 —— 丢掉第一个换行之前的内容即可对齐行边界。
   */
  readTail(maxBytes: number = 256 * 1024): string {
    const files = this.getLogFiles();
    if (files.length === 0) return '';
    try {
      const path = files[0];
      const st = fileIo.statSync(path);
      const size = Number(st.size);
      if (size <= maxBytes) { return fileIo.readTextSync(path); }
      const f = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      try {
        const buf = new ArrayBuffer(maxBytes);
        fileIo.readSync(f.fd, buf, { offset: size - maxBytes });
        const text = util.TextDecoder.create('utf-8').decodeWithStream(new Uint8Array(buf));
        const nl = text.indexOf(String.fromCharCode(10));
        return nl >= 0 ? text.substring(nl + 1) : text;
      } finally {
        try { fileIo.closeSync(f); } catch (e) { hilog.error(DOMAIN, TAG, 'readTail close failed: %s', (e as Error).message); }
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'readTail failed: %s', (e as Error).message);
      return '';
    }
  }

  cleanOldLogs(): void {
    const files = this.getLogFiles();
    if (files.length <= 3) return;
    for (let i = 3; i < files.length; i++) {
      // 连滚动文件一起删，否则老的 .1/.2 会变成无人回收的孤儿文件
      const doomed: string[] = [files[i]];
      for (let r = 1; r <= FileLogger.MAX_ROTATIONS; r++) { doomed.push(`${files[i]}.${r}`); }
      for (let j = 0; j < doomed.length; j++) {
        try {
          if (fileIo.accessSync(doomed[j])) { fileIo.unlinkSync(doomed[j]); }
        } catch (e) {
          hilog.warn(DOMAIN, TAG, 'cleanOldLogs unlink failed: %s', (e as Error).message);
        }
      }
    }
  }

  /** 日志占用（含滚动副本 app_xxx.log.1/.2），供设置页显示与清空前提示 */
  getLogStats(): LogStats {
    if (!this.filesDir) { return { fileCount: 0, totalBytes: 0 }; }
    let count = 0;
    let bytes = 0;
    try {
      const names = fileIo.listFileSync(this.filesDir);
      for (let i = 0; i < names.length; i++) {
        const name = names[i];
        if (!isLogFileName(name)) { continue; }
        try {
          bytes += Number(fileIo.statSync(`${this.filesDir}/${name}`).size);
          count++;
        } catch (e) {
          hilog.warn(DOMAIN, TAG, 'getLogStats stat failed: %s', (e as Error).message);
        }
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getLogStats list failed: %s', (e as Error).message);
      return { fileCount: 0, totalBytes: 0 };
    }
    return { fileCount: count, totalBytes: bytes };
  }

  /**
   * 清空全部日志（含滚动副本），返回删掉的文件数。
   * 待写队列必须一起丢：只删文件的话，1 秒防抖内攒下的行会被原样写回新文件，
   * 用户看起来就是「清了但内容还在」。
   */
  clearLogs(): number {
    this.timers.cancel('flush');
    this.cancelCriticalFlush();
    this.logQueue = [];
    if (!this.filesDir) { return 0; }
    let names: string[] = [];
    try {
      names = fileIo.listFileSync(this.filesDir);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'clearLogs list failed: %s', (e as Error).message);
      return 0;
    }
    let deleted = 0;
    for (let i = 0; i < names.length; i++) {
      const name = names[i];
      // 同目录还有在线 TTS 的音频暂存，按「app_ 前缀 + .log」认，别按扩展名乱删
      if (!isLogFileName(name)) { continue; }
      try {
        fileIo.unlinkSync(`${this.filesDir}/${name}`);
        deleted++;
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'clearLogs unlink failed: %s', (e as Error).message);
      }
    }
    hilog.info(DOMAIN, TAG, '[clearLogs] deleted=%d files', deleted);
    return deleted;
  }
}
