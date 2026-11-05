# 文档规范（conventions）

> **本文件是「文档怎么编号 / 怎么命名 / 怎么登记 / 黑盒条目怎么建 / 行数多少算超」的唯一写入口。**
> 其余文档只允许写一行指针，不得复制本文件的表格（防复发依据：`docs/reports/文档治理基线盘点-2026-11-03.md` §4 事实源登记表）。
> **读者**：人 + AI。**维护**：人工（规则变更时）；本文件 ≤400 行（D5 裁决，见 `dependencies.md` §5）。
> **机器校验不写在本文件**：校验脚本与门禁接线由 T5B 落地（`scripts/consistency-check.sh`、`scripts/lint-check.py`、`scripts/doc-consistency-check.py`），本节只写「规则本身」。

---

## 1. 编号规约（`NN-中文名.md`）

1. **格式**：`NN-中文名.md`，两位数字、每目录独立序列；标题内**禁止出现日期**（日期写进正文的「> 版本 / 日期」行）。
2. **接续最大值、不预留空号**：新增文件取该目录当前最大编号 + 1，不得跳号占位。
3. **历史缺口登记不补**：见 §2；新增文件照常接续，不回头填缺口。
4. **一次性重排**：仅当「文件名编号 ≠ 内文 H1 编号」或「编号与目录语义不符」时允许，且必须在**同一 commit** 内改完全部引用（验收：`grep -rn "<旧文件名>"` 除白名单外清零）。
5. **证据 / 审核类文档**：给号占用真实序号（`0X-标题-被审核对象.md`），不再新增「日期命名并列」的无号文档；历史上已用日期命名的 3 份按 §3 登记为例外。
6. **代码与脚本用英文名**（`.ets/.ts/.js/.sh/.ps1/.py`）；`docs/**` 下不放英文名 `.md`，唯一例外见 §3。

**当前各目录编号范围**（实测：`ls docs/<dir>/*.md`）

| 目录 | 范围 | 缺口 | 备注 |
|---|---|---|---|
| `docs/usecases/` | `M01–M10` | — | 模块 ID 序列，见 §3 |
| `docs/analysis/` | `01–09`、`27` | **10–26** | 缺口见 §2 |
| `docs/design/` | `00–33` | **05** | 00–04、06–33 连续；05 见 §2 |
| `docs/workflow/` | `01–20` | — | T9 重编号后 01–20 连续 |
| `docs/reports/` | `01–14` | — | T9 重编号后 01–14 连续 |
| `docs/architecture/` | 无编号 | — | 英文名例外，见 §3 |

---

## 2. 缺口登记表（**只登记，不补号**）

| 目录 | 缺口 | 原因 | 处置 |
|---|---|---|---|
| `analysis` | `10–26` | 该区间**从未建号**（历史跳号，不是删除造成的空位） | 不补；新增接 `28` |
| `design` | `05` | 原 `05-对抗审核.md` 按 M0-D1 裁决**删除**（H1 编号与文件名冲突；内容并入 `17-测试体系与对抗式验证.md` 与 `modules.md` §7） | 不补；恢复副本 `git show 5fcca35:"docs/design/05-对抗审核.md"` |
| `design` | 29–33 | T9 按 M0-D2 重编号**填入**（原 4 份日期命名/无编号 + 1 份历史审核报告） | 已补；D2 建议的 32/33/34 因 D1 已删原 32 号占位文档，压缩为 32/33（映射：`.expert-plans/T9-重编号映射表.md`） |
| `reports` | 14 | 原占位者 `搜索乱象诊断-2026-10-24.md` 按 D1 合并删除，14 号由 `搜索脏数据取证` 占用（D2 建议的 15 压缩） | 已补 |
| `design` | `27-字号调节设计-2026-10-26.md`、`28-跨页后退数段-架构审核-2026-10-27.md` | 已有编号，但标题含日期（早于本规则） | 保留；重命名需同 commit 改引用，暂不立项 |

> 复跑：`for d in usecases analysis design workflow reports; do echo "$d: $(ls docs/$d/*.md | grep -oE '/[0-9]+-' | tr -d '/-' | tr '\n' ' ')"; done`

---

## 3. 命名边界与登记例外（**白名单 ≤15 条，每条一句理由**）

| # | 例外对象 | 规则偏离 | 理由（为什么允许） | 谁维护 |
|---|---|---|---|---|
| 1 | `docs/architecture/*.md`（`README`/`overview`/`modules`/`dependencies`/`line-counts`/`invariants`/`blackbox-capabilities`/`conventions`/`how-to-read`） | 英文名 + 无编号 | 架构入口由 M0 任务书指定英文名（T2 建、T3 增、T4 增）；编号对 9 份文件无信息量，且英文名是跨工具约定 | 架构 owner |
| 2 | `docs/design/DESIGN.md` | 英文名 | Google `DESIGN.md` token 规范的工具约定文件（T1 台账 §6 第 7 行明确保留） | 设计 owner |
| 3 | `docs/usecases/M01–M10-*.md`（10 份） | `MNN-` 而非 `NN-` | `M0X` 是**贯穿用例 ID（`## A01`…）、`modules.md` §5、代码追溯字段**的语义模块号；改成 `01-` 会切断「文件名 ↔ 模块 ID」对应 | 用例 owner |
| 4 | `docs/reports/文档治理基线盘点-2026-11-03.md` | 日期命名、无编号 | T1 交付物；`.expert-plans/26-doc-cleanup-plan.md:99` 明确「沿用日期命名，避免占用编号」；它本身是治理依据，改号即篡改历史引用 | 不改 |
| 5 | `docs/reports/文档门禁演练记录-2026-11-03.md` | 日期命名、无编号 | T5A 交付物，同上（演练记录属证据，不占编号） | 不改 |
| 6 | `docs/reports/密钥泄漏排查-2026-11-03.md` | 日期命名、无编号 | T8 交付物，同上（安全取证记录） | 不改 |
| 7 | `docs/archive/**`（4 份 `opencode-*.md`） | 中文名 + 无编号 | 归档区不参与编号/孤岛检查（D6 裁决）；只保留历史任务原文 | 不改 |
| 8 | `docs/archive/qa-logs/*.md`（10 份隐藏日志） | 隐藏文件 + 无编号 | 过程中间日志（`.delegation-log.md`、`.qa-r2-*`），零读者；D6 裁决白名单排除 | 不改 |
| 9 | `_briefs/*.md`（21 份） | 编号不连续（5–25）+ 无 README | 简报区是**一次性执行记录**，编号即发布顺序；已由主索引统一登记（不再另建索引文件） | 不改 |
| 10 | `openspec/specs/*/spec.md`（3 份） | 英文目录 + 无编号 | OpenSpec 工具约定目录结构（工具按路径发现 spec），不属 `docs/` 编号体系 | 不改 |
| 11 | `tests/README.md` | 英文目录 | 测试层索引，随 `tests/` 目录走 | 测试 owner |
| 12 | `.expert-lessons.md`（根，隐藏） | 隐藏文件 + 无编号 | 编排经验池（Agent 工作产物，非交付文档），与 `.expert-plans/` 同类 | 编排 owner |

> **白名单总量 12 条 ≤ 15**。新增例外必须在这里加一行并写明理由；「无孤岛」检查与 T5B 门禁只认本表。
> **反向规则**：不在本表的 `.md` 必须在 `docs/README.md` 主索引里有且仅有一行登记。

---

## 4. 登记规则（无孤岛 + 单主索引）

1. **单一主索引**：`docs/README.md` 是唯一文件清单（表格 6 列：路径 / 类型 / 编号 / 一句话内容 / 权威 or 专题 / 状态）。
2. **子 README 只做本目录说明**：5 个子目录 README **不维护文件清单**，只保留「本目录是什么 + 指向主索引」；清单行数 ≤5。
3. **新增文件 = 两次登记**：① 主索引加一行；② 若改了权威事实（模块/行数/不变量）→ 同步 `docs/architecture/` 对应文件。
4. **删除文件**：主索引删行 + 把「唯一事实去向」记入 `docs/architecture/README.md` §6.3 的删除清单（含 `git show 5fcca35:` 恢复命令）。
5. **重命名**：同 commit 内改完全部引用并留映射表；引用清零的验收命令见 §1 第 4 条。
6. **反重复**：同一文件在主索引只允许 1 行（校验：`awk -F'|' '/^\| `docs\//{print $2}' docs/README.md | sort | uniq -d` 为空）。
7. **类别计数一律不写数字**：如「N 个子目录 README」「N 类文档」这类计数极易漂移（实际专题目录是 analysis/design/reports/usecases/workflow 共 5 个，正文曾写「4 个」）。正文只写「各专题目录 README」，需要数字时由 `ls docs/*/README.md | wc -l` 现取。

---

## 5. 黑盒条目规范（`docs/architecture/blackbox-capabilities.md`）

1. **ID 是稳定引用键**：`BB-01`…`BB-07` 发布后**不重排**；新增接 `BB-08`；废止的保留编号并标「已废止」，避免其他文档指针失效。
2. **每条固定 8 字段**：黑盒名 / 为什么是黑盒 / 可观测边界行为（带实测数字）/ 对 App 的硬约束 / 取证方法（可复跑命令 + 日志标签）/ 证据文档位置 / 最近核验日期 / 失效信号。
3. **每条 ≥3 条可机器检查的失效信号**（`grep -q` / `test -f` 级），汇总校验脚本 `python scripts/doc-blackbox-check.py`（由 T5B 从 `.expert-plans/T3-证据核验.sh` 迁入并接线门禁；未装机前可临时跑原脚本）。
4. **单一写入口**：边界行为与硬约束只写在图谱里；专题文档（`analysis/06,08,09`、`design/11,12,15,16,22,23,26`）保留领域内容，**冲突以图谱为准**并在专题文档留一行指针。
5. **证据文档改名/删除必须联动**：同步图谱 ⑥ 字段 + 校验脚本路径清单；「图谱指向已删文档」视为悬空指针，禁止合入。
6. **开发环境黑盒单列**（BB-06 loopback/VPN），不计入用户侧 7 条。

---

## 6. 行数上限口径（D5 裁决；唯一权威是 `dependencies.md` §5，本节为摘要指针）

| 类别 | 上限 | 超限处置 |
|---|---|---|
| 代码：新文件（默认） | ≤300 行 | 拆分后再交 |
| 代码：纯函数 Flow（`common/*Flow.ets`） | ≤250 行 | 拆分 |
| 代码：UI 页面（`pages/*.ets`） | ≤600 行 | 拆分（仅 `ReaderPage.ets` 586 为已知例外） |
| 代码：UI 子组件（`pages/components/*.ets`） | ≤300 行 | 拆分 |
| 代码：任意文件 | **>800 必须拆分**（不允许豁免） | `common/TTSManager.ets` 803 为唯一触发项，已登记待立项 |
| 文档：常规 | ≤400 行/篇 | 拆分或标「历史长文豁免」+ 理由 |
| 文档：`AGENTS.md` / 各 `README.md` | ≤200 行 | 只放指针，不复制表格 |
| 文档：`_briefs/*.md` | ≤150 行 | `_briefs/22_…md`（633）建议拆分或豁免 |
| `docs/archive/**` | 豁免 | 历史证据不改写 |

> **禁止**把「已达标」写在超限文件上；存量超限逐文件数值见 `line-counts.md` §4。

---


### 6.2 文档存量超限登记（**只登记，不阻断；门禁 `check_doc_length` 读本表**）

> 判定：`docs/**`·根 md 的常规文档超 400 行、`AGENTS.md`/各 `README.md` 超 200 行、`_briefs/*.md` 超 150 行。
> **本表登记 = 存量豁免**（门禁放行但每次运行仍打印一行「已登记存量豁免」，不消失）；未登记的超限 → 门禁 **ERROR**。
> `docs/archive/**`、`_briefs/**`、日期命名的取证快照（含 `密钥泄漏排查-2026-11-03.md` 等三份证据报告）属历史材料，**只告警不阻断**。
> 收敛方式：拆掉一篇就从本表删一行；本表为空 = 文档侧零超限。

| 路径 | 实测行数 | 理由（为什么暂不拆） | 归属 |
|---|---|---|---|
| `docs/design/17-测试体系与对抗式验证.md` | 878 | M0-D1 把原 `design/05-对抗审核.md` 并入后成权威长文；拆分需同 commit 改 20+ 处引用 | design owner |
| `docs/design/13-书架与位置管理.md` | 868 | 分册式设计文档（30 节）；拆分需重排章节锚点与跨文档引用 | design owner |
| `docs/design/10-设置与自测.md` | 778 | 14 节完整接口契约（SettingsView/SelfTest/ohosTest）；拆分需先拆成 3 个模块文档 | design owner |
| `docs/design/09-书源管理.md` | 733 | 13 节接口契约（SourceView/BookSourceManager/SourceParser）；与 `design/12` 边界重叠，拆分需先定边界 | design owner |
| `docs/reports/02-对抗测试报告.md` | 683 | 多轮对抗取证原文；属历史证据，改写即篡改取证链 | reports owner |
| `docs/design/04-算法设计.md` | 609 | 8 个核心算法合集（分页/排序/解析/分块/LRU 等）；拆成单文件会切断算法间对比 | design owner |
| `docs/workflow/20-虚拟架构师知识库.md` | 585 | 知识条目全集；拆分需按条目建立独立索引 | workflow owner |
| `docs/analysis/01-需求分析.md` | 578 | 需求全集（含用户画像与场景）；拆分需先按模块定稿需求归属 | analysis owner |
| `docs/reports/05-对抗式诊断报告-20轮.md` | 571 | 20 轮诊断取证原文；历史证据不改写 | reports owner |
| `docs/design/15-媒体会话与后台播放.md` | 560 | 24 节 AVSession 契约；拆分需同步改 `dependencies.md` §4 隔离表引用 | design owner |
| `docs/design/16-本地书籍与TXT解析.md` | 540 | 25 节 TXT 解析契约；拆分需同步改 BB-05 黑盒条目证据链 | design owner |
| `docs/design/06-书架与搜索.md` | 526 | 书架+搜索分册；与 `design/13` 有边界重叠，拆分需先并再分 | design owner |
| `docs/reports/10-v1.3.3-RCA回溯报告.md` | 525 | v1.3.3 完整 RCA 取证；历史证据不改写 | reports owner |
| `docs/design/14-缓存与预加载.md` | 519 | 23 节缓存契约；拆分需改 BB/缓存相关引用 | design owner |
| `docs/design/03-状态机.md` | 498 | 4 套核心状态机合集（TTS/翻页/搜索/睡眠）；拆分需拆状态图与转移表 | design owner |
| `docs/usecases/M03-听书播放.md` | 496 | C01–C20 用例按 7 字段展开；拆分会在「用例 ID ↔ 文件」链路上引入断点 | usecases owner |
| `docs/design/12-书源引擎.md` | 493 | 21 节书源引擎契约；与 `design/09` 边界重叠，同上 | design owner |
| `docs/workflow/15-研发流程提示词.md` | 475 | 提示词全文（整段不可切分，切分即改变语义） | workflow owner |
| `docs/usecases/M02-阅读翻页.md` | 453 | B01–B15 用例按 7 字段展开；同 M03 理由 | usecases owner |
| `docs/design/07-阅读器.md` | 436 | 阅读器设计分册；拆分需重排 11 节锚点 | design owner |

## 7. 凭据与敏感信息（`analysis/08` 脱敏后的规矩）

1. **禁止**在仓库任何 `.md` / 代码 / 配置示例里写**可用凭据**（API Key、token、签名口令明文）。写位置用占位符：`sk-****`、`${ENV_VAR}`。
2. **已归档的历史证据文档**（`docs/analysis/08-loopback被VPN驱动阻断.md`）按 T8 的脱敏结论处理：**保留现象与排查方法，删除/替换凭据内容**；不以「历史文档」为由保留明文。
3. **描述泄露面**允许写「文件:行 + 类型 + 是否真密钥」，不允许回填密钥原值或可复原片段。
4. **新发现明文凭据**：当轮即脱敏 + 在同一条报告里登记「轮换建议」，并交叉引用 `docs/reports/密钥泄漏排查-2026-11-03.md`（不重复建账）。
5. **占位符白名单**：`file:///etc/passwd` 类用例输入、示例占位、讨论文本不算泄露（T8 报告的分类口径）。

---

## 8. 文档变更流程（硬约束）

1. **改功能先改文档**：用例 → 分析 → 设计 → 编码 → 验证回填 → 文档同步（流程细则 `docs/workflow/05-文档优先流程.md`）。
2. **改架构事实**：先改 `docs/architecture/` 对应文件，再改代码；改完跑 `line-counts.md` 的生成命令。
3. **任何新增/删除/改名**：同一 commit 内完成主索引登记（§4）与引用修复（§1 第 4 条）。
4. **提交前**：`bash scripts/consistency-check.sh` + `python scripts/lint-check.py` + `python scripts/doc-blackbox-check.py` 三条不过不改文档。

---

> 依据：编号规则与缺口依据 M0-D2 裁决与 `.expert-plans/T9-重编号映射表.md`；白名单依据 M0-D6 与 T1 台账 L44–L48；黑盒规范依据 T3（`.expert-plans/T3-索引需求.md` §5）；行数口径依据 M0-D5 与 `dependencies.md` §5；凭据规矩依据 T8。

---

## 9. 机器执行（门禁接线；T5B 落地）

> 本节是「上面各节规则 ↔ 机器检查 ↔ 复跑命令 ↔ 反向样本」的唯一映射表。
> 实现：`scripts/lint-check.py`（本节 4 类 + 密钥）；行数对账另由 `scripts/doc-consistency-check.py`（`[1/3]` 段）执行。
> **本表是机器可读的**：检查器从 §3 读白名单、从 §2 读缺口登记、从本节 §9.2 读已知破损引用，脚本内不硬编码路径。

### 9.1 规则 ↔ 检查 ↔ 命令 ↔ 反向样本

| # | 规则出处 | 检查函数（`scripts/lint-check.py`） | 复跑命令 | 反向样本位置 |
|---|---|---|---|---|
| 1 | §4 无孤岛 + §3 白名单 | `check_doc_index_islands` | `python scripts/lint-check.py` | `docs/reports/文档门禁演练记录-2026-11-03.md` §4 样本 S1/S2 |
| 2 | §1 编号规约 + §2 缺口登记 | `check_doc_numbering` | `python scripts/lint-check.py` | 同上 S3/S4 |
| 3 | §1.6 引用必须存在 | `check_doc_broken_refs` | `python scripts/lint-check.py` | 同上 S5/S6 |
| 4 | §6 行数口径（`dependencies.md` §5） | `check_file_lines`（豁免读 `line-counts.md` §4） | `python scripts/lint-check.py` | 同上 S7/S8 |
| 5 | §7 凭据与敏感信息 | `check_secret_patterns` | `python scripts/lint-check.py` | 同上 S9/S10 |
| 6 | 版本三处一致（本文件无条文，唯一定义处 `docs/architecture/overview.md` §6） | `check_version_consistency` | `python scripts/lint-check.py` | 同上 S11/S12 |
| 7 | 行数对账（本文件 §6 摘要 -> `line-counts.md` 唯一） | `scripts/doc-consistency-check.py` `[1/3]` | `bash scripts/consistency-check.sh` | 同上 S13/S14 |
| 8 | §6 文档行数上限（400 / 200 / 150；豁免读 §6.2 存量超限表） | `scripts/lint-check.py` 的 `check_doc_length` | `PYTHONUTF8=1 python scripts/lint-check.py` | `docs/reports/文档门禁演练记录-2026-11-03.md` §12 |
| 9 | §5 黑盒条目规范（8 字段 + ≥3 失效信号 + 证据路径可达） | `scripts/doc-blackbox-check.py`（106 条断言） | `bash scripts/doc-blackbox-check.py` | 由 `.expert-plans/T3-证据核验.sh` 演进而来，断言集 1:1 |
| 10 | 反幻觉：文档声称的数字/路径/用例名 vs 真实仓库 | `scripts/claim-audit.py`（11 组断言） | `python scripts/claim-audit.py` | 2026-11-05 对抗审查新增：把"610 条/881 行/索引路径/UT 用例名"逐条实测 |

**共性约定（防假绿）**：每项检查都统计「解析/核对条数」并在汇总里打印 `解析条数`；任一为 0 即判 **FAIL**（不是 PASS）。
`pre-commit` 由 `.git/hooks/pre-commit` 串起：dependency-cruiser → 编译 → node UT → slop scan → `consistency-check.sh`。本节 4 类检查随 `lint-check.py` 手动/CI 执行，`consistency-check.sh` 的 `[1/3]` 每次提交必跑。

### 9.2 已知破损引用登记（**门禁只拦新增，存量靠本表收敛**）

> 判定口径：正文反引号包裹的路径/文件名，仓库内 `test -f` 不存在即为破损；命中本表则豁免并计入 WARN（不消失、不假装存在）。
> 收敛方式：修掉一条就从本表删一行；本表为空 = 零破损引用。**当前仅剩 1 行**（反例引用：`run-tests.ps1` 在 `blackbox-capabilities.md` §3-E2 的「文档原陈述」列故意保留）。

| 引用（仓库内不存在） | 类别 | 理由（为什么不改文档） | 处置 / 归属 |
|---|---|---|---|
| `run-tests.ps1` | 反例引用 | `blackbox-capabilities.md` §3 E2 的「文档原陈述」列**故意**保留错误名，与右列实测对照；真实入口是 `run-all-tests.ps1` | 不动（反例本身是证据） |

### 9.3 已接受已知项与检查盲区（**别当待办**）

1. **已接受已知项**：`scripts/consistency-check.sh` `[3/3]` 每次都会报「源码存在但无用例文档引用 **8/20** 函数」（`shouldAdvanceOnComplete`、`getNextReadingTarget`、`findChapterHeadings`、`classifyBridgeUrl`、`parseBridgeId`、`parseBridgeData`、`shouldStopBackground`、`stopButtonAction`）。这是**范围外 O5 的已接受项**，下一轮立项补用例「代码追溯」；在此之前该警告**不阻塞**门禁，`knowledge-map.json` 的 `meta.notes.usecase_gap_annotation` 提供文件级标注。
2. **检查盲区（重要）**：`[2/3]` 只核对 `CLAIM_RULES` 白名单里声明的**关键声明**（版本号 / 测试数 / 行数表），**不会**发现正文里散落的旧数字（如把 741/743/549 写成现状）。因此改文档时仍需人工：
   `grep -rn "463\|465\|941\|741\|743\|516\|549" docs/ AGENTS.md` → 命中项要么已带「历史快照」限定，要么改成指向 `overview.md` §6 的指针。
3. **口径联动（改一处必须同时改其余两处）**：


| 事实 | 唯一写入口 | 机器检查 |
|---|---|---|
| 行数上限 | `dependencies.md` §5 | `check_file_lines`（分级 `300/250/600/300`，`>800` 硬红线） |
| 逐文件行数 + 存量超限豁免 | `line-counts.md` §2 表格区 / §4 清单 | `doc-consistency-check.py [1/3]` / `check_file_lines` |
| 白名单与缺口 | 本文件 §2 / §3 | `check_doc_numbering` / `check_doc_index_islands` |
| 已知破损引用 | 本文件 §9.2 | `check_doc_broken_refs` |
