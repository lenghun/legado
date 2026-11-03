# 架构不变量守卫（Architecture Invariants）

> **⚠ 本文件已冻结（2026-11-03，T2 收敛）**：INV-01~07 与「变更规则」已整体并入 `docs/architecture/dependencies.md` §3/§6，**唯一权威在那里**。本文件仅作 2026-09-27 的历史锚点，不再维护、勿在此新增不变量；末段「INV-01 当前有 10 条存量违例」为历史记录（实测已 0 违例，7 个文件走 `pathNot` 基线豁免，见 `dependencies.md` §2）。

> 每条不变量 = 一条机器可执行的守护。AI改码违例 → 立即红，不靠自觉。
> 执行命令：`npx dependency-cruiser "entry/src/main/ets/**/*.ets" --config .dependency-cruiser.cjs`

| ID | 不变量 | 违例后果 | 守护方式 |
|----|--------|----------|----------|
| INV-01 | UI层(pages/)不得直接import引擎实现(BookSourceEngine/HttpHelper/ContentCache/SourceParser)，必须走中间层 | error，pre-commit拦截 | depcruiser: pages-not-import-engines |
| INV-02 | 模块依赖图无环 | warn | depcruiser: no-circular |
| INV-03 | BookSourceEngine是唯一探测/搜索管线入口，禁止为同一职责开第二条管线（历史教训：probeAssoc重复管线） | code review + grep | 人工+计划文件不可违反约束区 |
| INV-04 | 换源白名单制：搜索超时/异常/探测失败一律保留源条目，唯一移除路径=judgeRefreshSearch 'miss' | UT | Ability.test.ets 换源白名单用例 |
| INV-05 | TTS状态机(TTSManager/TTSStateMachineFlow)内部状态流转只许在requestStopThen统一入口驱动 | code review | 委托铁律禁碰区 |
| INV-06 | 版本号三处同步：app.json5+StyleSpec.ets+Ability.test.ets断言 | 编译/UT失败 | lint-check.py check_version_consistency()（正则修复后） |
| INV-07 | 匹配双规：搜书模糊/换源严格(isStrictNameMatch trim全等) | UT | judgeRefreshSearch用例 |

## 变更规则
- 新增不变量：先在此表登记 → 再实现守护（depcruiser规则/UT）→ 提交时一并带上
- 违例处理：error级不许绕过（禁--no-verify提交违例代码）；确需豁免在depcruiser配置里注释说明原因

## 状态
- 2026-09-27 首建。INV-01当前有10条存量违例（MainPage/ReaderPage/BookshelfView等直连引擎），
  属历史遗留，新代码必须遵守；存量收敛另行安排，暂记于此。
