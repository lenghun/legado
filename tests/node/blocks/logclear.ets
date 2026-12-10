import { describe, it, expect } from 'hypium';
import { isLogFileName, formatLogSize } from '../../../modules/shared-infra/src/main/ets/MaintenanceFlow';
import { buildLogUsage, buildClearLogMessage, buildClearLogDoneMessage }
  from '../../../entry/src/main/ets/common/platform/LogExporter';

describe('LogClearFlowTest', () => {
  it('isLogFileName_matchesLogAndRotations_only', 0, () => {
    expect(true).assertEqual(isLogFileName('app_20261210.log'));
    // 滚动副本必须一起清，否则删了正文留下几 MB 的 .1/.2
    expect(true).assertEqual(isLogFileName('app_20261210.log.1'));
    expect(true).assertEqual(isLogFileName('app_20261210.log.2'));
    // 同目录还有在线 TTS 的音频暂存与备份文件，不能按扩展名连带删掉
    expect(false).assertEqual(isLogFileName('tts_123456.mp3'));
    expect(false).assertEqual(isLogFileName('app_audio_temp.mp3'));
    expect(false).assertEqual(isLogFileName('bookshelf_backup.json'));
    expect(false).assertEqual(isLogFileName('search_cache.log'));
  });

  it('formatLogSize_units_b_and_kb_and_mb', 0, () => {
    expect('0 B').assertEqual(formatLogSize(0));
    expect('0 B').assertEqual(formatLogSize(-1));
    expect('512 B').assertEqual(formatLogSize(512));
    expect('1.0 KB').assertEqual(formatLogSize(1024));
    expect('8.0 MB').assertEqual(formatLogSize(8 * 1024 * 1024));
  });

  it('buildLogUsage_empty_marksNoFiles', 0, () => {
    const u = buildLogUsage(0, 0);
    expect(false).assertEqual(u.hasFiles);
    expect('暂无日志文件').assertEqual(u.subtitle);
    expect('0 B').assertEqual(u.sizeText);
  });

  it('buildLogUsage_files_statesCountAndSize', 0, () => {
    const u = buildLogUsage(2, 4096);
    expect(true).assertEqual(u.hasFiles);
    expect('2 个文件 · 4.0 KB').assertEqual(u.subtitle);
    expect(2).assertEqual(u.fileCount);
    expect(4096).assertEqual(u.totalBytes);
  });

  it('buildClearLogMessage_namesScope_notBackups', 0, () => {
    const msg = buildClearLogMessage(3, '2.0 KB');
    expect(true).assertEqual(msg.includes('3 个日志文件'));
    expect(true).assertEqual(msg.includes('2.0 KB'));
    // 说清「已导出的不受影响」，避免用户以为导出过的证据也被删
    expect(true).assertEqual(msg.includes('已导出'));
  });

  it('buildClearLogDoneMessage_reportsDeletedAndFreed', 0, () => {
    expect('没有可清空的日志文件').assertEqual(buildClearLogDoneMessage(0, '0 B'));
    const done = buildClearLogDoneMessage(4, '12.5 KB');
    expect(true).assertEqual(done.includes('4'));
    expect(true).assertEqual(done.includes('12.5 KB'));
  });
});
