import { textToSpeech } from '@kit.CoreSpeechKit';
import { FileLogger } from '@audiobook/shared-infra';
import { TtsState, describeProgress, ProgressReport } from '@audiobook/playback-core';
import { createTTSListener, ListenerHost } from './TTSListenerFactory';

const TAG = 'TTSManager';
const MAX_ERROR_RETRY = 2;

/** TTSManager 提供给监听器装配/错误处理/进度行的宿主能力。 */
export interface TtsListenerBinderHost {
  getRequestIdValue(): string;
  getMachineState(): TtsState;
  isCurrentlyListening(): boolean;
  getCurrentChunk(): number;
  getTotalChunks(): number;
  getSpeed(): number;
  currentChunkText(): string;
  elapsedMs(): number;
  markStart(): void;
  notifyState(): void;
  startPcmRenderer(sampleRate: number): void;
  stopThenReplay(): void;
  settleStopping(trigger: string): void;
  handleSynthError(reqId: string, code: number): void;
  pushPcmData(data: ArrayBuffer): void;
  markPcmSynthesisComplete(): void;
  retryThenSpeak(): void;
  pause(): void;
  abort(reason: string): void;
  getErrorRetryCount(): number;
  setErrorRetryCount(v: number): void;
}

/** 把系统回调装配、进度行与合成错误处理从 TTSManager 移出；停止/推进仍回传 Manager。 */
export class TtsListenerBinder {
  static create(host: TtsListenerBinderHost): textToSpeech.SpeakListener {
    const listenerHost = new ListenerHost();
    listenerHost.fRequestId = (): string => host.getRequestIdValue();
    listenerHost.fState = (): TtsState => host.getMachineState();
    listenerHost.fIsListening = (): boolean => host.isCurrentlyListening();
    listenerHost.fTargetChunk = (): number => host.getCurrentChunk();
    listenerHost.fTotalChunks = (): number => host.getTotalChunks();
    listenerHost.fDescribe = (reqId: string): string => TtsListenerBinder.buildProgressLine(host, reqId);
    listenerHost.fStartArrived = (sampleRate: number): void => {
      host.markStart();
      host.startPcmRenderer(sampleRate > 0 ? sampleRate : 16000);
    };
    listenerHost.fNotify = (): void => host.notifyState();
    listenerHost.fReplay = (): void => { host.stopThenReplay(); };
    listenerHost.fSettle = (trigger: string): void => host.settleStopping(trigger);
    listenerHost.fSynthError = (reqId: string, code: number): void => host.handleSynthError(reqId, code);
    listenerHost.fPcmData = (_reqId: string, audioData: ArrayBuffer): void => { host.pushPcmData(audioData); };
    listenerHost.fPcmSynthDone = (_reqId: string): void => { host.markPcmSynthesisComplete(); };
    return createTTSListener(listenerHost);
  }

  static buildProgressLine(host: TtsListenerBinderHost, reqId: string): string {
    const chunk: number = host.getCurrentChunk();
    const total: number = host.getTotalChunks();
    const txt: string = host.currentChunkText();
    const r: ProgressReport = describeProgress({ reqId: reqId, chunk: chunk,
      totalChunks: total, chars: txt.length, elapsedMs: host.elapsedMs(), speed: host.getSpeed() });
    return `${r.line} head="${txt.substring(0, 16).replace(/\s+/g, '')}"`;
  }

  static handleSynthError(host: TtsListenerBinderHost, reqId: string, code: number): void {
    host.setErrorRetryCount(host.getErrorRetryCount() + 1);
    if (host.getErrorRetryCount() <= MAX_ERROR_RETRY) {
      FileLogger.getInstance().logCritical(TAG,
        `[onError] retry ${host.getErrorRetryCount()}/${MAX_ERROR_RETRY} chunk=${host.getCurrentChunk()}/${host.getTotalChunks()}`);
      host.retryThenSpeak();
      return;
    }
    FileLogger.getInstance().logCritical(TAG,
      `[onError] give up after ${MAX_ERROR_RETRY} retries chunk=${host.getCurrentChunk()}/${host.getTotalChunks()} code=${code}`);
    host.setErrorRetryCount(0);
    host.pause();
    host.abort(`合成失败 code=${code}`);
  }
}
