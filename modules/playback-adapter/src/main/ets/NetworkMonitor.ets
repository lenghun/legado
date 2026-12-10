/**
 * NetworkMonitor.ets — 默认网络可用性监听（Wi-Fi ↔ 蜂窝切换、断网/回网）
 *
 * 只做一件事：把系统的网络变化翻译成两个回调。它不判断「该不该续读」，
 * 那属于 TtsNetworkWait（纯编排）；这里连状态都不存，避免和 TTS 的状态机耦合。
 *
 * 为什么必须有它：在线合成是一段一次 HTTP，切网瞬间旧 socket 已经死了，
 * 但 http 模块要等读超时（30s）才报错——用户听到的就是「换了个网就不读了」。
 * 有了 netAvailable，切网后可以立刻掐掉在途请求、用新网络重发同一段。
 */
import { connection } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { FileLogger } from '@audiobook/shared-infra';

const TAG = 'NetMonitor';

export interface NetMonitorHost {
  onNetworkAvailable(): void;
  onNetworkLost(): void;
}

export class NetworkMonitor {
  private conn: connection.NetConnection | null = null;
  private host: NetMonitorHost;

  constructor(host: NetMonitorHost) { this.host = host; }

  /** 幂等：重复调用只注册一次。注册失败只记日志，不影响朗读（退避重试仍然有效）。 */
  start(): void {
    if (this.conn) { return; }
    try {
      const c: connection.NetConnection = connection.createNetConnection();
      c.on('netAvailable', (data: connection.NetHandle): void => {
        FileLogger.getInstance().logCritical(TAG, `netAvailable netId=${data.netId}`);
        this.host.onNetworkAvailable();
      });
      c.on('netLost', (data: connection.NetHandle): void => {
        FileLogger.getInstance().logCritical(TAG, `netLost netId=${data.netId}`);
        this.host.onNetworkLost();
      });
      c.register((err: BusinessError): void => {
        if (err) {
          FileLogger.getInstance().log(TAG, `register failed: code=${err.code} msg=${err.message}`);
          return;
        }
        FileLogger.getInstance().log(TAG, 'net connection registered');
      });
      this.conn = c;
    } catch (e) {
      FileLogger.getInstance().log(TAG, `createNetConnection failed: ${String(e)}`);
    }
  }

  stop(): void {
    const c: connection.NetConnection | null = this.conn;
    if (!c) { return; }
    this.conn = null;
    try {
      c.unregister((err: BusinessError): void => {
        if (err) { FileLogger.getInstance().log(TAG, `unregister failed: ${err.message}`); }
      });
    } catch (e) {
      FileLogger.getInstance().log(TAG, `unregister threw: ${String(e)}`);
    }
  }
}
