import { progressBudgetMs, describeProgress, safeSpeed, MS_PER_CHAR, PROGRESS_MIN_BUDGET_MS, SUSPECT_SHORT_RATIO } from '../../../modules/playback-core/src/main/ets/TTSProgressFlow';
import { describe, it, expect } from 'hypium';

describe('TTSProgressFlow', () => {
  it('safeSpeed_fallsBackToOne', 0, () => {
    expect(1).assertEqual(safeSpeed(0));
    expect(1).assertEqual(safeSpeed(-2));
    expect(1.5).assertEqual(safeSpeed(1.5));
  });

  it('progressBudget_floorsAndScalesBySpeed', 0, () => {
    // 短段 → 取下限
    expect(PROGRESS_MIN_BUDGET_MS).assertEqual(progressBudgetMs(10, 1));
    // 长段 → 字数×300×2÷语速
    expect(200 * MS_PER_CHAR * 2).assertEqual(progressBudgetMs(200, 1));
    // 2 倍速 → 等效时长减半（200 字 ÷ 2 倍速 = 100 字当量 → 60000ms）
    expect(60000).assertEqual(progressBudgetMs(200, 2));
  });

  it('describeProgress_marksSuspectShortUnderRatio', 0, () => {
    const snap = { reqId: 'r1', chunk: 0, totalChunks: 5, chars: 62, elapsedMs: 3000, speed: 2 };
    const r = describeProgress(snap);
    expect(true).assertEqual(r.ratio > 0);
    expect(true).assertEqual(r.line.indexOf('SUSPECT_SHORT') >= 0);
    expect(true).assertEqual(r.suspectShort);
  });

  it('describeProgress_fullReadIsOk', 0, () => {
    const snap = { reqId: 'r2', chunk: 1, totalChunks: 3, chars: 100, elapsedMs: 30000, speed: 1 };
    const r = describeProgress(snap);
    expect(100).assertEqual(r.ratio);
    expect(false).assertEqual(r.suspectShort);
  });

  it('describeProgress_notStarted', 0, () => {
    const snap = { reqId: 'r3', chunk: 0, totalChunks: 1, chars: 50, elapsedMs: -1, speed: 1 };
    const r = describeProgress(snap);
    expect(-1).assertEqual(r.ratio);
    expect(false).assertEqual(r.suspectShort);
  });

  it('constantsSanity', 0, () => {
    expect(true).assertEqual(MS_PER_CHAR > 0);
    expect(true).assertEqual(PROGRESS_MIN_BUDGET_MS >= 30000);
    expect(true).assertEqual(SUSPECT_SHORT_RATIO > 0 && SUSPECT_SHORT_RATIO < 1);
  });
});
