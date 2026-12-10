// 阅读页调节项纯逻辑契约：语速 0.1 一步 / 定时 1 分钟一步，两端夹取、NaN 回落、标签口径
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import { loadEtsModule } from './run.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const {
  SPEED_MIN, SPEED_MAX, SPEED_STEP, SPEED_DEFAULT,
  SLEEP_AFTER_SECTION, SLEEP_MAX_MINUTES, SLEEP_STEP_MINUTES,
  clampSpeedStep, stepSpeed, speedText, clampSleepMinutes, stepSleepMinutes, sleepTimerActive, stepNumber,
} = loadEtsModule(path.join(here, '..', '..', 'modules/playback-core/src/main/ets/ReaderAdjustFlow.ets'));

describe('reader speed step', () => {
  it('bounds_match_engine_clamp', 0, () => {
    // 与 TTSManager.setSpeed 的夹取区间一致：0.5~2.0，默认 1.0
    expect(SPEED_MIN).assertEqual(0.5);
    expect(SPEED_MAX).assertEqual(2.0);
    expect(SPEED_STEP).assertEqual(0.1);
    expect(SPEED_DEFAULT).assertEqual(1.0);
  });

  it('clamp_rounds_to_one_decimal', 0, () => {
    // 滑杆给的是浮点，标签必须稳定在 0.1 精度（1.7000000000000002 不能漏到 UI）
    expect(clampSpeedStep(1.7000000000000002)).assertEqual(1.7);
    expect(clampSpeedStep(1.04)).assertEqual(1.0);
    expect(clampSpeedStep(1.06)).assertEqual(1.1);
    expect(String(clampSpeedStep(1.1 + 0.2))).assertEqual('1.3');
  });

  it('clamp_hits_both_ends', 0, () => {
    expect(clampSpeedStep(0.1)).assertEqual(0.5);
    expect(clampSpeedStep(0)).assertEqual(0.5);
    expect(clampSpeedStep(-3)).assertEqual(0.5);
    expect(clampSpeedStep(2.4)).assertEqual(2.0);
    expect(clampSpeedStep(99)).assertEqual(2.0);
  });

  it('clamp_nan_falls_back_to_default', 0, () => {
    expect(clampSpeedStep(NaN)).assertEqual(SPEED_DEFAULT);
  });

  it('step_is_exactly_one_tenth', 0, () => {
    expect(stepSpeed(1.0, 1)).assertEqual(1.1);
    expect(stepSpeed(1.1, 1)).assertEqual(1.2);
    expect(stepSpeed(1.1, -1)).assertEqual(1.0);
    // 反复加减不能累积浮点误差：10 次 +1 再 10 次 -1 回到原点
    let v = 1.0;
    for (let i = 0; i < 10; i++) { v = stepSpeed(v, 1); }
    expect(v).assertEqual(2.0);
    for (let i = 0; i < 10; i++) { v = stepSpeed(v, -1); }
    expect(v).assertEqual(1.0);
  });

  it('step_never_leaves_range', 0, () => {
    expect(stepSpeed(SPEED_MIN, -1)).assertEqual(SPEED_MIN);
    expect(stepSpeed(SPEED_MAX, 1)).assertEqual(SPEED_MAX);
    expect(stepSpeed(SPEED_MIN, 100)).assertEqual(SPEED_MAX);
  });

  it('speed_text_keeps_one_decimal', 0, () => {
    expect(speedText(1)).assertEqual('1.0x');
    expect(speedText(1.5)).assertEqual('1.5x');
    expect(speedText(0.5)).assertEqual('0.5x');
    expect(speedText(2)).assertEqual('2.0x');
    expect(speedText(1.26)).assertEqual('1.3x'); // 取整后再格式化
  });
});

describe('reader sleep minutes step', () => {
  it('range_covers_after_section_off_and_max', 0, () => {
    expect(SLEEP_AFTER_SECTION).assertEqual(-1);
    expect(SLEEP_MAX_MINUTES).assertEqual(120);
    expect(SLEEP_STEP_MINUTES).assertEqual(1);
  });

  it('clamp_rounds_and_bounds', 0, () => {
    expect(clampSleepMinutes(29.6)).assertEqual(30);
    expect(clampSleepMinutes(0.2)).assertEqual(0);
    expect(clampSleepMinutes(-8)).assertEqual(SLEEP_AFTER_SECTION);
    expect(clampSleepMinutes(500)).assertEqual(SLEEP_MAX_MINUTES);
  });

  it('clamp_nan_means_off', 0, () => {
    expect(clampSleepMinutes(NaN)).assertEqual(0);
  });

  it('step_is_one_minute_from_zero', 0, () => {
    expect(stepSleepMinutes(0, 1)).assertEqual(1);
    expect(stepSleepMinutes(1, 1)).assertEqual(2);
    expect(stepSleepMinutes(30, -1)).assertEqual(29);
  });

  it('step_stops_at_both_ends', 0, () => {
    // -1（本节后）是左端，再减不动；0 在它右边，+1 从 0 起算 1 分钟
    expect(stepSleepMinutes(SLEEP_AFTER_SECTION, -1)).assertEqual(SLEEP_AFTER_SECTION);
    expect(stepSleepMinutes(SLEEP_AFTER_SECTION, 1)).assertEqual(0);
    expect(stepSleepMinutes(0, -1)).assertEqual(SLEEP_AFTER_SECTION);
    expect(stepSleepMinutes(SLEEP_MAX_MINUTES, 1)).assertEqual(SLEEP_MAX_MINUTES);
  });

  it('active_only_when_after_section_or_positive', 0, () => {
    expect(sleepTimerActive(SLEEP_AFTER_SECTION)).assertEqual(true);
    expect(sleepTimerActive(30)).assertEqual(true);
    expect(sleepTimerActive(0)).assertEqual(false);
    expect(sleepTimerActive(NaN)).assertEqual(false);
  });
});

// 滑杆/加减按钮直接落值：Helper 必须能吃任意分钟数（不再是 30/60/90/120 档位循环）
const { SleepTimerHelper } = loadEtsModule(
  path.join(here, '..', '..', 'modules/playback-adapter/src/main/ets/SleepTimerHelper.ets'));

function newHelper(ticks) {
  return new SleepTimerHelper({
    onTick: (r) => { ticks.push(r); },
    onExpire: () => { ticks.push(0); },
  });
}

describe('sleep timer set minutes', () => {
  it('set_positive_starts_countdown', 0, () => {
    const h = newHelper([]);
    h.setMinutes(37);
    expect(h.getMinutes()).assertEqual(37);
    expect(h.getRemaining()).assertEqual(37);
    expect(h.isRunning()).assertEqual(true);
    h.stop();
  });

  it('set_zero_turns_off', 0, () => {
    const h = newHelper([]);
    h.setMinutes(30);
    h.setMinutes(0);
    expect(h.getMinutes()).assertEqual(0);
    expect(h.getRemaining()).assertEqual(0);
    expect(h.isRunning()).assertEqual(false);
  });

  it('set_after_section_has_no_countdown', 0, () => {
    const h = newHelper([]);
    h.setMinutes(SLEEP_AFTER_SECTION);
    expect(h.getMinutes()).assertEqual(SLEEP_AFTER_SECTION);
    expect(h.getRemaining()).assertEqual(0);
    expect(h.isRunning()).assertEqual(false); // 本节后由章节播完触发，不靠倒计时
  });

  it('set_clamps_like_pure_function', 0, () => {
    const h = newHelper([]);
    h.setMinutes(999);
    expect(h.getMinutes()).assertEqual(SLEEP_MAX_MINUTES);
    h.setMinutes(-7);
    expect(h.getMinutes()).assertEqual(SLEEP_AFTER_SECTION);
    h.stop();
  });

  it('set_twice_keeps_single_countdown', 0, () => {
    const h = newHelper([]);
    h.setMinutes(30);
    h.setMinutes(45);
    expect(h.getMinutes()).assertEqual(45);
    expect(h.getRemaining()).assertEqual(45); // 旧倒计时已撤，剩余不会被上一次的值覆盖
    h.stop();
  });

  it('toggle_keeps_preset_cycle', 0, () => {
    const h = newHelper([]);
    h.toggle();
    expect(h.getMinutes()).assertEqual(30);
    expect(h.isRunning()).assertEqual(true);
    h.stop();
  });
});

// 在线语音设置页四行（语速/音调/音量/预取）共用同一步进口径
describe('generic step for settings rows', () => {
  it('steps_by_given_step', 0, () => {
    expect(stepNumber(1.0, 1, 0.05, 0.5, 2.0)).assertEqual(1.05);
    expect(stepNumber(1.0, -1, 0.05, 0.5, 2.0)).assertEqual(0.95);
    expect(stepNumber(0, 1, 1, -50, 50)).assertEqual(1);
    expect(stepNumber(0, 1, 0.1, -1, 1)).assertEqual(0.1);
    expect(stepNumber(2, 1, 1, 0, 3)).assertEqual(3);
  });

  it('clamps_at_both_ends', 0, () => {
    expect(stepNumber(0.5, -1, 0.05, 0.5, 2.0)).assertEqual(0.5);
    expect(stepNumber(2.0, 1, 0.05, 0.5, 2.0)).assertEqual(2.0);
    expect(stepNumber(-50, -1, 1, -50, 50)).assertEqual(-50);
    expect(stepNumber(0, -1, 1, 0, 3)).assertEqual(0);
  });

  it('snaps_float_tail', 0, () => {
    // 滑杆给 1.0500000001（0.05×21 的浮点尾巴）必须收敛成 1.05，不能把 1.0500000000000003 显示出来
    expect(String(stepNumber(1.0500000001, 0, 0.05, 0.5, 2.0))).assertEqual('1.05');
    expect(String(stepNumber(0.30000000000000004, 0, 0.1, -1, 1))).assertEqual('0.3');
    expect(String(stepNumber(0.7, 1, 0.1, -1, 1))).assertEqual('0.8');
  });

  it('delta_zero_only_snaps_and_clamps', 0, () => {
    expect(stepNumber(1.02, 0, 0.05, 0.5, 2.0)).assertEqual(1.0); // 1.02/0.05=20.4 → 20 格
    expect(stepNumber(99, 0, 0.05, 0.5, 2.0)).assertEqual(2.0);
    expect(stepNumber(-99, 0, 0.05, 0.5, 2.0)).assertEqual(0.5);
  });

  it('bad_input_falls_back_to_min', 0, () => {
    expect(stepNumber(1, 1, 0, 0.5, 2.0)).assertEqual(0.5);
    expect(stepNumber(NaN, 1, 0.1, 0.5, 2.0)).assertEqual(0.5);
  });
});

// 真机 2026-12-04：设置页滑杆拖动时行尾数值不动，保存重进才变 —— @Builder 按值传参不刷新
describe('settings rows use component props', () => {
  const page = fs.readFileSync(
    path.join(here, '..', '..', 'entry/src/main/ets/pages/OnlineTtsSettingPage.ets'), 'utf8');
  const row = fs.readFileSync(
    path.join(here, '..', '..', 'entry/src/main/ets/pages/components/SliderStepRow.ets'), 'utf8');

  it('page_uses_slider_step_row_instead_of_builder_param', 0, () => {
    expect(page.includes('SliderStepRow(')).assertTrue();
    expect((page.match(/SliderStepRow\(\{/g) || []).length).assertEqual(4);
    expect(/@Builder\s+SliderRow\(/.test(page)).assertFalse();
  });

  it('row_declares_props_and_steps_through_pure_function', 0, () => {
    expect(row.includes('@Prop cur: number')).assertTrue();
    expect(row.includes('@Prop valueText: string')).assertTrue();
    expect(row.includes('stepNumber(this.cur, -1')).assertTrue();
    expect(row.includes('stepNumber(this.cur, 1')).assertTrue();
    expect(row.includes('stepNumber(value, 0')).assertTrue();
  });
});

