// switchsplit 架构 — 拆分后的行数预算与例外退出（段 2 的红线用例）
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(here, '..', '..');

/** 与 `wc -l` 同口径：数换行符；文件不存在返回 -1（普通断言失败，不是解析 fatal） */
function lineCount(rel) {
  const abs = path.join(ROOT, rel);
  if (!fs.existsSync(abs)) return -1;
  return (fs.readFileSync(abs, 'utf8').match(/\n/g) || []).length;
}

describe('SwitchSplitArchitecture', () => {
  it('switchsplit_line_budgets_and_exception_removed', 0, () => {
    const managerLines = lineCount('entry/src/main/ets/common/source/SwitchSourceManager.ets');
    const sourceFlowLines = lineCount('modules/source-core/src/main/ets/SwitchSourceFlow.ets');
    const refreshFlowLines = lineCount('modules/source-core/src/main/ets/SwitchRefreshFlow.ets');

    // 编排层上限 600；两个新 Flow 上限 250（与 lint-check.py 的 LIMIT_* 一致）
    expect(managerLines > 0 && managerLines <= 600).assertTrue();
    expect(sourceFlowLines > 0 && sourceFlowLines <= 250).assertTrue();
    expect(refreshFlowLines > 0 && refreshFlowLines <= 250).assertTrue();

    // 存量例外必须退出：line-counts.md §4 的 `- ` 行里不再出现 SwitchSourceManager
    const table = fs.readFileSync(path.join(ROOT, 'docs/architecture/line-counts.md'), 'utf8');
    const exceptions = table.split('\n').filter((line) => line.startsWith('- ') && line.indexOf('SwitchSourceManager') >= 0);
    expect(exceptions.length).assertEqual(0);
  });
});
