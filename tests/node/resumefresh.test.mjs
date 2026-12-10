// 暂停后继续播放：一律全量重置（2026-12-07 需求）
// 用户暂停、播控/音频打断、后台、看门狗放弃都只是「暂停」，恢复必须重建整链：
// 系统/在线引擎、预取缓存、预备播放器、PCM、看门狗、预读队列、状态机全部归零；
// 章节与 targetChunk 是阅读位置，保留。
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..', '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
const mgr = read('modules/playback-adapter/src/main/ets/TTSManager.ets');
const rec = read('modules/playback-adapter/src/main/ets/TtsRecovery.ets');

function slice(src, from, to) {
  const a = src.indexOf(from);
  const b = a < 0 ? -1 : src.indexOf(to, a);
  expect(a >= 0 && b > a).assertTrue();
  return src.slice(a, b);
}

describe('resume after any pause resets everything', () => {
  it('all_pause_sources_mark_fresh_start', () => {
    const pause = slice(mgr, '  pause(): void {', '  /** 只停不暂停');
    expect(pause.includes('this.needsFreshStart = true')).assertTrue();
    const bg = slice(mgr, '  async onAppBackground(): Promise<void> {', '  /** startWatchdog 覆盖');
    expect(bg.includes('this.needsFreshStart = true')).assertTrue();
    const giveUp = slice(mgr, '  onStartGiveUp(): void {', '  /** TtsRecoveryHost');
    expect(giveUp.split('this.needsFreshStart = true').length - 1).assertEqual(2);
  });

  it('speak_target_chunk_consumes_flag_before_speak', () => {
    const stc = slice(mgr, '  speakTargetChunk(): void {', '  private doSpeak(): void {');
    const fresh = stc.indexOf('this.recovery.freshStart(');
    const speak = stc.indexOf('this.doSpeak()');
    expect(fresh > 0 && speak > fresh).assertTrue();
    expect(stc.includes('this.needsFreshStart = false')).assertTrue();
  });

  it('recreate_engine_resets_engine_cache_player_and_timers', () => {
    const re = slice(mgr, '  async recreateEngine(): Promise<void> {', '  /** 停+（可选）读的统一入口');
    for (const call of ['this.pcm.stop()', 'this.watchdog.reset()', 'this.preload.clear()',
      'this.online.dispose()', 'this.engine.shutdown()', 'await this.init()']) {
      expect(re.includes(call)).assertTrue();
    }
    // 旧的在线分支「只 reread、不重建」必须彻底移除
    expect(re.includes('onlineReread')).assertFalse();
  });

  it('online_pause_leaves_state_idle', () => {
    // 在线通道没有引擎 onStop，停稳协议不推进状态机：暂停后必须显式归位，
    // 否则播控仍报「播放中」，系统还会补一条 pause 过来，用户点继续像是没反应。
    const pause = slice(mgr, "  private pauseInternal(source: 'user' | 'system'): void {", '  /** 只停不暂停');
    expect(pause.includes('this.machine.markIdle()')).assertTrue();
    expect(pause.includes('!this.engine')).assertTrue();
  });

  it('fresh_start_reuses_rebuild_chain_and_keeps_position', () => {
    const fresh = slice(rec, '  async freshStart(reason: string)', '  async onAppBackground()');
    expect(fresh.includes('return this.rebuildThenReread(reason, false)')).assertTrue();
    // 重建链路靠 targetChunk 定位，不重置阅读位置
    const rebuild = slice(rec, '  async rebuildThenReread(', '  async freshStart(');
    expect(rebuild.includes('const token: number = this.host.getCurrentChunk()')).assertTrue();
  });
});
