import { TTSManager, TtsMachineState } from '../../../modules/playback-adapter/src/main/ets/TTSManager';
import { describe, it, expect } from 'hypium';

function sleep(ms: number): Promise<void> {
  return new Promise<void>((resolve) => { setTimeout(() => { resolve(); }, ms); });
}

function makeEngine(speaks: string[], stops: number[]): object {
  return {
    speak: (t: string): void => { speaks.push(t); },
    stop: (): void => { stops.push(1); },
    shutdown: (): void => {},
    setListener: (): void => {},
  };
}

describe('TimelineRegressionTest', () => {
  it('clearDuringStopping_keepsSettleWindow_readsNewPageFromFirstChunk', 0, async () => {
    // 审计A2/B1：pause()+clear()+speak() 链条里，clear 若把状态硬压回 IDLE，
    // 新请求会立刻 doSpeak，旧请求 11~50ms 后到的 onComplete 就会被当成"新请求读完"→ 跳首段。
    const tts = TTSManager.getInstance();
    tts.shutdown();
    const speaks: string[] = [];
    const stops: number[] = [];
    tts.engine = makeEngine(speaks, stops);
    tts.speak('旧页第一段\n旧页第二段');
    expect(1).assertEqual(speaks.length);
    expect(TtsMachineState.SPEAKING).assertEqual(tts.getMachineState());
    tts.pause();
    expect(TtsMachineState.STOPPING).assertEqual(tts.getMachineState());
    tts.clear();
    // 核心断言：停稳窗口必须还在（旧实现这里会变 IDLE）
    expect(TtsMachineState.STOPPING).assertEqual(tts.getMachineState());
    tts.speak('新页第一段\n新页第二段');
    expect(1).assertEqual(speaks.length); // 窗口内不得抢跑
    await sleep(400);
    expect(2).assertEqual(speaks.length); // 停稳后读新页第 0 段
    expect('新页第一段').assertEqual(speaks[1]);
    expect(0).assertEqual(tts.getCurrentChunk());
    tts.shutdown();
    tts.clear();
  });

  it('onError_retriesSameChunk_thenAbortsInsteadOfSkipping', 0, async () => {
    // 审计A3：错误≠读完。旧实现 onError 直接 targetChunk++ 会把整段内容静默吞掉。
    const tts = TTSManager.getInstance();
    tts.shutdown();
    const speaks: string[] = [];
    const stops: number[] = [];
    tts.engine = makeEngine(speaks, stops);
    let aborted = false;
    tts.onAbort((reason: string): void => { aborted = reason.length > 0; });
    const listener = tts.createListener();
    tts.speak('一段内容');
    expect(1).assertEqual(speaks.length);
    listener.onError(tts.requestId, 1001, 'network');
    await sleep(400);
    expect(2).assertEqual(speaks.length); // 重试
    expect('一段内容').assertEqual(speaks[1]); // 还是同一段，没跳段
    expect(0).assertEqual(tts.getCurrentChunk());
    listener.onError(tts.requestId, 1001, 'network');
    await sleep(400);
    expect(3).assertEqual(speaks.length); // 第二次重试
    expect(0).assertEqual(tts.getCurrentChunk());
    listener.onError(tts.requestId, 1001, 'network'); // 超上限 → 放弃
    await sleep(60);
    expect(true).assertEqual(aborted);
    expect(false).assertEqual(tts.isCurrentlyListening());
    tts.onAbort((): void => {});
    tts.shutdown();
    tts.clear();
  });

  it('onError_staleReqId_ignored', 0, async () => {
    // 审计A3：旧请求的迟到错误不能算到当前段头上
    const tts = TTSManager.getInstance();
    tts.shutdown();
    const speaks: string[] = [];
    const stops: number[] = [];
    tts.engine = makeEngine(speaks, stops);
    let aborted = false;
    tts.onAbort((): void => { aborted = true; });
    const listener = tts.createListener();
    tts.speak('当前段');
    listener.onError('stale-request-id', 1001, 'old');
    await sleep(80);
    expect(1).assertEqual(speaks.length); // 没有触发重读
    expect(0).assertEqual(tts.getCurrentChunk());
    expect(false).assertEqual(aborted);
    tts.onAbort((): void => {});
    tts.shutdown();
    tts.clear();
  });

  it('resume_withoutContent_staysPausedNotFakePlaying', 0, () => {
    // 审计A8：早退前不能留 isListening=true 的假播态
    const tts = TTSManager.getInstance();
    tts.shutdown();
    tts.clear();
    tts.resume();
    expect(false).assertEqual(tts.isCurrentlyListening());
    expect(TtsMachineState.IDLE).assertEqual(tts.getMachineState());
    tts.shutdown();
    tts.clear();
  });

  it('progressWatchdog_noAdvance_firstEscalationRereadsSameChunk', 0, async () => {
    // 审计B1：onStart 之后死寂（14号事故形态）由推进看门狗接管；一级响应=重读当前段
    const tts = TTSManager.getInstance();
    tts.shutdown();
    const speaks: string[] = [];
    const stops: number[] = [];
    tts.engine = makeEngine(speaks, stops);
    tts.speak('长段落内容');
    expect(1).assertEqual(speaks.length);
    tts.watchdog.markChunk(10);
    tts.watchdog['lastChunkStartTs'] = Date.now() - 120000; // 远超 60s 下限预算
    tts.watchdog.checkNow();
    expect(1).assertEqual(tts.watchdog['progressEscalation']);
    await sleep(400);
    expect(2).assertEqual(speaks.length); // 重读同一段
    expect('长段落内容').assertEqual(speaks[1]);
    expect(0).assertEqual(tts.getCurrentChunk());
    tts.shutdown();
    tts.clear();
  });

  it('speakPreloaded_tokenMismatch_rejectsAndClearsQueue', 0, () => {
    // 审计A4：预读队列带「章:页」令牌，翻页/换章后的陈旧队列必须被拒绝
    const tts = TTSManager.getInstance();
    tts.shutdown();
    tts.clear();
    tts.preloadNextChunksWithToken('下一页内容', '3:7');
    const rejected = tts.speakPreloadedWithToken('3:8');
    expect(false).assertEqual(rejected);
    expect(false).assertEqual(tts.hasContent());
    tts.preloadNextChunksWithToken('下一页内容', '3:8');
    const accepted = tts.speakPreloadedWithToken('3:8');
    expect(true).assertEqual(accepted);
    expect(true).assertEqual(tts.hasContent());
    tts.shutdown();
    tts.clear();
  });
});
