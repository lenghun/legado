import { hilog } from '@kit.PerformanceAnalysisKit';

/**
 * UnifiedLogger — 统一日志框架
 * 发布前：所有级别全开（包括 DEBUG）
 * 发布后：关闭 DEBUG，保留 INFO/WARN/ERROR
 *
 * 格式：A0990X/Tag: [模块.函数] 消息 key1=val1 key2=val2
 */

type LogTag = string;
type Domain = number;

export class Logger {
  private domain: Domain;
  private tag: LogTag;
  private module: string;
  static debugEnabled: boolean = true; // 发布前全开

  constructor(domain: Domain, tag: LogTag, module: string) {
    this.domain = domain;
    this.tag = tag;
    this.module = module;
  }

  debug(func: string, msg: string, ...args: string[]): void {
    if (!Logger.debugEnabled) return;
    hilog.debug(this.domain, this.tag, '[%s.%s] %s %s', this.module, func, msg, args.join(' '));
  }

  info(func: string, msg: string, ...args: string[]): void {
    hilog.info(this.domain, this.tag, '[%s.%s] %s %s', this.module, func, msg, args.join(' '));
  }

  warn(func: string, msg: string, ...args: string[]): void {
    hilog.warn(this.domain, this.tag, '[%s.%s] %s %s', this.module, func, msg, args.join(' '));
  }

  error(func: string, msg: string, ...args: string[]): void {
    hilog.error(this.domain, this.tag, '[%s.%s] %s %s', this.module, func, msg, args.join(' '));
  }

  /** 便捷方法：带 key=value 格式 */
  kv(func: string, msg: string, pairs: Record<string, string>): void {
    const kvStr = Object.keys(pairs).map((k: string) => `${k}=${pairs[k]}`).join(' ');
    if (Logger.debugEnabled) {
      hilog.info(this.domain, this.tag, '[%s.%s] %s %s', this.module, func, msg, kvStr);
    }
  }
}

// 模块实例
export const logEntry = new Logger(0x9900, 'EntryAbility', 'Entry');
export const logReader = new Logger(0x9901, 'ReaderPage', 'Reader');
export const logMain = new Logger(0x9901, 'MainPage', 'Main');
export const logShelf = new Logger(0x9901, 'BookshelfView', 'Shelf');
export const logSource = new Logger(0x9901, 'SourceView', 'Source');
export const logSettings = new Logger(0x9901, 'SettingsView', 'Settings');
export const logChapter = new Logger(0x9901, 'ChapterListPage', 'Chapter');
export const logStorage = new Logger(0x9901, 'Storage', 'Storage');
export const logBookshelf = new Logger(0x9901, 'BookshelfManager', 'Bookshelf');
export const logCache = new Logger(0x9901, 'ContentCache', 'Cache');
export const logLocal = new Logger(0x9901, 'LocalBookManager', 'Local');
export const logTTS = new Logger(0x9902, 'TTSManager', 'TTS');
export const logAVSession = new Logger(0x9902, 'AVSessionManager', 'AVSession');
export const logEngine = new Logger(0x9903, 'BookSourceEngine', 'Engine');
export const logSrcMgr = new Logger(0x9903, 'BookSourceManager', 'SrcMgr');
