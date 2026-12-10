/**
 * 配置备份纯逻辑（无 UI / ohos 依赖，Node UT 可直接加载）。
 * 备份 = preferences 全量快照（过滤缓存键）+ 书源文件，避免手工维护白名单漏配置。
 */

export const BACKUP_FORMAT_VERSION: number = 1;
export const BACKUP_FILE_PREFIX: string = 'readlisten_backup_';
export const BACKUP_LAST_DATE_KEY: string = 'backup_last_auto_date';
export const BACKUP_AUTO_KEY: string = 'backup_auto_enabled';
export const BACKUP_KEEP_COUNT: number = 7;
export const BACKUP_SOURCE_FILE: string = 'sources.json';
/** 书架与在线语音在 preferences 里的键：备份走全量快照，这里登记用于摘要统计与恢复后刷新。 */
export const BACKUP_BOOKSHELF_KEY: string = 'bookshelf';
export const BACKUP_ONLINE_KEY: string = 'online_tts_config_v1';

/** 缓存与备份自身的元数据键：前者无恢复价值，后者恢复会把"上次备份时间"倒退。 */
const SKIP_PREFIXES: string[] = ['search_cache_', 'switch_source_cache_', 'backup_'];
/** 允许进入备份的应用文件，杜绝导入时写入任意路径。 */
const SAFE_FILE_NAMES: string[] = [BACKUP_SOURCE_FILE];
const MAX_VALUE_CHARS: number = 2 * 1024 * 1024;
const DATE_PATTERN: RegExp = /^\d{8}$/;

export class BackupPayload {
  version: number = BACKUP_FORMAT_VERSION;
  createdAt: string = '';
  appVersion: string = '';
  settings: Record<string, string> = {};
  files: Record<string, string> = {};
}

/** 可安全写入备份的 preferences 键。手工白名单会漏掉将来新增的配置，所以采用排除法。 */
export function isBackupSettingKey(key: string): boolean {
  if (key.length === 0 || key !== key.trim()) return false;
  if (key.includes('..') || key.includes('/') || key.includes('\\')) return false;
  for (let i = 0; i < SKIP_PREFIXES.length; i++) {
    if (key.startsWith(SKIP_PREFIXES[i])) return false;
  }
  return true;
}

export function backupFileName(dateText: string): string {
  if (!DATE_PATTERN.test(dateText)) return '';
  return BACKUP_FILE_PREFIX + dateText + '.json';
}

export function isBackupFileName(name: string): boolean {
  if (!name.startsWith(BACKUP_FILE_PREFIX) || !name.endsWith('.json')) return false;
  return DATE_PATTERN.test(name.substring(BACKUP_FILE_PREFIX.length, name.length - 5));
}

export function backupDateFromName(name: string): string {
  if (!isBackupFileName(name)) return '';
  return name.substring(BACKUP_FILE_PREFIX.length, name.length - 5);
}

/** 同一天只自动备份一次；未来日期视为已备份，防止系统时间回拨导致反复写盘。 */
export function shouldAutoBackup(lastDate: string, today: string): boolean {
  if (!DATE_PATTERN.test(today)) return false;
  if (!DATE_PATTERN.test(lastDate)) return true;
  return lastDate < today;
}

/** 按文件名（即日期）升序返回要删掉的旧备份，保留最近 keep 份。 */
export function pruneBackupNames(names: string[], keep: number): string[] {
  const valid: string[] = [];
  for (let i = 0; i < names.length; i++) {
    if (isBackupFileName(names[i]) && valid.indexOf(names[i]) < 0) valid.push(names[i]);
  }
  valid.sort();
  const limit: number = keep < 0 ? 0 : keep;
  const doomed: string[] = [];
  for (let i = 0; i < valid.length - limit; i++) { doomed.push(valid[i]); }
  return doomed;
}

export function serializeBackup(payload: BackupPayload): string {
  return JSON.stringify(payload);
}

/** 导入文件不可信：版本、结构、键名、值大小都校验，任何异常一律拒绝而不是带病落盘。 */
export function parseBackup(text: string): BackupPayload | null {
  if (text.length === 0) return null;
  let obj: BackupPayload;
  try {
    obj = JSON.parse(text) as BackupPayload;
  } catch (e) {
    return null;
  }
  if (obj === null || typeof obj !== 'object') return null;
  if (obj.version !== BACKUP_FORMAT_VERSION) return null;
  if (obj.settings === null || typeof obj.settings !== 'object' || Array.isArray(obj.settings)) return null;
  if (obj.files === null || typeof obj.files !== 'object' || Array.isArray(obj.files)) return null;

  const safe: BackupPayload = new BackupPayload();
  if (typeof obj.createdAt === 'string') safe.createdAt = obj.createdAt;
  if (typeof obj.appVersion === 'string') safe.appVersion = obj.appVersion;
  const settingKeys: string[] = Object.keys(obj.settings);
  for (let i = 0; i < settingKeys.length; i++) {
    const key: string = settingKeys[i];
    const value: string = obj.settings[key];
    if (!isBackupSettingKey(key) || typeof value !== 'string' || value.length > MAX_VALUE_CHARS) continue;
    safe.settings[key] = value;
  }
  const fileKeys: string[] = Object.keys(obj.files);
  for (let i = 0; i < fileKeys.length; i++) {
    const key: string = fileKeys[i];
    const value: string = obj.files[key];
    if (SAFE_FILE_NAMES.indexOf(key) < 0 || typeof value !== 'string' || value.length > MAX_VALUE_CHARS) continue;
    safe.files[key] = value;
  }
  return safe;
}

/** 书架是 JSON 数组字符串，取长度；解析失败当 0，不影响备份恢复。 */
export function bookshelfCount(payload: BackupPayload): number {
  const raw: string | undefined = payload.settings[BACKUP_BOOKSHELF_KEY];
  if (raw === undefined || raw.length === 0) return 0;
  try {
    const arr: Object = JSON.parse(raw);
    if (Array.isArray(arr)) return arr.length;
    return 0;
  } catch (e) {
    return 0;
  }
}

/** 在线语音是否启用；配置缺失或解析失败当未启用。 */
export function onlineVoiceEnabled(payload: BackupPayload): boolean {
  const raw: string | undefined = payload.settings[BACKUP_ONLINE_KEY];
  if (raw === undefined || raw.length === 0) return false;
  try {
    const obj: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
    return obj['enabled'] === true;
  } catch (e) {
    return false;
  }
}

/** 摘要显式点出书架本数与在线语音状态，让"这两项被备份了"一眼可见。 */
export function backupSummary(payload: BackupPayload): string {
  const base: string = Object.keys(payload.settings).length + ' 项设置 · ' + Object.keys(payload.files).length + ' 个文件';
  return base + ' · 书架 ' + bookshelfCount(payload) + ' 本 · 在线语音' + (onlineVoiceEnabled(payload) ? '已启用' : '未启用');
}
