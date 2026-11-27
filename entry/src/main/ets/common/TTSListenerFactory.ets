/**
 * TTSListenerFactory.ets — 把系统 TTS 的 SpeakListener 从 TTSManager 里抽出来（纯装配，无状态）
 *
 * 为什么抽：监听器 90 行全是回调分派与日志，放主类里让 TTSManager 越过 800 行硬红线；
 * 抽出来之后主类只保留「状态机 + 重建 + 看门狗」，监听器只依赖下面这个窄接口。
 *
 * 契约（与旧内联实现逐行一致，改动必须同步 UT `tests/node/blocks/ttsmanager.ets`）：
 *  - onStart：陈旧 reqId 丢弃 → 撤哑死守护 + 记起算点 → 刷新状态
 *  - onComplete(type=1)：陈旧 reqId 丢弃 → dispatchCallback 决定是否推进
 *  - onStop：陈旧 reqId 丢弃 → replay（重读当前段）/ settle（停稳）
 *  - onError：非 SPEAKING 或未在听 → 忽略；陈旧 reqId → 忽略；否则交给宿主做"重试或放弃"
 */
import { textToSpeech } from '@kit.CoreSpeechKit';
import { FileLogger } from './FileLogger';
import { TtsState, dispatchCallback } from './TTSStateMachineFlow';

const TAG = 'TTSManager';

/** 监听器需要宿主提供的最小能力（TTSManager 实现） */
export interface TTSListenerHost {
  getRequestId(): string;
  getMachineState(): TtsState;
  getIsListening(): boolean;
  getTargetChunk(): number;
  getTotalChunks(): number;
  describeProgress(reqId: string): string;
  /** onStart 到达：撤哑死守护 + 重置推进起算点 */
  onStartArrived(): void;
  notifyState(): void;
  /** 段落真读完：推进（EV 行 + onChunkComplete） */
  onAdvance(reqId: string): void;
  /** 停稳后重读当前段（replay 路径） */
  stopThenReplay(): void;
  /** STOPPING 窗口收到 onStop → 停稳 */
  settleFromStop(trigger: string): void;
  /** 合成失败：宿主自己做"重试 ≤2 次 / 放弃并暂停"，返回后监听器不再处理 */
  onSynthError(reqId: string, code: number): void;
  /** 是否走 PCM 自渲染（playType:0）；true 时 onComplete 不再决定推进 */
  usesPcmPlayback(): boolean;
  /** onData 到 PCM：交给宿主的播放队列 */
  onPcmData(reqId: string, audioData: ArrayBuffer): void;
  /** 合成已全部给完（type=0）。真正的播放完成由宿主在队列耗尽后自行判定 */
  onPcmSynthesisComplete(reqId: string): void;
}

export function createTTSListener(host: TTSListenerHost): textToSpeech.SpeakListener {
  return {
    onStart: (reqId: string, response: textToSpeech.StartResponse): void => {
      if (host.getRequestId() !== '' && reqId !== host.getRequestId()) {
        FileLogger.getInstance().log(TAG, `onStart ignored (stale reqId=${reqId} current=${host.getRequestId()})`);
        return;
      }
      host.onStartArrived();
      FileLogger.getInstance().log(TAG, `onStart sr=${response.sampleRate} ${host.describeProgress(reqId)}`);
      host.notifyState();
    },
    onComplete: (reqId: string, response: textToSpeech.CompleteResponse): void => {
      if (response.type === 0) {
        // 合成完成：自渲染模式下这是「文本已全部给完」的信号；播放完成由队列耗尽决定
        if (host.usesPcmPlayback()) { host.onPcmSynthesisComplete(reqId); }
        return;
      }
      if (reqId !== host.getRequestId()) {
        FileLogger.getInstance().log(TAG, `onComplete ignored (stale reqId=${reqId} current=${host.getRequestId()})`);
        return;
      }
      FileLogger.getInstance().logCritical(TAG,
        `onComplete type=1 state=${host.getMachineState()} isListening=${host.getIsListening()} ${host.describeProgress(reqId)}`);
      if (host.usesPcmPlayback()) {
        // 自渲染模式：type=1 可能是系统 stop 序列里的"结束"，不代表这段真的读完。
        // 只把它当作合成侧信号；推进由宿主在「合成完成 + PCM 队列耗尽」时决定。
        if (response.type === 0) { host.onPcmSynthesisComplete(reqId); }
        FileLogger.getInstance().logCritical(TAG, `onComplete → synthOnly (pcm mode, no auto-advance)`);
        return;
      }
      const d = dispatchCallback(host.getMachineState(), 'onComplete', host.getIsListening());
      FileLogger.getInstance().logCritical(TAG, `onComplete → ${d.action} (${d.reason})`);
      if (d.action === 'advance') { host.onAdvance(reqId); }
    },
    onStop: (reqId: string, response: textToSpeech.StopResponse): void => {
      if (reqId !== host.getRequestId()) {
        FileLogger.getInstance().log(TAG, `onStop ignored (stale reqId=${reqId} current=${host.getRequestId()})`);
        return;
      }
      FileLogger.getInstance().logCritical(TAG,
        `onStop type=${response.type} state=${host.getMachineState()} isListening=${host.getIsListening()} currentReqId=${host.getRequestId()} ${host.describeProgress(reqId)}`);
      const d = dispatchCallback(host.getMachineState(), 'onStop', host.getIsListening());
      FileLogger.getInstance().logCritical(TAG, `onStop → ${d.action} (${d.reason})`);
      if (d.action === 'replay') {
        host.stopThenReplay();
      } else if (d.action === 'settle') {
        host.settleFromStop('onStop');
      }
    },
    onData: (reqId: string, audioData: ArrayBuffer, _response: textToSpeech.SynthesisResponse): void => {
      if (reqId !== host.getRequestId()) {
        FileLogger.getInstance().log(TAG, `onData ignored (stale reqId=${reqId})`);
        return;
      }
      host.onPcmData(reqId, audioData);
    },
    onError: (reqId: string, errorCode: number, errorMessage: string): void => {
      FileLogger.getInstance().logCritical(TAG,
        `onError code=${errorCode} msg=${errorMessage} reqId=${reqId} state=${host.getMachineState()}`);
      if (host.getMachineState() !== TtsState.SPEAKING) { return; }
      if (!host.getIsListening()) { return; }
      if (reqId !== host.getRequestId()) {
        FileLogger.getInstance().log(TAG, `onError ignored (stale reqId=${reqId} current=${host.getRequestId()})`);
        return;
      }
      host.onSynthError(reqId, errorCode);
    },
  };
}

/**
 * 宿主编排类：ArkTS 禁止「方法型接口 + 对象字面量」，所以用具名类 + 函数字段装配。
 * TTSManager 侧只做字段赋值，接口方法在这里转调。
 */
export class ListenerHost implements TTSListenerHost {
  fRequestId: () => string = (): string => '';
  fState: () => TtsState = (): TtsState => TtsState.IDLE;
  fIsListening: () => boolean = (): boolean => false;
  fTargetChunk: () => number = (): number => 0;
  fTotalChunks: () => number = (): number => 0;
  fDescribe: (reqId: string) => string = (_r: string): string => '';
  fStartArrived: () => void = (): void => {};
  fNotify: () => void = (): void => {};
  fAdvance: (reqId: string) => void = (_r: string): void => {};
  fReplay: () => void = (): void => {};
  fSettle: (trigger: string) => void = (_t: string): void => {};
  fSynthError: (reqId: string, code: number) => void = (_r: string, _c: number): void => {};
  fUsesPcm: () => boolean = (): boolean => false;
  fPcmData: (reqId: string, audioData: ArrayBuffer) => void = (_r: string, _d: ArrayBuffer): void => {};
  fPcmSynthDone: (reqId: string) => void = (_r: string): void => {};

  getRequestId(): string { return this.fRequestId(); }
  getMachineState(): TtsState { return this.fState(); }
  getIsListening(): boolean { return this.fIsListening(); }
  getTargetChunk(): number { return this.fTargetChunk(); }
  getTotalChunks(): number { return this.fTotalChunks(); }
  describeProgress(reqId: string): string { return this.fDescribe(reqId); }
  onStartArrived(): void { this.fStartArrived(); }
  notifyState(): void { this.fNotify(); }
  onAdvance(reqId: string): void { this.fAdvance(reqId); }
  stopThenReplay(): void { this.fReplay(); }
  settleFromStop(trigger: string): void { this.fSettle(trigger); }
  onSynthError(reqId: string, code: number): void { this.fSynthError(reqId, code); }
  usesPcmPlayback(): boolean { return this.fUsesPcm(); }
  onPcmData(reqId: string, audioData: ArrayBuffer): void { this.fPcmData(reqId, audioData); }
  onPcmSynthesisComplete(reqId: string): void { this.fPcmSynthDone(reqId); }
}
