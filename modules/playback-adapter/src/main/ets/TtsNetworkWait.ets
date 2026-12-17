/**
 * TtsNetworkWait.ets — 网络不可用时的「等网恢复」编排
 *
 * 解决的场景：用户在 Wi-Fi 与蜂窝之间切换、或走进没信号的地方，当前段还没合成完。
 * 旧行为是把它当合成失败：重试两次后暂停并报「朗读已停止」，之后换回网络也不会自己继续。
 *
 * 现在的语义：网络类错误**不算失败**，只算「此刻发不出去」——
 *  1. 保持 isListening=true（UI/播控仍是朗读中，只是还没声音）；
 *  2. 按 2→3→5→8→13→21→30 秒退避重发同一段（同一段，绝不跳段、不重读已播内容）；
 *  3. 系统报告网络可用时立刻掐掉在途请求（切网后旧 socket 已死，等超时要按设置等 10 秒起）并立刻重发；
 *  4. 连续 3 分钟拿不到网络才暂停并告知用户，交给用户决定；重发时主备交替。
 *
 * 状态判定（哪些错误码算网络类）在 playback-core 的 isNetworkErrorCode，这里只做编排。
 */
import { FileLogger, TimerRegistry } from '@audiobook/shared-infra';
import { isNetworkErrorCode, nextNetworkRetryDelayMs, NET_WAIT_MAX_MS, NET_RETRY_FIRST_MS } from '@audiobook/playback-core';
import { NetworkMonitor, NetMonitorHost } from './NetworkMonitor';

const TAG = 'TTSManager';
const RETRY_KEY = 'netRetry';
/** 刚拿到网络后的这段时间内的失败，不必再等一个完整退避间隔。 */
const NET_UP_GRACE_MS = 5000;

export interface TtsNetworkWaitHost {
  isCurrentlyListening(): boolean;
  getCurrentChunk(): number;
  /** 掐掉在途 HTTP：切网后旧连接不会再回来，留着只会白等读超时。 */
  cancelInflight(reason: string): void;
  /** 立刻重发当前段（走停稳协议，不跳段、不重读已播内容）。 */
  retryCurrentChunk(): void;
  /** 等网超过预算：暂停并告知用户（不再静默空转）。 */
  onNetworkWaitGiveUp(): void;
}

export class TtsNetworkWait implements NetMonitorHost {
  private host: TtsNetworkWaitHost;
  private monitor: NetworkMonitor;
  private timers: TimerRegistry = new TimerRegistry();
  private waiting: boolean = false;
  private attempt: number = 0;
  private startedAt: number = 0;
  private netUpAt: number = 0;
  /** 进入等待时读到的那一段：期间翻页/换章就不再按时重发（否则会把新页首段再读一遍）。 */
  private chunkAtEnter: number = 0;

  constructor(host: TtsNetworkWaitHost) {
    this.host = host;
    this.monitor = new NetworkMonitor(this);
  }

  startMonitor(): void { this.monitor.start(); }

  stopMonitor(): void { this.monitor.stop(); }

  isWaiting(): boolean { return this.waiting; }

  /**
   * 合成失败入口。返回 true 表示这个错误由本类接管（调用方不要再走「重试两次后放弃」）。
   * 非网络类错误、或用户已经暂停，返回 false 交回原逻辑。
   */
  enter(code: number): boolean {
    if (!isNetworkErrorCode(code)) { return false; }
    if (!this.host.isCurrentlyListening()) { return false; }
    const now: number = Date.now();
    if (!this.waiting) {
      this.waiting = true;
      this.attempt = 0;
      this.startedAt = now;
      this.chunkAtEnter = this.host.getCurrentChunk();
      FileLogger.getInstance().logCritical(TAG,
        `[netWait] network failure code=${code} chunk=${this.host.getCurrentChunk()} → wait & retry (keep listening)`);
    }
    if (now - this.startedAt > NET_WAIT_MAX_MS) {
      FileLogger.getInstance().logCritical(TAG, `[netWait] give up after ${NET_WAIT_MAX_MS}ms without network`);
      this.leave();
      this.host.onNetworkWaitGiveUp();
      return true;
    }
    this.attempt++;
    const justUp: boolean = this.netUpAt > 0 && now - this.netUpAt < NET_UP_GRACE_MS;
    const delay: number = justUp ? NET_RETRY_FIRST_MS : nextNetworkRetryDelayMs(this.attempt);
    FileLogger.getInstance().logCritical(TAG,
      `[netWait] retry ${this.attempt} in ${delay}ms chunk=${this.host.getCurrentChunk()} code=${code}`);
    this.schedule(delay);
    return true;
  }

  /** 真的出声了 / 用户暂停 / 清场：停止等待，别和后续操作抢播。 */
  leave(): void {
    if (!this.waiting) { return; }
    this.waiting = false;
    this.attempt = 0;
    this.startedAt = 0;
    this.timers.cancel(RETRY_KEY);
    FileLogger.getInstance().log(TAG, '[netWait] leave');
  }

  onNetworkAvailable(): void {
    this.netUpAt = Date.now();
    if (!this.waiting) { return; }
    FileLogger.getInstance().logCritical(TAG,
      `[netWait] network available → cancel inflight & retry now chunk=${this.host.getCurrentChunk()}`);
    this.attempt = 0; // 网络换了，退避从头开始
    this.schedule(NET_RETRY_FIRST_MS);
  }

  onNetworkLost(): void {
    if (!this.host.isCurrentlyListening()) { return; }
    // 切网瞬间旧连接已死：主动掐掉，别让当前段白等读超时。
    this.host.cancelInflight('netLost');
  }

  private schedule(delay: number): void {
    this.timers.after(RETRY_KEY, delay, (): void => { this.fire(); });
  }

  private fire(): void {
    if (!this.waiting) { return; }
    if (!this.host.isCurrentlyListening()) { this.leave(); return; }
    // 等待期间用户翻页/换章了：那一段已经不是当前段，别再把它拉起来（交给新页自己的朗读）。
    if (this.host.getCurrentChunk() !== this.chunkAtEnter) {
      FileLogger.getInstance().log(TAG, `[netWait] chunk changed ${this.chunkAtEnter}→${this.host.getCurrentChunk()} → stop waiting`);
      this.leave();
      return;
    }
    this.host.cancelInflight('netRetry');
    this.host.retryCurrentChunk();
  }
}
