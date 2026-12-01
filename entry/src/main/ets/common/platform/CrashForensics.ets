/**
 * CrashForensics.ets — 进程死因取证（hiAppEvent 崩溃/卡死订阅 + 播放心跳）
 *
 * 为什么需要（2026-11-19 实测日志 app_20261115_*.log）：
 * 日志在 09:29:36.248「chunk=2/5 onStart」后直接断掉，09:29:49.060 又出现新的 onCreate，
 * 中间**没有** onBackground / onMemoryLevel / onDestroy 任何一行——
 * 说明进程是被外部直接干掉的（系统强杀 / 用户划掉 / native 崩溃），应用层没机会记录。
 * 应用自己记不到的东西只能靠系统事件补：hiAppEvent 的 APP_CRASH / APP_FREEZE
 * 会在**下一次启动时**把上一次的崩溃/卡死信息交给我们，写进同一份日志。
 *
 * 另外加一条播放心跳（默认 20s）：下次再断流时，最后一条心跳与断点的间隔就是死亡时刻。
 */
import { hiAppEvent, hidebug, hilog } from '@kit.PerformanceAnalysisKit';
import { FileLogger } from '@audiobook/shared-infra';

const TAG = 'CrashForensics';
const DOMAIN = 0x9906;
const WATCHER_NAME = 'rl_crash_watcher';
export const HEARTBEAT_MS = 20000;

let watching: boolean = false;
let heartTimerId: number = -1;

/** 系统崩溃/卡死订阅：把死因写进 FileLogger（下次启动可见） */
export function installCrashWatcher(): void {
  if (watching) { return; }
  watching = true;
  try {
    const watcher: hiAppEvent.Watcher = {
      name: WATCHER_NAME,
      appEventFilters: [
        {
          domain: hiAppEvent.domain.OS,
          eventTypes: [hiAppEvent.EventType.FAULT],
          names: [hiAppEvent.event.APP_CRASH, hiAppEvent.event.APP_FREEZE],
        },
      ],
      onReceive: (domain: string, appEventGroups: Array<hiAppEvent.AppEventGroup>): void => {
        try {
          for (const group of appEventGroups) {
            if (group.appEventInfos.length === 0) { continue; }
            const info: hiAppEvent.AppEventInfo = group.appEventInfos[0];
            const params: Record<string, Object> = info.params as Record<string, Object>;
            const reason: string = String(params['reason'] ?? '');
            const message: string = String(params['message'] ?? '');
            const time: string = String(params['time'] ?? '');
            const line: string = `[crash] name=${info.name} time=${time} reason=${reason} msg=${message}`;
            hilog.error(DOMAIN, TAG, line);
            FileLogger.getInstance().logCritical(TAG, line);
          }
          FileLogger.getInstance().flushNow();
        } catch (e) {
          hilog.error(DOMAIN, TAG, 'onReceive failed: %s', String(e));
        }
      },
    };
    hiAppEvent.addWatcher(watcher);
    FileLogger.getInstance().log(TAG, '[crash] watcher installed (APP_CRASH/APP_FREEZE)');
  } catch (e) {
    hilog.error(DOMAIN, TAG, 'installCrashWatcher failed: %s', String(e));
    FileLogger.getInstance().log(TAG, `[crash] watcher install failed: ${String(e)}`);
  }
}

/**
 * 播放心跳：只在“正在听”时打点（stateProvider 返回空串则不写），避免静默期刷日志。
 * 每行带 rss，下次异常退出时最后一条心跳即死亡前最后状态。
 */
export function startPlaybackHeartbeat(stateProvider: () => string): void {
  stopPlaybackHeartbeat();
  heartTimerId = setInterval((): void => {
    try {
      const state: string = stateProvider();
      if (state === '') { return; }
      let rss: number = -1;
      try { rss = Number(hidebug.getAppNativeMemInfo().rss); } catch (e) { rss = -1; }
      FileLogger.getInstance().log(TAG, `[hb] state=${state} rss=${rss}KB`);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'heartbeat failed: %s', String(e));
    }
  }, HEARTBEAT_MS) as number;
}

export function stopPlaybackHeartbeat(): void {
  if (heartTimerId !== -1) {
    clearInterval(heartTimerId);
    heartTimerId = -1;
  }
}
