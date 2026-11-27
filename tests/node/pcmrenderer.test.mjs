// PcmAudioRenderer 生命周期：finish 不在 writeData 回调内执行、start/stop 竞态释放
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const mod = loadEtsModule(path.join(here, '..', '..', 'modules/playback-tts/src/main/ets/PcmAudioRenderer.ets'));
const { PcmAudioRenderer } = mod;

const tick = () => new Promise((r) => setTimeout(r, 0));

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
    // 44100Hz 单声道 S16LE = 88.2 bytes/ms；若误用 16k 常量会得到 5ms
    expect(p.getPlayedMs()).assertEqual(1);
  });

  it('pcm_renderer_attachDetachOnStartAndStop', 0, async () => {
    const fake = fakeRenderer();
    let attaches = 0;
    let detaches = 0;
    const port = { attach: () => { attaches++; }, detach: () => { detaches++; } };
    const p = new PcmAudioRenderer(16000, 1, 2, () => {}, async () => fake, port);
    await p.start();
    expect(attaches).assertEqual(1);
    p.stop();
    expect(detaches).assertEqual(1);
  });

  it('pcm_renderer_finishWaitsForDrain', 0, async () => {
    const fake = fakeRenderer();
    let releaseDrain;
    fake.drain = () => new Promise((resolve) => { releaseDrain = resolve; });
    let finished = 0;
    const p = new PcmAudioRenderer(16000, 1, 2, () => { finished++; }, async () => fake);
    await p.start();
    p.push(pcm(4));
    p.markSynthesisComplete();
    fake.writer(new ArrayBuffer(4));
    await tick();
    expect(finished).assertEqual(0); // drain 未完成不能推进下一段，避免尾音重叠
    releaseDrain();
    await tick();
    expect(finished).assertEqual(1);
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
    // writeData 回调内不允许调 drain/speak；完成通知必须延后到回调外
    expect(finished).assertEqual(0);
    await tick();
    expect(finished).assertEqual(1);
    expect(fake.drained).assertEqual(1);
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
