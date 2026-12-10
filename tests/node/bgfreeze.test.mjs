// 后台冻结回归（2026-12-05 真机 app_20261205.log）
//
// 现象：后台暂停久了再朗读，读两段就停；切前台继续，切回后台又读两段停。
// 日志根因链：
//   1. stopBackgroundRunning 失败 → catch 没清 holder.isBgRunning → 本地标志卡在 true；
//   2. 重新播放时 startBackground 见 true 直接短路 → 整个下午没有真正申请长时任务；
//   3. 后台无长时任务保护 → 系统冻结进程（9 分钟日志真空，连 15s 心跳都停）→ 段推进无回调；
//   4. 解冻后 startWatchdog 补触发，把正常段误判成哑死 → 重试重读。
// 本 UT 用源码契约锁住各修复点，防止后人把「catch 里复位标志 / 强制重申请 /
// 看门狗先武装后开口 / 后台不武装」改回去。
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');

const bgSrc = read('modules/playback-adapter/src/main/ets/AVSessionBg.ets');
const sessSrc = read('modules/playback-adapter/src/main/ets/AVSessionManager.ets');
const mgrSrc = read('modules/playback-adapter/src/main/ets/TTSManager.ets');
const wdSrc = read('modules/playback-adapter/src/main/ets/TTSWatchdog.ets');

function body(src, startMark, endMark) {
  const a = src.indexOf(startMark);
  const b = a < 0 ? -1 : src.indexOf(endMark, a);
  expect(a >= 0 && b > a).assertTrue();
  return src.slice(a, b);
}

describe('background long-task state', () => {
  it('stop_failure_clears_local_held_flag', 0, () => {
    // 系统取消长时任务后再 stop 会失败；本地标志必须一并失效。
    // 残留 true 会让下一次 startBackground 短路，后台播放失去保护。
    const stop = body(bgSrc, 'export async function stopBackground', '// ===== 挂起监听');
    const catchAt = stop.indexOf('} catch (e) {');
    const clearAt = stop.indexOf('holder.isBgRunning = false');
    expect(catchAt > 0).assertTrue();
    expect(clearAt > 0).assertTrue();
    expect(clearAt > catchAt).assertTrue();
  });

  it('stop_failure_logs_error_code_not_object', 0, () => {
    // 真机日志里是 `stopBackground failed: [object Object]`，等于没有诊断信息。
    const stop = body(bgSrc, 'export async function stopBackground', '// ===== 挂起监听');
    expect(stop.includes('String(e)')).assertFalse();
    expect(stop.includes('err.code')).assertTrue();
    expect(stop.includes('err.message')).assertTrue();
  });

  it('play_transition_forces_background_reapply', 0, () => {
    // 本地标志只是「上次申请的结果」，不是系统当前持有状态。
    // 每次从暂停转播放都强制走一次 startBackgroundRunning，重复的 9800005 由 startBackground 兜底。
    const setPlaying = body(sessSrc, 'async setPlaying(', 'async deactivate(');
    expect(setPlaying.includes('isBgRunning: false')).assertTrue();
  });
});

describe('online start watchdog under background freeze', () => {
  it('arm_watchdog_before_speak', 0, () => {
    // primed / cache 命中时 online.speak 会同步回调 onStarted → disarmStart；
    // 若先 speak 后 armStart，看门狗会被重新装上，后台解冻后补触发 = 误判哑死重读。
    const ds = body(mgrSrc, 'private doSpeak(): void {', '  /** 由 AVSessionManager 注入真实中断端口');
    const arm = ds.indexOf('this.watchdog.armStart(');
    const speak = ds.indexOf('this.online.speak(');
    expect(arm > 0 && speak > 0).assertTrue();
    expect(arm < speak).assertTrue();
  });

  it('no_watchdog_arming_while_bg_suspended', 0, () => {
    // 后台冻结时 setTimeout 会被系统挂起，解冻后补触发一定迟到：
    // 拿迟到事件判「哑死」必然误伤。后台不武装，回前台由 onAppForeground 兜底。
    const arm = body(wdSrc, 'armStart(ms: number): void {', 'disarmStart(): void {');
    expect(arm.includes('isBgSuspended')).assertTrue();
    const host = wdSrc.slice(wdSrc.indexOf('export interface TTSWatchdogHost'), wdSrc.indexOf('export class TTSWatchdog'));
    expect(host.includes('isBgSuspended(): boolean;')).assertTrue();
  });
});
