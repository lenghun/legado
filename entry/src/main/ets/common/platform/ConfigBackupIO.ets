/**
 * 配置备份的文件 IO 与恢复编排。纯逻辑在 shared-infra/ConfigBackup.ets。
 * 自动备份每天首次启动执行一次，本地滚动保留 7 份；导出/导入走系统文件选择器。
 */
import { fileIo, picker, fileUri } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { util } from '@kit.ArkTS';
import { Storage } from '@audiobook/shared-infra';
import {
  BackupPayload, BACKUP_AUTO_KEY, BACKUP_KEEP_COUNT, BACKUP_LAST_DATE_KEY,
  BACKUP_SOURCE_FILE, BACKUP_ONLINE_KEY, BACKUP_FILE_PREFIX, backupDateFromName, backupFileName,
  isBackupFileName, isBackupSettingKey, parseBackup, pruneBackupNames,
  serializeBackup, shouldAutoBackup, THEME_DARK, THEME_KEY_BG, THEME_KEY_PRESET, THEME_KEY_TEXT,
} from '@audiobook/shared-infra';
import { APP_VERSION } from '../ui/StyleSpec';
import { publishTheme } from '../ui/ThemeSetting';
import { getUserRuleCount } from '../reader/TextPurifySetting';
import { BookSourceManager } from '../source/BookSourceManager';
import { BookshelfManager } from '../bookshelf/BookshelfManager';
import { TTSManager } from '@audiobook/playback-adapter';
import { deserializeOnlineConfig } from '@audiobook/playback-core';

const TAG = 'ConfigBackupIO';
const DOMAIN = 0x9901;

export interface BackupInfo {
  name: string;
  date: string;
  sizeText: string;
}

export interface BackupActionResult {
  success: boolean;
  message: string;
  name: string;
}

export interface ImportResult {
  success: boolean;
  message: string;
  payload: BackupPayload | null;
}

function todayText(now: Date): string {
  const m: string = String(now.getMonth() + 1).padStart(2, '0');
  const d: string = String(now.getDate()).padStart(2, '0');
  return String(now.getFullYear()) + m + d;
}

function readableSize(bytes: number): string {
  if (bytes < 1024) return bytes + ' B';
  if (bytes < 1024 * 1024) return (bytes / 1024).toFixed(1) + ' KB';
  return (bytes / 1024 / 1024).toFixed(1) + ' MB';
}

/** picker 返回 file://docs/...，部分设备 openSync(uri) 不认，失败再转真实路径。 */
function readUriText(uri: string): string {
  let target: string = uri;
  let file: fileIo.File | null = null;
  try {
    try {
      file = fileIo.openSync(target, fileIo.OpenMode.READ_ONLY);
    } catch (e) {
      target = new fileUri.FileUri(uri).path;
      file = fileIo.openSync(target, fileIo.OpenMode.READ_ONLY);
    }
    const stat = fileIo.statSync(file.fd);
    if (stat.size > 8 * 1024 * 1024) return '';
    const buf = new ArrayBuffer(stat.size);
    const readLen = fileIo.readSync(file.fd, buf);
    return new util.TextDecoder('utf-8').decodeToString(new Uint8Array(buf.slice(0, readLen)));
  } catch (e) {
    hilog.error(DOMAIN, TAG, 'readUriText failed: %s', (e as Error).message);
    return '';
  } finally {
    if (file) { try { fileIo.closeSync(file); } catch (e) { hilog.error(DOMAIN, TAG, 'close failed: %s', (e as Error).message); } }
  }
}

export function listBackups(ctx: common.UIAbilityContext): BackupInfo[] {
  const out: BackupInfo[] = [];
  try {
    const names: string[] = fileIo.listFileSync(ctx.filesDir);
    for (let i = 0; i < names.length; i++) {
      if (!isBackupFileName(names[i])) continue;
      const size: number = fileIo.statSync(ctx.filesDir + '/' + names[i]).size;
      const info: BackupInfo = { name: names[i], date: backupDateFromName(names[i]), sizeText: readableSize(size) };
      out.push(info);
    }
  } catch (e) {
    hilog.error(DOMAIN, TAG, 'listBackups failed: %s', (e as Error).message);
  }
  out.sort((a: BackupInfo, b: BackupInfo) => a.date < b.date ? 1 : (a.date > b.date ? -1 : 0));
  return out;
}

/** 按配置写入一份本地备份，并滚动清理旧备份。 */
export async function backupNow(ctx: common.UIAbilityContext, name: string): Promise<BackupActionResult> {
  const payload: BackupPayload = await buildPayload();
  if (name.length === 0) return { success: false, message: '备份文件名无效', name: '' };
  Storage.getInstance().putFile(name, serializeBackup(payload));
  if (Storage.getInstance().getFile(name, '').length === 0) {
    return { success: false, message: '备份写入失败', name: '' };
  }
  hilog.info(DOMAIN, TAG, 'backup saved: %s', name);
  return { success: true, message: '已备份：' + name, name: name };
}

async function buildPayload(): Promise<BackupPayload> {
  const payload: BackupPayload = new BackupPayload();
  const all: Record<string, string> = await Storage.getInstance().snapshot();
  const keys: string[] = Object.keys(all);
  for (let i = 0; i < keys.length; i++) {
    if (isBackupSettingKey(keys[i])) payload.settings[keys[i]] = all[keys[i]];
  }
  payload.files[BACKUP_SOURCE_FILE] = Storage.getInstance().getFile(BACKUP_SOURCE_FILE, '[]');
  payload.createdAt = new Date().toISOString();
  payload.appVersion = APP_VERSION;
  return payload;
}

/** 每天首次启动调用；关闭自动备份或当天已备份时静默跳过。 */
export async function autoBackupIfNeeded(ctx: common.UIAbilityContext): Promise<BackupActionResult> {
  if (Storage.getInstance().get(BACKUP_AUTO_KEY, '1') === '0') {
    return { success: false, message: '自动备份已关闭', name: '' };
  }
  const today: string = todayText(new Date());
  const last: string = Storage.getInstance().get(BACKUP_LAST_DATE_KEY, '');
  if (!shouldAutoBackup(last, today)) {
    return { success: false, message: '今天已备份', name: '' };
  }
  const name: string = backupFileName(today);
  const result: BackupActionResult = await backupNow(ctx, name);
  if (!result.success) return result;
  await Storage.getInstance().put(BACKUP_LAST_DATE_KEY, today);
  const doomed: string[] = pruneBackupNames(listBackups(ctx).map((info: BackupInfo) => info.name), BACKUP_KEEP_COUNT);
  for (let i = 0; i < doomed.length; i++) {
    try { fileIo.unlinkSync(ctx.filesDir + '/' + doomed[i]); } catch (e) { hilog.error(DOMAIN, TAG, 'prune failed: %s', (e as Error).message); }
  }
  return result;
}

/** 导出到用户选择的位置；默认导出最新一份，也可指定本地备份名。 */
export async function exportBackup(ctx: common.UIAbilityContext, sourceName: string): Promise<BackupActionResult> {
  let content: string = '';
  let name: string = sourceName;
  if (name.length > 0) {
    content = Storage.getInstance().getFile(name, '');
  } else {
    const payload: BackupPayload = await buildPayload();
    content = serializeBackup(payload);
    name = backupFileName(todayText(new Date()));
  }
  if (content.length === 0) return { success: false, message: '没有可导出的备份', name: '' };
  try {
    const options = new picker.DocumentSaveOptions();
    options.newFileNames = [name];
    options.fileSuffixChoices = ['.json'];
    const uris: string[] = await new picker.DocumentViewPicker(ctx).save(options);
    if (uris.length === 0) return { success: false, message: '已取消导出', name: '' };
    const file = fileIo.openSync(uris[0], fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
    try {
      fileIo.writeSync(file.fd, content);
    } finally {
      try { fileIo.closeSync(file); } catch (e) { hilog.error(DOMAIN, TAG, 'close failed: %s', (e as Error).message); }
    }
    return { success: true, message: '已导出到：' + uris[0], name: name };
  } catch (e) {
    hilog.error(DOMAIN, TAG, 'exportBackup failed: %s', (e as Error).message);
    return { success: false, message: '导出失败：' + (e as Error).message, name: '' };
  }
}

/** 只读取并校验，不做落盘；UI 确认后才调用 restoreBackup。 */
export async function importBackup(ctx: common.UIAbilityContext): Promise<ImportResult> {
  try {
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = ['.json'];
    const uris: string[] = await new picker.DocumentViewPicker(ctx).select(options);
    if (uris.length === 0) return { success: false, message: '已取消导入', payload: null };
    const text: string = readUriText(uris[0]);
    if (text.length === 0) return { success: false, message: '文件为空或过大', payload: null };
    const payload: BackupPayload | null = parseBackup(text);
    if (payload === null) return { success: false, message: '文件格式不正确或版本不兼容', payload: null };
    return { success: true, message: '已读取备份：' + payload.createdAt, payload: payload };
  } catch (e) {
    hilog.error(DOMAIN, TAG, 'importBackup failed: %s', (e as Error).message);
    return { success: false, message: '导入失败：' + (e as Error).message, payload: null };
  }
}

/** 恢复：偏好批量写回 + 书源落盘 + 立即刷新主题，其他运行中配置下次进入对应页面生效。 */
export async function restoreBackup(ctx: common.UIAbilityContext, payload: BackupPayload): Promise<BackupActionResult> {
  if (payload === null) return { success: false, message: '没有可恢复的内容', name: '' };
  await Storage.getInstance().putBatch(payload.settings);
  const source: string | undefined = payload.files[BACKUP_SOURCE_FILE];
  if (source !== undefined) Storage.getInstance().putFile(BACKUP_SOURCE_FILE, source);
  publishTheme(
    Storage.getInstance().get(THEME_KEY_PRESET, THEME_DARK),
    Storage.getInstance().get(THEME_KEY_BG, ''),
    Storage.getInstance().get(THEME_KEY_TEXT, ''));
  AppStorage.setOrCreate('purifyRuleCount', getUserRuleCount());
  BookSourceManager.getInstance().load();
  // 恢复后立即刷新书架与在线语音运行时，不必重启 App 才生效。
  BookshelfManager.getInstance().load();
  const onlineRaw: string = Storage.getInstance().get(BACKUP_ONLINE_KEY, '');
  const onlineCfg = deserializeOnlineConfig(onlineRaw);
  TTSManager.getInstance().applyOnlineConfig(onlineCfg)
    .catch((e: Error) => { hilog.error(DOMAIN, TAG, 'reload online config failed: %s', e.message); });
  await Storage.getInstance().put(BACKUP_LAST_DATE_KEY, todayText(new Date()));
  hilog.info(DOMAIN, TAG, 'restore applied: %d settings', Object.keys(payload.settings).length);
  return { success: true, message: '已恢复 ' + Object.keys(payload.settings).length + ' 项设置，书架/书源/在线语音已重新加载', name: '' };
}

/** 读取一份本地备份供恢复前展示/校验。 */
export function loadBackup(ctx: common.UIAbilityContext, name: string): BackupPayload | null {
  if (!isBackupFileName(name)) return null;
  return parseBackup(Storage.getInstance().getFile(name, ''));
}

/** 删除一份本地备份（只认本应用命名，避免误删用户文件）。 */
export function deleteBackup(ctx: common.UIAbilityContext, name: string): boolean {
  if (!name.startsWith(BACKUP_FILE_PREFIX) || !isBackupFileName(name)) return false;
  try {
    fileIo.unlinkSync(ctx.filesDir + '/' + name);
    return true;
  } catch (e) {
    hilog.error(DOMAIN, TAG, 'deleteBackup failed: %s', (e as Error).message);
    return false;
  }
}
