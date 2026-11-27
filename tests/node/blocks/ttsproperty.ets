// ttsproperty block — TTS 三态机的性质测试（穷举 + 随机 + 模型对拍）
//
// 为什么不是又一组例子：例子只能证明"这几种走法对"，证明不了"任何走法都不会进非法态"。
// 这里用三种手段：
//   1) 纯函数穷举：reduceTtsState / dispatchCallback / shouldEnterStopping 的输入空间很小，
//      直接把 3 状态 × 4 事件、3 × 2 回调 × 2 收听位、3 × 2 引擎位全部跑一遍，与独立规格表对拍；
//   2) 显式状态探索：TtsMachine 的 6 种操作，枚举长度 ≤5 的全部操作序列（9331 条），与参考模型逐步对拍；
//   3) 随机长序列：固定种子 LCG，300×150 步，断言不变式（状态闭包/pending 清空/停稳幂等）。
import { describe, it, expect } from 'hypium';
import {
  TtsState, TtsEvent, TtsMachine,
  reduceTtsState, dispatchCallback, shouldEnterStopping, CallbackDispatch, RequestStopDecision,
} from '../../../modules/playback-core/src/main/ets/TTSStateMachineFlow';

const STATES: TtsState[] = [TtsState.IDLE, TtsState.SPEAKING, TtsState.STOPPING];
const EVENTS: TtsEvent[] = [TtsEvent.SPEAK_START, TtsEvent.STOP_REQUEST, TtsEvent.STOP_SETTLE, TtsEvent.RESET];
const CALLBACKS: string[] = ['onComplete', 'onStop'];

function isState(v: string): boolean {
  return v === TtsState.IDLE || v === TtsState.SPEAKING || v === TtsState.STOPPING;
}

/** 独立规格：状态迁移表（与实现分开写，避免"用实现验证实现"） */
function specReduce(state: TtsState, event: TtsEvent): TtsState {
  if (event === TtsEvent.SPEAK_START) { return TtsState.SPEAKING; }
  if (event === TtsEvent.STOP_REQUEST) { return TtsState.STOPPING; }
  if (event === TtsEvent.STOP_SETTLE) { return TtsState.IDLE; }
  if (event === TtsEvent.RESET) { return TtsState.IDLE; }
  return state;
}

/** 独立规格：回调分发（只表达语义，不复制实现的分支顺序） */
function specDispatch(state: TtsState, cb: string, listening: boolean): string {
  if (state === TtsState.IDLE) { return 'ignore'; }
  if (state === TtsState.STOPPING) { return cb === 'onStop' ? 'settle' : 'ignore'; }
  if (!listening) { return 'ignore'; }
  return cb === 'onComplete' ? 'advance' : 'replay';
}

/** 独立规格：requestStopThen 是否需要停稳窗口 */
function specNeedStopPhase(state: TtsState, hasEngine: boolean): boolean {
  return hasEngine && state !== TtsState.IDLE;
}

/** 参考模型：状态 + pending 标记，与实现分开维护 */
class ModelMachine {
  state: TtsState = TtsState.IDLE;
  pending: number = -1;

  apply(op: string, arg: number): void {
    if (op === 'speak') { this.state = TtsState.SPEAKING; }
    else if (op === 'idle') { this.state = TtsState.IDLE; }
    else if (op === 'stop') { this.state = TtsState.STOPPING; this.pending = arg; }
    else if (op === 'settle') { this.state = TtsState.IDLE; this.pending = -1; }
    else if (op === 'neutralize') { this.pending = -1; }
    else if (op === 'reset') { this.state = TtsState.IDLE; this.pending = -1; }
  }
}

describe('TTSStateMachinePropertyTest', () => {
  // ===== 1) 纯函数穷举 =====
  it('PROP_reduce_exhaustive_matchesSpec', 0, () => {
    let checked = 0;
    for (const s of STATES) {
      for (const e of EVENTS) {
        const got = reduceTtsState(s, e);
        expect(specReduce(s, e)).assertEqual(got);
        expect(true).assertTrue(isState(got));
        checked++;
      }
    }
    expect(12).assertEqual(checked);
  });

  it('PROP_reduce_isTotalForAllStatesAndEvents', 0, () => {
    // 任意输入都不得返回 undefined / 新状态：这是"状态闭包"不变式
    const produced: string[] = [];
    for (const s of STATES) {
      for (const e of EVENTS) {
        const got = reduceTtsState(s, e);
        if (produced.indexOf(got) < 0) { produced.push(got); }
      }
    }
    expect(3).assertEqual(produced.length);
  });

  it('PROP_dispatch_exhaustive_matchesSpec', 0, () => {
    let checked = 0;
    for (const s of STATES) {
      for (const cb of CALLBACKS) {
        for (const listening of [true, false]) {
          const d: CallbackDispatch = dispatchCallback(s, cb, listening);
          expect(specDispatch(s, cb, listening)).assertEqual(d.action);
          expect(true).assertTrue(d.reason.length > 0);
          checked++;
        }
      }
    }
    expect(12).assertEqual(checked);
  });

  it('PROP_dispatch_idle_alwaysIgnores', 0, () => {
    for (const cb of CALLBACKS) {
      for (const listening of [true, false]) {
        expect('ignore').assertEqual(dispatchCallback(TtsState.IDLE, cb, listening).action);
      }
    }
  });

  it('PROP_shouldEnterStopping_exhaustive_matchesSpec', 0, () => {
    let checked = 0;
    for (const s of STATES) {
      for (const hasEngine of [true, false]) {
        const d: RequestStopDecision = shouldEnterStopping(s, hasEngine);
        expect(specNeedStopPhase(s, hasEngine)).assertEqual(d.needStopPhase);
        expect(true).assertTrue(d.reason.length > 0);
        checked++;
      }
    }
    expect(6).assertEqual(checked);
  });

  // ===== 2) 显式状态探索：长度 ≤5 的全部操作序列，与参考模型对拍 =====
  it('PROP_machine_exhaustiveSequences_matchModel', 0, () => {
    const OPS: string[] = ['speak', 'idle', 'stop', 'settle', 'neutralize', 'reset'];
    const actions: Array<() => void> = [];
    for (let i = 0; i < 6; i++) { actions.push((): void => {}); }

    let sequences = 0;
    let steps = 0;

    const runSequence = (seq: string[]): void => {
      const m = new TtsMachine();
      const model = new ModelMachine();
      for (let i = 0; i < seq.length; i++) {
        const op = seq[i];
        const arg = i % 6;
        if (op === 'speak') { expect(TtsState.SPEAKING).assertEqual(m.markSpeaking()); }
        else if (op === 'idle') { expect(TtsState.IDLE).assertEqual(m.markIdle()); }
        else if (op === 'stop') { expect(TtsState.STOPPING).assertEqual(m.beginStop(actions[arg], 'op' + arg)); }
        else if (op === 'settle') {
          const taken = m.takePending();
          expect(true).assertTrue(taken.action === null || actions.indexOf(taken.action as () => void) >= 0);
        } else if (op === 'neutralize') { m.neutralizePending(); }
        else if (op === 'reset') { m.reset(); }
        model.apply(op, arg);
        expect(model.state).assertEqual(m.getState());
        expect(true).assertTrue(isState(m.getState()));
        steps++;
      }
      // 停稳幂等：settle 后状态必为 IDLE，再来一次不得到非 null
      if (seq.length > 0 && seq[seq.length - 1] === 'settle') {
        expect(TtsState.IDLE).assertEqual(m.getState());
        expect(true).assertTrue(m.takePending().action === null);
        expect(TtsState.IDLE).assertEqual(m.getState());
      }
      sequences++;
    };

    const walk = (prefix: string[], depth: number): void => {
      if (prefix.length > 0) { runSequence(prefix); }
      if (depth === 0) { return; }
      for (const op of OPS) { walk(prefix.concat([op]), depth - 1); }
    };
    walk([], 5);

    expect(9330).assertEqual(sequences);   // Σ_{k=1..5} 6^k
    expect(true).assertTrue(steps > 0);
  });

  it('PROP_machine_deterministic_sameSequenceSameStates', 0, () => {
    // 同样的操作序列跑两遍，状态轨迹必须完全一致（无隐藏状态/时间依赖）
    const runs: string[] = [];
    for (let round = 0; round < 2; round++) {
      const m = new TtsMachine();
      let trace = '';
      for (let i = 0; i < 40; i++) {
        const op = i % 6;
        if (op === 0) { m.markSpeaking(); }
        else if (op === 1) { m.markIdle(); }
        else if (op === 2) { m.beginStop(null, 'n' + i); }
        else if (op === 3) { m.takePending(); }
        else if (op === 4) { m.neutralizePending(); }
        else { m.reset(); }
        trace += m.getState() + '|';
      }
      runs.push(trace);
    }
    expect(runs[0]).assertEqual(runs[1]);
  });

  it('PROP_machine_lastStopWins_afterBackToBackRequests', 0, () => {
    // 快速连翻：STOPPING 期间再次 beginStop，只有最后一次的 action 会在停稳时被执行
    const m = new TtsMachine();
    let first = false;
    let second = false;
    m.markSpeaking();
    m.beginStop((): void => { first = true; }, 'first');
    m.beginStop((): void => { second = true; }, 'second');
    expect(TtsState.STOPPING).assertEqual(m.getState());
    const taken = m.takePending();
    expect(true).assertTrue(taken.action !== null);
    (taken.action as () => void)();
    expect(first).assertFalse();
    expect(second).assertTrue();
    expect(TtsState.IDLE).assertEqual(m.getState());
  });

  it('PROP_machine_neutralizeKeepsStopWindow', 0, () => {
    // neutralize 只清 pending、不动状态：余波窗口仍在，onStop 仍能触发 settle
    const m = new TtsMachine();
    m.markSpeaking();
    m.beginStop((): void => {}, 'x');
    m.neutralizePending();
    expect(TtsState.STOPPING).assertEqual(m.getState());
    expect(true).assertTrue(m.takePending().action === null);
    expect(TtsState.IDLE).assertEqual(m.getState());
  });

  it('PROP_machine_resetAlwaysReturnsIdleAndClearsPending', 0, () => {
    for (const s of STATES) {
      const m = new TtsMachine();
      if (s === TtsState.SPEAKING) { m.markSpeaking(); }
      if (s === TtsState.STOPPING) { m.markSpeaking(); m.beginStop((): void => {}, 'p'); }
      m.reset();
      expect(TtsState.IDLE).assertEqual(m.getState());
      expect(true).assertTrue(m.takePending().action === null);
    }
  });

  // ===== 3) 随机长序列（固定种子，可复现） =====
  it('PROP_machine_randomLongSequences_keepInvariants', 0, () => {
    let seed = 20261125;   // 固定种子：失败可复现，不用 Math.random
    const nextInt = (n: number): number => {
      seed = (seed * 1103515245 + 12345) % 2147483648;
      return seed % n;
    };
    const OPS: string[] = ['speak', 'idle', 'stop', 'settle', 'neutralize', 'reset'];
    let ops = 0;

    for (let run = 0; run < 300; run++) {
      const m = new TtsMachine();
      for (let i = 0; i < 150; i++) {
        const op = OPS[nextInt(OPS.length)];
        if (op === 'speak') { m.markSpeaking(); }
        else if (op === 'idle') { m.markIdle(); }
        else if (op === 'stop') { m.beginStop(null, 'r' + run + '_' + i); }
        else if (op === 'settle') { m.takePending(); }
        else if (op === 'neutralize') { m.neutralizePending(); }
        else { m.reset(); }

        // 不变式 1：状态永远在枚举内
        expect(true).assertTrue(isState(m.getState()));
        // 不变式 2：停稳后必为 IDLE 且 pending 已空
        if (op === 'settle') {
          expect(TtsState.IDLE).assertEqual(m.getState());
          expect(true).assertTrue(m.takePending().action === null);
          expect(TtsState.IDLE).assertEqual(m.getState());
        }
        // 不变式 3：reset 后必为 IDLE
        if (op === 'reset') { expect(TtsState.IDLE).assertEqual(m.getState()); }
        // 不变式 4：neutralize 不改变状态（与调用前一致由下轮再读，这里只要求仍是三态之一）
        ops++;
      }
    }
    expect(45000).assertEqual(ops);
  });

  it('PROP_needStopPhase_impliesStoppingState', 0, () => {
    // 若判定需要停稳窗口，则进入窗口后状态必须是 STOPPING（入口与状态机不能各说各话）
    for (const s of STATES) {
      for (const hasEngine of [true, false]) {
        const d: RequestStopDecision = shouldEnterStopping(s, hasEngine);
        if (d.needStopPhase) {
          const m = new TtsMachine();
          if (s === TtsState.SPEAKING) { m.markSpeaking(); }
          if (s === TtsState.STOPPING) { m.markSpeaking(); m.beginStop(null, 'pre'); }
          m.beginStop(null, 'next');
          expect(TtsState.STOPPING).assertEqual(m.getState());
        }
      }
    }
  });
});
