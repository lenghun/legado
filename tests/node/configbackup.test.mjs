// 配置备份：键过滤 / 滚动保留 / 序列化严格校验 / 全 App 接入契约
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
const backup = loadEtsModule(path.join(root, 'modules/shared-infra/src/main/ets/ConfigBackup.ets'));
const {
  BACKUP_FORMAT_VERSION, BACKUP_FILE_PREFIX, BACKUP_KEEP_COUNT, BACKUP_SOURCE_FILE,
  BACKUP_BOOKSHELF_KEY, BACKUP_ONLINE_KEY, BackupPayload,
  isBackupSettingKey, backupFileName, isBackupFileName, backupDateFromName,
  shouldAutoBackup, pruneBackupNames, serializeBackup, parseBackup, backupSummary,
  bookshelfCount, onlineVoiceEnabled,
} = backup;

describe('config backup key filtering', () => {
  it('keeps real preferences and drops cache / backup metadata', 0, () => {
    expect(isBackupSettingKey('theme_preset_v1')).assertTrue();
    expect(isBackupSettingKey('reader_font_size')).assertTrue();
    expect(isBackupSettingKey('content_purify_rules_v1')).assertTrue();
    expect(isBackupSettingKey('search_cache_index')).assertFalse();
    expect(isBackupSettingKey('switch_source_cache_abc')).assertFalse();
    expect(isBackupSettingKey('backup_auto_enabled')).assertFalse();
    expect(isBackupSettingKey('backup_last_auto_date')).assertFalse();
    expect(isBackupSettingKey('')).assertFalse();
    expect(isBackupSettingKey('../evil')).assertFalse();
  });
});

describe('backup file names', () => {
  it('builds and recognizes dated backup names', 0, () => {
    const name = backupFileName('20261206');
    expect(name).assertEqual(BACKUP_FILE_PREFIX + '20261206.json');
    expect(isBackupFileName(name)).assertTrue();
    expect(backupDateFromName(name)).assertEqual('20261206');
    expect(isBackupFileName('app_20261205.log')).assertFalse();
    expect(isBackupFileName(BACKUP_FILE_PREFIX + 'bad.json')).assertFalse();
  });

  it('runs auto backup once per day', 0, () => {
    expect(shouldAutoBackup('', '20261206')).assertTrue();
    expect(shouldAutoBackup('20261205', '20261206')).assertTrue();
    expect(shouldAutoBackup('20261206', '20261206')).assertFalse();
    expect(shouldAutoBackup('20261207', '20261206')).assertFalse();
  });

  it('keeps only the newest seven backups', 0, () => {
    const names = [];
    for (const d of ['20261201', '20261205', '20261202', '20261207', '20261203', '20261206', '20261204', '20261208', '20261130']) {
      names.push(backupFileName(d));
    }
    names.push('unrelated.json');
    const doomed = pruneBackupNames(names, BACKUP_KEEP_COUNT);
    expect(doomed.length).assertEqual(2);
    expect(doomed.includes(backupFileName('20261130'))).assertTrue();
    expect(doomed.includes(backupFileName('20261201'))).assertTrue();
    expect(doomed.includes('unrelated.json')).assertFalse();
  });
});

describe('backup payload', () => {
  function sample() {
    const p = new BackupPayload();
    p.createdAt = '2026-12-06T11:00:00';
    p.appVersion = '2.3.21';
    p.settings['theme_preset_v1'] = 'dark';
    p.settings['reader_font_size'] = '22';
    p.files[BACKUP_SOURCE_FILE] = '[{"name":"x"}]';
    return p;
  }

  it('round-trips a valid payload', 0, () => {
    const parsed = parseBackup(serializeBackup(sample()));
    expect(parsed !== null).assertTrue();
    expect(parsed.version).assertEqual(BACKUP_FORMAT_VERSION);
    expect(parsed.settings['theme_preset_v1']).assertEqual('dark');
    expect(parsed.files[BACKUP_SOURCE_FILE]).assertEqual('[{"name":"x"}]');
    expect(backupSummary(parsed).includes('2 项设置')).assertTrue();
  });

  it('rejects malformed, wrong-version and non-object payloads', 0, () => {
    expect(parseBackup('') === null).assertTrue();
    expect(parseBackup('{oops') === null).assertTrue();
    const wrong = { version: 99, settings: {}, files: {} };
    expect(parseBackup(JSON.stringify(wrong)) === null).assertTrue();
    const broken = { version: 1, settings: [], files: {} };
    expect(parseBackup(JSON.stringify(broken)) === null).assertTrue();
  });

  it('drops unsafe keys and oversized values on import', 0, () => {
    const p = sample();
    p.settings['search_cache_index'] = 'junk';
    p.settings['backup_auto_enabled'] = '0';
    p.settings['good_key'] = 'x'.repeat(3 * 1024 * 1024);
    p.files['../../evil.json'] = 'oops';
    const parsed = parseBackup(serializeBackup(p));
    expect(parsed !== null).assertTrue();
    expect(parsed.settings['search_cache_index'] === undefined).assertTrue();
    expect(parsed.settings['good_key'] === undefined).assertTrue();
    expect(parsed.files['../../evil.json'] === undefined).assertTrue();
    expect(parsed.settings['theme_preset_v1']).assertEqual('dark');
  });
});

describe('bookshelf and online voice are visible in backup', () => {
  it('counts books from the bookshelf snapshot', 0, () => {
    const p = new BackupPayload();
    p.settings[BACKUP_BOOKSHELF_KEY] = JSON.stringify([
      { bookKey: 'a' }, { bookKey: 'b' }, { bookKey: 'c' },
    ]);
    expect(bookshelfCount(p)).assertEqual(3);
    p.settings[BACKUP_BOOKSHELF_KEY] = 'not-json';
    expect(bookshelfCount(p)).assertEqual(0);
    delete p.settings[BACKUP_BOOKSHELF_KEY];
    expect(bookshelfCount(p)).assertEqual(0);
  });

  it('detects the online voice enabled flag', 0, () => {
    const p = new BackupPayload();
    p.settings[BACKUP_ONLINE_KEY] = JSON.stringify({ enabled: true, voice: 'x' });
    expect(onlineVoiceEnabled(p)).assertTrue();
    p.settings[BACKUP_ONLINE_KEY] = JSON.stringify({ enabled: false });
    expect(onlineVoiceEnabled(p)).assertFalse();
    p.settings[BACKUP_ONLINE_KEY] = 'bad';
    expect(onlineVoiceEnabled(p)).assertFalse();
  });

  it('summary mentions bookshelf and online voice state', 0, () => {
    const p = new BackupPayload();
    p.settings['theme_preset_v1'] = 'dark';
    p.settings[BACKUP_BOOKSHELF_KEY] = JSON.stringify([{ bookKey: 'a' }, { bookKey: 'b' }]);
    p.settings[BACKUP_ONLINE_KEY] = JSON.stringify({ enabled: true });
    const s = backupSummary(p);
    expect(s.includes('书架 2 本')).assertTrue();
    expect(s.includes('在线语音已启用')).assertTrue();
  });

  it('bookshelf and online keys survive strict parse like any setting', 0, () => {
    const p = new BackupPayload();
    p.settings[BACKUP_BOOKSHELF_KEY] = JSON.stringify([{ bookKey: 'a' }]);
    p.settings[BACKUP_ONLINE_KEY] = JSON.stringify({ enabled: true, baseUrl: 'tts.example.com' });
    const parsed = parseBackup(serializeBackup(p));
    expect(parsed !== null).assertTrue();
    expect(bookshelfCount(parsed)).assertEqual(1);
    expect(onlineVoiceEnabled(parsed)).assertTrue();
  });
});

describe('backup wiring contract', () => {
  it('storage exposes a full preferences snapshot', 0, () => {
    const src = fs.readFileSync(path.join(root, 'modules/shared-infra/src/main/ets/Storage.ets'), 'utf8');
    expect(src.includes('snapshot(')).assertTrue();
    expect(src.includes('getAll()')).assertTrue();
  });

  it('backup IO owns auto / export / import / restore', 0, () => {
    const src = fs.readFileSync(path.join(root, 'entry/src/main/ets/common/platform/ConfigBackupIO.ets'), 'utf8');
    expect(src.includes('autoBackupIfNeeded')).assertTrue();
    expect(src.includes('exportBackup')).assertTrue();
    expect(src.includes('importBackup')).assertTrue();
    expect(src.includes('restoreBackup')).assertTrue();
  });

  it('backup page is reachable from settings and registered', 0, () => {
    const pages = fs.readFileSync(path.join(root, 'entry/src/main/resources/base/profile/main_pages.json'), 'utf8');
    expect(pages.includes('BackupSettingPage')).assertTrue();
    const settings = fs.readFileSync(path.join(root, 'entry/src/main/ets/pages/SettingsView.ets'), 'utf8');
    expect(settings.includes('BackupSettingPage')).assertTrue();
    const main = fs.readFileSync(path.join(root, 'entry/src/main/ets/pages/MainPage.ets'), 'utf8');
    expect(main.includes('autoBackupIfNeeded')).assertTrue();
  });
});
