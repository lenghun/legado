// 清空日志（2026-12-10）：设置页新增「清空日志」——纯函数口径在 blocks/logclear.ets，
// 这里锁住「删哪些文件 / 删前量体积 / 队列一起丢 / UI 确认与刷新」四条源码契约，
// 防止后人把它改成「只删最新一个文件」或「清空后不刷新副标题」。
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
// 仓库部分文件是 CRLF，切片标记统一按 LF 写，先归一化再比
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8').replace(/\r\n/g, '\n');

await loadEtsModule(path.join(here, 'blocks', 'logclear.ets'));

function body(src, startMark, endMark) {
  const a = src.indexOf(startMark);
  const b = a < 0 ? -1 : src.indexOf(endMark, a);
  expect(a >= 0 && b > a).assertTrue();
  return src.slice(a, b);
}

const loggerSrc = read('modules/shared-infra/src/main/ets/FileLogger.ets');
const exporterSrc = read('entry/src/main/ets/common/platform/LogExporter.ets');
const settingsSrc = read('entry/src/main/ets/pages/SettingsView.ets');

describe('log clear contract', () => {
  it('clearLogs_dropsPendingQueue_beforeUnlink', 0, () => {
    // 只删文件不丢队列：1 秒防抖会把清空前攒的行写回新文件，用户看到「清了但内容还在」。
    const fn = body(loggerSrc, 'clearLogs(): number {', 'hilog.info(DOMAIN, TAG, \'[clearLogs] deleted');
    const queueAt = fn.indexOf('this.logQueue = []');
    const unlinkAt = fn.indexOf('unlinkSync');
    expect(queueAt > 0).assertTrue();
    expect(unlinkAt > queueAt).assertTrue();
    // 挂着的一次性 flush 也必须取消，否则清完立刻又被写一行
    expect(fn.includes("this.timers.cancel('flush')")).assertTrue();
    expect(fn.includes('this.cancelCriticalFlush()')).assertTrue();
  });

  it('clearLogs_deletesByLogNameFilter_notByExtension', 0, () => {
    // 只认 app_ 前缀 + .log（含 .1/.2 副本），不能按目录/扩展名扫一遍
    const fn = body(loggerSrc, 'clearLogs(): number {', 'hilog.info(DOMAIN, TAG, \'[clearLogs] deleted');
    expect(fn.includes('isLogFileName(name)')).assertTrue();
    expect(fn.includes('unlinkSync')).assertTrue();
  });

  it('clearAllLogs_measuresBeforeDeleting', 0, () => {
    // 先量后删：删完再 getLogStats 只会得到 0，提示里「释放 0 B」就是假话
    const fn = body(exporterSrc, 'export function clearAllLogs()', '\n}');
    const beforeAt = fn.indexOf('const before = logger.getLogStats()');
    const clearAt = fn.indexOf('logger.clearLogs()');
    expect(beforeAt > 0).assertTrue();
    expect(clearAt > beforeAt).assertTrue();
    expect(fn.includes('before.totalBytes')).assertTrue();
  });

  it('settings_hasClearRow_withConfirm_andRefreshAfterwards', 0, () => {
    // 行本身存在、空目录置灰、确认弹窗是破坏性按钮
    expect(settingsSrc.includes("'清空日志'")).assertTrue();
    expect(settingsSrc.includes('this.logUsage.hasFiles')).assertTrue();
    const fn = body(settingsSrc, 'private clearLogs(): void {', '\n  }\n');
    expect(fn.includes('buildClearLogMessage')).assertTrue();
    // 第 6 个参数 true = 危险操作（红色按钮）
    expect(fn.includes("'取消', true")).assertTrue();
    // 清完必须重算占用，否则副标题还停在旧数字
    expect(fn.includes('this.refreshLogUsage()')).assertTrue();
    expect(fn.includes('buildClearLogDoneMessage')).assertTrue();
  });

  it('settings_refreshesUsageOnEnterAndAfterExport', 0, () => {
    const appear = body(settingsSrc, 'async aboutToAppear() {', 'try {');
    expect(appear.includes('this.refreshLogUsage()')).assertTrue();
    const exportFn = body(settingsSrc, 'private async exportLog()', 'private clearLogs()');
    expect(exportFn.includes('this.refreshLogUsage()')).assertTrue();
  });
});
