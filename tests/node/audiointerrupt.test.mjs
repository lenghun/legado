// 系统音频中断后自动恢复：来电/播报发 STOP 不补 RESUME，必须自己探测焦点再续读。
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
const {
  InterruptHintKind, InterruptActionKind, AUTO_RESUME_DELAYS_MS, AUTO_RESUME_MAX_DURATION_MS,
  interruptRetryDelayMs, AudioInterruptFlow,
} = loadEtsModule(path.join(here, '..', '..', 'modules/playback-core/src/main/ets/AudioInterruptFlow.ets'));

describe('audio interrupt auto resume', () => {
  it('stop_while_playing_starts_watch_not_silent_pause', 0, () => {
    const flow = new AudioInterruptFlow();
    const a = flow.onSystemHint(InterruptHintKind.STOP, true, 1000);
    expect(a.kind).assertEqual(InterruptActionKind.PAUSE_WATCH);
    expect(a.delayMs).assertEqual(1500);
    expect(flow.isWatching()).assertTrue();
  });

  it('pause_while_idle_does_not_watch', 0, () => {
    const flow = new AudioInterruptFlow();
    const a = flow.onSystemHint(InterruptHintKind.PAUSE, false, 1000);
    expect(a.kind).assertEqual(InterruptActionKind.PAUSE_ONLY);
    expect(flow.isWatching()).assertFalse();
  });

  it('duck_and_unduck_are_volume_only', 0, () => {
    const flow = new AudioInterruptFlow();
    expect(flow.onSystemHint(InterruptHintKind.DUCK, true, 0).kind).assertEqual(InterruptActionKind.IGNORE);
    expect(flow.onSystemHint(InterruptHintKind.UNDUCK, true, 0).kind).assertEqual(InterruptActionKind.IGNORE);
    expect(flow.isWatching()).assertFalse();
  });

  it('resume_hint_cancels_watch_and_reads_now', 0, () => {
    const flow = new AudioInterruptFlow();
    flow.onSystemHint(InterruptHintKind.PAUSE, true, 0);
    const a = flow.onSystemHint(InterruptHintKind.RESUME, false, 500);
    expect(a.kind).assertEqual(InterruptActionKind.RESUME_NOW);
    expect(flow.isWatching()).assertFalse();
  });

  it('resume_hint_without_watch_is_ignored', 0, () => {
    const flow = new AudioInterruptFlow();
    expect(flow.onSystemHint(InterruptHintKind.RESUME, false, 0).kind).assertEqual(InterruptActionKind.IGNORE);
  });

  it('busy_probe_retries_with_backoff_and_caps_delay', 0, () => {
    const flow = new AudioInterruptFlow();
    flow.onSystemHint(InterruptHintKind.STOP, true, 0);
    const delays = [];
    for (let i = 0; i < 9; i++) {
      const a = flow.onProbeResult(false, 1000 + i * 1000);
      expect(a.kind).assertEqual(InterruptActionKind.RETRY_WATCH);
      delays.push(a.delayMs);
    }
    expect(delays[0]).assertEqual(2500);
    expect(delays[1]).assertEqual(4000);
    expect(delays[5]).assertEqual(AUTO_RESUME_DELAYS_MS[AUTO_RESUME_DELAYS_MS.length - 1]);
    expect(delays[8]).assertEqual(AUTO_RESUME_DELAYS_MS[AUTO_RESUME_DELAYS_MS.length - 1]);
  });

  it('granted_probe_resumes_once', 0, () => {
    const flow = new AudioInterruptFlow();
    flow.onSystemHint(InterruptHintKind.STOP, true, 0);
    expect(flow.onProbeResult(true, 1500).kind).assertEqual(InterruptActionKind.RESUME_NOW);
    expect(flow.onProbeResult(true, 3000).kind).assertEqual(InterruptActionKind.IGNORE);
  });

  it('watch_expires_after_15_minutes', 0, () => {
    const flow = new AudioInterruptFlow();
    flow.onSystemHint(InterruptHintKind.STOP, true, 0);
    const a = flow.onProbeResult(false, AUTO_RESUME_MAX_DURATION_MS);
    expect(a.kind).assertEqual(InterruptActionKind.GIVE_UP);
    expect(flow.isWatching()).assertFalse();
  });

  it('user_cancel_stops_auto_resume', 0, () => {
    const flow = new AudioInterruptFlow();
    flow.onSystemHint(InterruptHintKind.STOP, true, 0);
    flow.cancel();
    expect(flow.isWatching()).assertFalse();
    expect(flow.onProbeResult(true, 1500).kind).assertEqual(InterruptActionKind.IGNORE);
  });

  it('retry_delay_first_attempt_is_1_5s', 0, () => {
    expect(interruptRetryDelayMs(0)).assertEqual(1500);
    expect(interruptRetryDelayMs(1)).assertEqual(2500);
    expect(interruptRetryDelayMs(-3)).assertEqual(1500);
  });
});

describe('wiring of system interrupt to auto resume', () => {
  const handler = read('modules/playback-adapter/src/main/ets/AudioInterruptHandler.ets');
  const mgr = read('modules/playback-adapter/src/main/ets/TTSManager.ets');
  const resume = read('modules/playback-adapter/src/main/ets/TtsInterruptResume.ets');
  const session = read('modules/playback-adapter/src/main/ets/AVSessionManager.ets');

  it('handler_forwards_pause_stop_resume_to_manager', 0, () => {
    expect(handler.includes('this.tts.handleSystemInterrupt(')).assertTrue();
    expect(handler.includes('case audio.InterruptHint.INTERRUPT_HINT_STOP:')).assertTrue();
    // STOP 不能再被当作「永不恢复」：必须同样交给 manager 决策。
    const stop = handler.slice(handler.indexOf('case audio.InterruptHint.INTERRUPT_HINT_STOP:'),
      handler.indexOf('case audio.InterruptHint.INTERRUPT_HINT_DUCK:'));
    expect(stop.includes('handleSystemInterrupt')).assertTrue();
  });

  it('manager_delegates_to_resume_controller', 0, () => {
    expect(mgr.includes('handleSystemInterrupt(hint: InterruptHintKind): void { this.interrupt.handle(hint); }')).assertTrue();
    expect(mgr.includes('this.interrupt.cancel()')).assertTrue();
    const userResume = mgr.slice(mgr.indexOf('  resume(): void {'), mgr.indexOf('  next(): void {'));
    expect(userResume.includes('this.interrupt.cancel()')).assertTrue();
  });

  it('resume_controller_uses_flow_probe_and_full_reset', 0, () => {
    expect(resume.includes('new AudioInterruptFlow()')).assertTrue();
    expect(resume.includes('this.probe.probe()')).assertTrue();
    expect(resume.includes('[autoResume]')).assertTrue();
    expect(resume.includes('this.host.resume()')).assertTrue();
    expect(resume.includes("this.timers.after('autoResume'")).assertTrue();
  });

  it('pause_does_not_detach_pcm_interrupt_listener', 0, () => {
    expect(session.includes('detach(this.focusRenderer)')).assertTrue();
  });
});

describe('online AVPlayer paused is a system interrupt', () => {
  const engine = read('modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets');
  const bridge = read('modules/playback-adapter/src/main/ets/TtsOnlineBridge.ets');
  const mgr = read('modules/playback-adapter/src/main/ets/TTSManager.ets');
  const pcm = read('modules/playback-adapter/src/main/ets/PcmAudioRenderer.ets');
  const handler = read('modules/playback-adapter/src/main/ets/AudioInterruptHandler.ets');

  it('online_player_paused_reaches_manager', 0, () => {
    const pausedAt = engine.indexOf("if (state === 'paused')");
    const paused = engine.slice(pausedAt, engine.indexOf("if (state === 'initialized')", pausedAt));
    expect(paused.includes('this.host.onSystemPaused(this.reqId)')).assertTrue();
    expect(bridge.includes('onSystemInterruptStop(): void')).assertTrue();
    expect(bridge.includes('bridge.fPaused = (reqId: string)')).assertTrue();
    const wire = mgr.slice(mgr.indexOf('private wireOnline(): void {'), mgr.indexOf('private chunkLimit()'));
    expect(wire.includes('h.fStop')).assertTrue();
    expect(wire.includes('InterruptHintKind.STOP')).assertTrue();
  });

  it('one_stream_stop_does_not_detach_other_listeners', 0, () => {
    expect(handler.includes('this.renderers.push(renderer)')).assertTrue();
    expect(handler.includes('this.renderers.splice(idx, 1)')).assertTrue();
    expect(pcm.includes('this.interrupts.detach(r)')).assertTrue();
  });
});
