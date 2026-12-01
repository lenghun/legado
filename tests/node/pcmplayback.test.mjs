// PCM 自渲染：完成判定由队列决定，不由 onComplete 决定
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const flow = loadEtsModule(path.join(here, '..', '..', 'modules/playback-core/src/main/ets/TtsPcmPlaybackFlow.ets'));
const listenerMod = loadEtsModule(path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/TTSListenerFactory.ets'));

const { PcmPlaybackBuffer, pcmBytesPerMs, playedMs } = flow;
const { createTTSListener, ListenerHost } = listenerMod;

function bytes(n, fill = 1) {
  const b = new Uint8Array(n);
  b.fill(fill);
  return b.buffer;
}

function pcmHost() {
  const h = new ListenerHost();
  h.fRequestId = () => 'r1';
  h.fState = () => 'SPEAKING';
  h.fIsListening = () => true;
  return h;
}

describe('PcmPlaybackBufferTest', () => {
  it('pcm_queueTakeSplitsAcrossChunks', 0, () => {
    const b = new PcmPlaybackBuffer();
    b.push(bytes(4, 1));
    b.push(bytes(4, 2));
    const first = b.take(6);
    expect(first.length).assertEqual(6);
    expect(b.getQueuedBytes()).assertEqual(2);
    expect(b.getPlayedBytes()).assertEqual(6);
    const second = b.take(6);
    expect(second.length).assertEqual(2);
    expect(b.getQueuedBytes()).assertEqual(0);
    expect(b.getPlayedBytes()).assertEqual(8);
  });

  it('pcm_notFinishedUntilSynthesisDoneAndQueueEmpty', 0, () => {
    const b = new PcmPlaybackBuffer();
    b.push(bytes(10));
    expect(b.checkFinished()).assertFalse(); // 还有数据没播
    b.take(10);
    expect(b.checkFinished()).assertFalse(); // 数据播完了，但合成还没宣布给完
    b.markSynthesisComplete();
    expect(b.checkFinished()).assertTrue();  // 合成完成 + 队列空 = 真正播完
    expect(b.checkFinished()).assertTrue();  // 幂等
  });

  it('pcm_emptyDataDoesNotAdvanceOrFinish', 0, () => {
    const b = new PcmPlaybackBuffer();
    b.push(bytes(0));
    expect(b.getQueuedBytes()).assertEqual(0);
    expect(b.checkFinished()).assertFalse();
  });

  it('pcm_playedMsUsesRealBytesNotTextLength', 0, () => {
    const perMs = pcmBytesPerMs(16000, 1, 2);
    expect(perMs).assertEqual(32);
    expect(playedMs(3200, perMs)).assertEqual(100);
    expect(playedMs(100, 0)).assertEqual(0);
  });

  it('pcm_resetDropsUnplayedData', 0, () => {
    const b = new PcmPlaybackBuffer();
    b.push(bytes(8));
    b.take(2);
    b.reset();
    expect(b.getQueuedBytes()).assertEqual(0);
    expect(b.getPlayedBytes()).assertEqual(0);
    b.markSynthesisComplete();
    expect(b.checkFinished()).assertTrue();
  });
});

describe('PcmListenerContractTest', () => {
  it('pcm_onCompleteType1DoesNotAdvance', 0, () => {
    const h = pcmHost();
    let advances = 0;
    h.fAdvance = () => { advances++; };
    const l = createTTSListener(h);
    l.onComplete('r1', { type: 1 }); // 系统 stop 序列里也会给这个
    expect(advances).assertEqual(0);
  });

  it('pcm_onCompleteType0MarksSynthesisComplete', 0, () => {
    const h = pcmHost();
    let synthDone = 0;
    h.fPcmSynthDone = () => { synthDone++; };
    const l = createTTSListener(h);
    l.onComplete('r1', { type: 0 });
    expect(synthDone).assertEqual(1);
  });

  it('pcm_staleOnCompleteType0DoesNotMarkSynthesisComplete', 0, () => {
    const h = pcmHost();
    let synthDone = 0;
    h.fPcmSynthDone = () => { synthDone++; };
    const l = createTTSListener(h);
    l.onComplete('stale', { type: 0 }); // 旧段的"合成给完"不得作用到当前段
    expect(synthDone).assertEqual(0);
    l.onComplete('r1', { type: 0 });
    expect(synthDone).assertEqual(1);
  });

  it('pcm_onDataForwardedOnlyForCurrentRequest', 0, () => {
    const h = pcmHost();
    const got = [];
    h.fPcmData = (reqId, data) => { got.push(reqId + ':' + data.byteLength); };
    const l = createTTSListener(h);
    l.onData('r1', bytes(4), {});
    l.onData('stale', bytes(8), {});
    expect(got.length).assertEqual(1);
    expect(got[0]).assertEqual('r1:4');
  });

  it('pcm_onCompleteType1DoesNotMarkSynthesisComplete', 0, () => {
    const h = pcmHost();
    let synthDone = 0;
    h.fPcmSynthDone = () => { synthDone++; };
    const l = createTTSListener(h);
    l.onComplete('r1', { type: 1 });
    expect(synthDone).assertEqual(0);
  });
});

describe('PcmPlaybackBufferAlignmentTest', () => {
  it('pcm_oddBytePush_carriesHalfSampleAcrossChunks', 0, () => {
    const b = new PcmPlaybackBuffer();
    b.push(bytes(3, 1));            // 3 字节：留 1 字节 carry
    expect(b.getQueuedBytes()).assertEqual(2);
    b.push(bytes(3, 2));            // carry + 3 = 4 字节，补齐为完整样本
    expect(b.getQueuedBytes()).assertEqual(6);
    const out = b.take(6);
    expect(Array.from(out).join(',')).assertEqual('1,1,1,2,2,2');
  });
});
