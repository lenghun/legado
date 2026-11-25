# 依赖规则与不变量（dependencies）

> 谁能 import 谁、什么被机器拦、行数红线到底是多少。
> **本文件是不变量 INV-01~07 与行数红线口径的唯一写入口**；原 `dependencies.md` §3（2026-09-27 建）内容已**整体合并**到本文件 §3/§6，原文件保留为历史锚点（不再维护）。
> 逐文件行数见 `line-counts.md`；模块职责见 代码图谱（GitNexus）。

---

## 1. 分层依赖规则（正向允许 + 反向禁止）

**允许的依赖方向（只许向下，不许向上）**

| 从 | 到 | 允许 | 说明 |
|----|----|------|------|
| `pages/`（UI） | `common/*Manager.ets`、`common/*Flow.ets`、`components/` | ✅ | 薄组件只调业务与纯函数 |
| `common/*Manager.ets` | `common/*Flow.ets`、`*Parser.ets`、`*Sort.ets`、`Storage`、`BookSourceEngine` | ✅ | 业务编排 |
| `common/*Flow.ets`（纯函数） | 其它纯函数、类型文件 | ✅ | 无副作用，可独立测试 |
| 任意层 | `Storage`、`FileLogger` | ✅（落地写） | 但 `pages/` 只准经 Manager 间接使用 |
| `common/*Flow.ets` | `common/*Manager.ets` | ❌ | 纯函数反向依赖业务层 |
| `Storage` / `BookSourceEngine` | 任何 Manager | ❌ | 基础设施被反调 |
| `pages/` | `BookSourceEngine` / `HttpHelper` / `ContentCache` / `SourceParser` | ❌（**INV-01，机器拦**） | 引擎实现只经 Manager 暴露 |

**违反症状**：循环依赖、测试无法独立跑、`codegraph explore` 的 blast radius 爆炸。
依据：条文源自原 `docs/architecture/overview.md` §二 与 `docs/architecture/constraints.md` §一（原文可用 `git show 5fcca35:docs/design/01-架构设计.md` 取回）；`pages/` 现共有 56 处 import 指向 `common/`（`grep -rn "from '\.\./common/\|from '\./common/" entry/src/main/ets/pages --include=*.ets | wc -l`）。

---

## 2. 机器守护：dependency-cruiser

```bash
# 全量跑（pre-commit 已接线，见 .git/hooks/pre-commit 顶部）
npx dependency-cruiser "entry/src/main/ets/**/*.ets" --config .dependency-cruiser.cjs
```

**2026-11-25 实测输出**：

```
✔ no dependency violations found (90 modules, 242 dependencies cruised)
```

**当前配置的两条规则**（`.dependency-cruiser.cjs:1-23`）：

| 规则名 | 语义 | 级别 | 依据 |
|--------|------|------|------|
| `pages-not-import-engines` | `pages/` 不得 import `common/(BookSourceEngine\|HttpHelper\|ContentCache\|SourceParser).ets` | **error**（拦提交） | `.dependency-cruiser.cjs:6-19` |
| `no-circular` | 模块依赖图无环 | warn | `.dependency-cruiser.cjs:17` |

**存量豁免（技术债，必须逐条收敛而不是假装没有）**：`pages-not-import-engines` 用 `pathNot` 放过了 7 个页面文件——`SettingsView`、`ReaderPage`、`MainPage`、`ChapterListPage`、`BookshelfView`、`BookshelfActions`、`ChapterListItems`（`.dependency-cruiser.cjs:12`）。
→ 所以「0 violations」的真实含义是「**豁免名单内之外 0 违例**」；收敛做法：逐个删除 `pathNot` 里的文件名，删一个跑一次，直到 `pathNot` 为空。
→ **2026-11-25 实测豁免名单内的真实直连**：6 个文件仍 import 引擎实现（`SettingsView`/`ChapterListPage` → `ContentCache`；`ReaderPage`/`MainPage` → `BookSourceEngine`+`ContentCache`；`BookshelfView`/`BookshelfActions` → `BookSourceEngine`）；`ChapterListItems` 只有 `ChapterItem` 类型导入，不计违例。收敛目标是这 6 个，不是 0。

---

## 3. 架构不变量 INV-01~07（合并自 `dependencies.md` §3）

> 每条不变量 = 一条可执行的守护，不靠自觉。新增不变量：**先在本表登记 → 再实现守护 → 与守护同 commit 提交**。

| ID | 不变量 | 违例后果 | 守护方式 | 现状（2026-11-03 实测） |
|----|--------|----------|----------|--------------------------|
| INV-01 | UI 层（`pages/`）不得直接 import 引擎实现（`BookSourceEngine`/`HttpHelper`/`ContentCache`/`SourceParser`），必须走中间层 | error，pre-commit 拦截 | depcruiser `pages-not-import-engines` | depcruise 0 违例（7 文件在 `pathNot` 豁免内，其中 6 个仍直连，见 §2） |
| INV-02 | 模块依赖图无环 | warn | depcruiser `no-circular` | 0 环（同上实测输出） |
| INV-03 | `BookSourceEngine` 是唯一探测/搜索管线入口，禁止为同一职责开第二条管线（历史教训：`probeAssoc` 重复管线） | code review + grep | 人工 + 计划文件「不可违反约束区」 | 遵守 |
| INV-04 | 换源白名单制：搜索超时/异常/探测失败一律**保留**源条目；唯一移除路径 = `judgeRefreshSearch` 判定 `miss` | UT 红 | `Ability.test.ets` 换源白名单用例（设备 UT） | 遵守 |
| INV-05 | TTS 状态机（`TTSManager`/`TTSStateMachineFlow`）内部状态流转只许在 `requestStopThen` 统一入口驱动 | code review | 委托铁律禁碰区 | 遵守 |
| INV-06 | 版本号三处同步：`AppScope/app.json5` + `StyleSpec.ets` + `Ability.test.ets` 断言 | 编译/UT 失败 | `scripts/lint-check.py` 的 `check_version_consistency()` + `scripts/doc-consistency-check.py` [2/3] | 2.3.15 / 1002125 一致 |
| INV-07 | 匹配双规：搜书模糊、换源严格（`isStrictNameMatch` trim 全等） | UT 红 | `judgeRefreshSearch` 用例 | 遵守 |

**违例处理**：error 级不许绕过（禁止 `--no-verify` 提交违例代码）；确需豁免必须在 `.dependency-cruiser.cjs` 里注释原因，并同步更新本表 §2 的豁免清单。

---

## 4. 外部依赖与隔离点（改外部能力时先看这张表）

| 能力 | 来源 | 隔离点（唯一允许调用的地方） | 替换难度 | 依据 |
|------|------|------------------------------|----------|------|
| 书源执行 | Legado 规则（声明式） | `ArkBookSourceEngine` + `RuleEngineCore`（纯 ArkTS，不执行脚本） | 无外部依赖 | `common/ArkBookSourceEngine.ets` |
| HTTP | `@ohos.net.http`（封装） | `BookSourceEngine.fetchUrl` / `HttpHelper` | 低 | `common/BookSourceEngine.ets` |
| TTS 语音 | `@kit.CoreSpeechKit`（系统播放 `playType:1`） | `TTSEngineFactory` + `TTSManager` + `TTSChunker.buildSpeakParams` | 中（改参数与状态机） | `common/TTSEngineFactory.ets` |
| 音频焦点 | `@ohos.multimedia.audio` | `AudioInterruptHandler`、`AVSessionManager.holdFocus` | 低 | `common/AudioInterruptHandler.ets:37` |
| 存储 | `@ohos.data.preferences` + `@ohos.file.fs` | `Storage` | 低（统一接口） | `common/Storage.ets:26` |
| 后台播放 | `backgroundModes: audioPlayback` + 长时任务 | `module.json5` + `AVSessionBg` | 中 | `entry/src/main/module.json5:35` |
| 锁屏/通知栏 | AVSession | `AVSessionManager` + `AVSessionFlow` | 中 | `common/AVSessionManager.ets:53` |
| ~~WebView~~ | 已移除（L4, 2026-11-05） | — | — | `docs/adr/ADR-001-rule-engine-arkts.md` |
| 测试 | `@ohos/hypium`（设备）+ 自建 node runner | `entry/src/ohosTest/ets/`、`tests/node/` | — | `npm run test:node` |

**隔离原则**：外部依赖只允许出现在业务层或基础设施层；纯函数层不得 import `ohos.*`（类型除外）。依据：原 `docs/architecture/overview.md` §六（同表迁移），已按当前代码校正（`playType:1`）。

---

## 5. 行数红线（D5 用户裁决，2026-11-03；口径唯一）

> 旧表述「每个文件单一职责，<250 行」（`AGENTS.md`「架构原则」第 4 条）**作废**——它与行数表事实冲突。新口径如下，`AGENTS.md` 已改为指向本节的单行指针。

**代码文件**

| 类别 | 上限 | 超限后 |
|------|-----:|--------|
| 编排层（`common/*Manager.ets`、`*Engine.ets`） | **≤600 行** | 拆分；仅 `TTSManager.ets` 710、`SwitchSourceManager.ets` 722 登记例外 |
| 新代码文件默认（Helper/Parser/Types/Logger/ability） | **≤450 行** | 拆分后再交 |
| 纯函数 Flow（`common/*Flow.ets`） | **≤250 行** | 拆分 |
| UI 页面（`pages/*.ets`） | **≤800 行** | 拆分 |
| UI 子组件（`pages/components/*.ets`） | **≤300 行** | 拆分 |
| 任意文件 | **>800 行必须拆分** | 不再新增；当前无存量 |

**文档**

| 类别 | 上限 | 说明 |
|------|-----:|------|
| 常规文档 | **≤400 行/篇** | 超限须拆分或标「历史长文豁免」并写明理由 |
| `AGENTS.md`、各 `README.md` | **≤200 行** | 索引类只放指针，不复制表格 |
|  | **≤150 行** | 唯一超限者 （633 行）建议拆分或豁免 |
| （历史归档） | 豁免 | 历史证据，不改写 |

**存量超限登记**：全部逐文件数值、超限标记与豁免理由见 `line-counts.md` §4。**不得**把「已达标」写在超限文件上。
复跑：`find docs -name "*.md" -exec wc -l {} + | awk '$1>400' | wc -l`；代码侧见 `line-counts.md` §3。

---

## 7. 开工前自检（改代码前 30 秒）

```bash
npx dependency-cruiser "entry/src/main/ets/**/*.ets" --config .dependency-cruiser.cjs   # INV-01/02
node -e "console.log(require('fs').readFileSync('AppScope/app.json5','utf8'))" | grep versionName   # 版本
python scripts/lint-check.py        # 18 项既有检查（含 check_file_lines）
python scripts/doc-consistency-check.py   # 行数表/测试数/用例追溯三项
```
