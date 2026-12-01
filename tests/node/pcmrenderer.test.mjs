// PcmAudioRenderer 生命周期（v2.3.22 起：整段听书复用一条流；段边界 beginChunk 不重建）
// - 段完成 = 合成完成 + 队列空，不再 drain/停流
// - 暂停 stop(false)：5ms 淡出后停；整章收尾 stop(true)：先 drain 再停
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const mod = loadEtsModule(path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/PcmAudioRenderer.ets'));
const { PcmAudioRenderer } = mod;

const tick = (ms = 0) => new Promise((r) => setTimeout(r, ms));

function fakeRenderer() {
  return {
    writer: null,
    started: 0,
    stopped: 0,
    released: 0,
    drained: 0,
    on(event, cb) { if (event === 'writeData') this.writer = cb; },
    async start() { this.started++; },
    async stop() { this.stopped++; },
    async release() { this.released++; },
    async drain() { this.drained++; },
  };
}

function pcm(n) {
  const b = new Uint8Array(n);
  b.fill(1);
  return b.buffer;
}

describe('PcmAudioRendererLifecycleTest', () => {
  it('pcm_renderer_startUsesActualSampleRate', 0, async () => {
    const fake = fakeRenderer();
    let usedRate = 0;
    const p = new PcmAudioRenderer(16000, 1, 2, () => {}, async (rate) => { usedRate = rate; return fake; });
    await p.start(44100);
    expect(usedRate).assertEqual(44100);
    p.push(pcm(176));
    fake.writer(new ArrayBuffer(88));
    fake.writer(new ArrayBuffer(88));
    expect(p.getPlayedMs()).assertEqual(1);
  });

  it('pcm_renderer_attachOnStart_detachOnHardStop', 0, async () => {
    const fake = fakeRenderer();
    let attaches = 0;
    let detaches = 0;
    const port = { attach: () => { attaches++; }, detach: () => { detaches++; } };
    const p = new PcmAudioRenderer(16000, 1, 2, () => {}, async () => fake, port);
    await p.start();
    expect(attaches).assertEqual(1);
    p.stop();
    await tick(80);
    expect(detaches).assertEqual(1);
  });

  it('pcm_renderer_chunkDoneWithoutDrain_keepsStream', 0, async () => {
    const fake = fakeRenderer();
    let finished = 0;
    const p = new PcmAudioRenderer(16000, 1, 2, () => { finished++; }, async () => fake);
    await p.start();
    p.push(pcm(4));
    p.markSynthesisComplete();
    fake.writer(new ArrayBuffer(4));
    await tick();
    expect(finished).assertEqual(1);
    expect(fake.drained).assertEqual(0); // 段边界不再 drain
    expect(fake.started).assertEqual(1);
    expect(fake.released).assertEqual(0); // 流继续活着
  });

  it('pcm_renderer_reusesStreamAcrossChunks', 0, async () => {
    const fake = fakeRenderer();
    const done = [];
    const p = new PcmAudioRenderer(16000, 1, 2, () => { done.push(1); }, async () => fake);
    await p.start();
    for (let i = 0; i < 3; i++) {
      p.beginChunk();
      p.push(pcm(4));
      p.markSynthesisComplete();
      fake.writer(new ArrayBuffer(4));
      await tick();
    }
    expect(done.length).assertEqual(3);
    expect(fake.started).assertEqual(1);
    expect(fake.released).assertEqual(0);
    expect(fake.stopped).assertEqual(0);
  });

  it('pcm_renderer_finishDeferredOutsideWriteData', 0, async () => {
    const fake = fakeRenderer();
    let finished = 0;
    const p = new PcmAudioRenderer(16000, 1, 2, () => { finished++; }, async () => fake);
    await p.start();
    p.push(pcm(4));
    p.markSynthesisComplete();
    const buf = new ArrayBuffer(4);
    fake.writer(buf);
    // writeData 回调内不允许推进；完成通知必须延后到回调外
    expect(finished).assertEqual(0);
    await tick();
    expect(finished).assertEqual(1);
  });

  it('pcm_renderer_stopWithDrain_releasesAfterDrain', 0, async () => {
    const fake = fakeRenderer();
    let detaches = 0;
    let releaseDrain;
    fake.drain = () => new Promise((resolve) => { releaseDrain = resolve; });
    const port = { attach: () => {}, detach: () => { detaches++; } };
    const p = new PcmAudioRenderer(16000, 1, 2, () => {}, async () => fake, port);
    await p.start();
    p.stop(true);
    expect(fake.released).assertEqual(0);
    expect(detaches).assertEqual(0);
    releaseDrain();
    await tick(10);
    expect(fake.released).assertEqual(1);
    expect(detaches).assertEqual(1);
  });

  it('pcm_renderer_stopFadesOutThenStops', 0, async () => {
    const fake = fakeRenderer();
    const p = new PcmAudioRenderer(16000, 1, 2, () => {}, async () => fake);
    await p.start();
    p.push(pcm(640)); // 20ms 音频
    fake.writer(new ArrayBuffer(640));
    p.stop();
    const buf = new Uint8Array(640);
    buf.fill(9);
    fake.writer(buf.buffer);
    // 淡出后尾部必须是 0，而不是残留波形
    expect(buf[639]).assertEqual(0);
    await tick(80);
    expect(fake.released).assertEqual(1);
  });

  it('pcm_renderer_stopDuringCreateReleasesWithoutStart', 0, async () => {
    const fake = fakeRenderer();
    let resolveFactory;
    const pending = new Promise((resolve) => { resolveFactory = resolve; });
    const p = new PcmAudioRenderer(16000, 1, 2, () => {}, () => pending);
    const starting = p.start();
    p.stop();
    resolveFactory(fake);
    await starting;
    expect(fake.released).assertEqual(1);
    expect(fake.started).assertEqual(0);
  });

  it('pcm_renderer_startFailureReleases', 0, async () => {
    const fake = fakeRenderer();
    fake.start = async () => { throw new Error('boom'); };
    const p = new PcmAudioRenderer(16000, 1, 2, () => {}, async () => fake);
    let failed = false;
    try { await p.start(); } catch (e) { failed = true; }
    expect(failed).assertTrue();
    expect(fake.released).assertEqual(1);
  });

  it('pcm_renderer_stoppedWriterFillsSilence', 0, async () => {
    const fake = fakeRenderer();
    const p = new PcmAudioRenderer(16000, 1, 2, () => {}, async () => fake);
    await p.start();
    p.stop();
    const buf = new Uint8Array(4);
    buf.fill(7);
    fake.writer(buf.buffer);
    expect(buf[0]).assertEqual(0);
    expect(buf[3]).assertEqual(0);
  });
});

describe('PcmAudioRendererDiagnosticsTest', () => {
  it('pcm_renderer_countsUnderrunBytes', 0, async () => {
    const fake = fakeRenderer();
    const p = new PcmAudioRenderer(16000, 1, 2, () => {}, async () => fake);
    await p.start();
    p.push(pcm(10));
    fake.writer(new ArrayBuffer(100)); // 只给了 10 字节，其余补零
    expect(p.getUnderrunBytes()).assertEqual(90);
    expect(p.getQueuedBytes()).assertEqual(0);
  });

  it('pcm_renderer_fadeOutEndsAtZero', 0, async () => {
    const fake = fakeRenderer();
    const p = new PcmAudioRenderer(16000, 1, 2, () => {}, async () => fake);
    await p.start();
    const samples = new Uint8Array(640);
    samples.fill(0x10); // 非零波形
    p.push(samples.buffer);
    fake.writer(new ArrayBuffer(640));
    p.stop();
    const out = new Uint8Array(640);
    out.fill(0x10);
    fake.writer(out.buffer);
    expect(out[639]).assertEqual(0);       // 尾部必须归零
    expect(out[0] < 0x10 || out[0] === 0).assertTrue(); // 起点已被衰减
    await tick(80);
  });
});
