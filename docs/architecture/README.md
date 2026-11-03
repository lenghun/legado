# 架构文档 · 唯一权威入口

> **本目录是「架构如何组织」这组事实的唯一写入口。** 其余文档（`AGENTS.md`、`docs/design/00`、`docs/design/01`、`docs/analysis/02`、`docs/README.md`、各专题目录子索引）**只允许写一行指针**，不得复制本目录的表格与数字。
> **为什么**：腐化的根因不是文档缺失，而是同一事实有多个写入口（计划 `.expert-plans/26-doc-cleanup-plan.md` §0 结论 1；台账 `docs/reports/文档治理基线盘点-2026-11-03.md` §4 事实源登记表）。
> **读者**：人 + AI（`docs/reports/文档治理基线盘点-2026-11-03.md` §9 D8 裁决）。
> **维护**：本目录文件 ≤400 行/篇（D5 裁决，见 `dependencies.md` §5）。

---

## 1. 本目录文件

| 文件 | 回答什么问题 | 维护方式 |
|------|--------------|----------|
| `README.md` | 先读哪个、什么事实归谁、怎么防复发 | 人工（低频） |
| `overview.md` | 系统身份、进程边界、分层、启动时序、关键数据流索引、规模与测试事实 | 人工（版本迭代时） |
| `modules.md` | 有哪些模块、在哪个层、是否单例、关键 API、对应哪个 .ets | 人工（改代码时同步） |
| `dependencies.md` | 依赖规则、INV-01~07 不变量与守护命令、行数红线口径、外部依赖隔离 | 人工（不变量变更时） |
| `line-counts.md` | 每个 .ets 的职责/上限/实测行数 | **脚本生成，禁止手工维护** |
| `invariants.md` | INV-01~07 原始登记（2026-09-27 建）；正文已并入 `dependencies.md` | 冻结，仅作历史锚点 |
| `blackbox-capabilities.md` | 7 条黑盒（TTS 引擎 / WebView 内核 / AVSession 焦点 / Legado 运行时 / 文件编码 / 后台内存 + 开发环境 loopback）的边界行为、硬约束、取证命令、失效信号 | 人工（黑盒行为变化或证据文档改名时） |
| `conventions.md` | 文档怎么编号 / 命名 / 登记 / 建黑盒条目 / 判行数超限 / 处理凭据（白名单 12 条） | 人工（规则变更时） |
| `how-to-read.md` | 三条阅读路径（新 Agent 上手 / 改功能 / 排障） | 人工（低频） |
| `knowledge-map.json` | **机器可读**知识图谱：6 类节点（代码/文档/用例/测试/模块/黑盒）+ 4 类语义边（落实为 6 种 kind，含 usecase-test；每条边带 strength=literal/curated） | 脚本化重建（`meta.notes.regen`） |

> 目录命名例外说明：`README/overview/modules/dependencies/line-counts/invariants` 为英文名，是 T2 任务书指定名；本目录其余文件（如 T3 的 `blackbox-capabilities.md`）同为英文名，新增文件若走中文命名则需在 `conventions.md` 登记。该例外已交 T4（见 `.expert-plans/T2-索引需求.md`）。
> 本目录共 **9** 个 md + **1** 个 json：本文件 + overview/modules/dependencies/line-counts/invariants（6 个）+ T3 的黑盒图谱 + conventions + how-to-read，另有 `knowledge-map.json`。**迁移与删除记录不单独建文件，见本文件 §6**。

---

## 2. 三条阅读路径

**A. 新 Agent / 新人上手（30 分钟）**
`README.md`（本文件，5 分钟）→ `overview.md` §1–§4（系统身份/进程边界/分层/启动时序）→ `modules.md` §2（模块清单）→ `line-counts.md`（看清哪里是雷区）→ 需要看实现细节时再跳 `docs/design/`。

**B. 改代码前（硬要求，AGENTS.md 已引用）**
`dependencies.md` §3（INV-01~07：违反哪条会被拦）→ `docs/analysis/02-架构约束.md`（ArkTS 严格模式/颜色/回调/持久化细则）→ `modules.md` §2（要动的模块职责与 API）→ `codegraph explore <file>`（blast radius）。

**C. 排障 / 查历史决策**
`overview.md` §2（进程边界：先判断是 App 内还是系统侧）→ `docs/design/23-TTS调用路径清单.md` / `docs/analysis/06-TTS锁屏问题架构分析.md`（现象级）→ `docs/design/01-架构设计.md` §八（ADR-1~6：哪些决策不可逆）→ `docs/analysis/04-错题记录.md`。

---

## 3. 单一事实源分工（其余位置只能写指针）

| 事实 | 唯一权威 | 取法（可复跑） |
|------|----------|----------------|
| 版本号 / versionCode | `AppScope/app.json5` | `grep -E "versionName\|versionCode" AppScope/app.json5` → 2.3.15 / 1002125 |
| 当前 HEAD | `git` | `git rev-parse --short HEAD` → `5fcca35` |
| node UT 数量 | `npm run test:node` 末行 | `npm run test:node \| tail -1` → `Total: 601 PASS: 601 FAIL: 0` |
| 设备 UT 数量 | `entry/src/ohosTest/ets/test/Ability.test.ets` | `grep -c "^\s*it(" …` → 925（`describe` 71） |
| 模块 / 用例清单 | `modules.md` | 见该文件 §2、§6 |
| 每个 .ets 行数与上限 | `line-counts.md` | 见该文件 §3 生成命令 |
| 不变量 INV-01~07 | `dependencies.md` §3 | `npx dependency-cruiser "entry/src/main/ets/**/*.ets" --config .dependency-cruiser.cjs` |
| 黑盒能力与失效信号 | `blackbox-capabilities.md` | `bash .expert-plans/T3-证据核验.sh` → `PASS=106 FAIL=0` |
| 文档编号 / 白名单 / 登记规则 | `conventions.md` | 见该文件 §1–§4（白名单 12 条） |
| 代码文件 ↔ 文档 / 用例 / 测试 / 黑盒 的映射 | `knowledge-map.json` | `python -c "import json;d=json.load(open('docs/architecture/knowledge-map.json',encoding='utf-8'));print(len(d['nodes']),len(d['edges']))"` |
| 代码图谱新鲜度（codegraph） | `codegraph status` | Files **126** / Nodes **2,130** / Edges **12,718**（2026-11-03 T4 刷新；刷新前 119 / 2,021 / 13,802） |
| 分层与进程边界 | `overview.md` | 见该文件 §2、§3 |

> 口径铁律（D4 裁决，台账 §8）：**node UT 与设备 UT 永不混称「UT」**。历史口径 463 / 465 / 941 / 741 / 743 / 516 / 549 一律作废，见本文件 §6。

---

## 4. 这里没有的东西（去哪找）

| 想找 | 去哪 |
|------|------|
| 端到端数据流 F1–F7（搜索/导入/阅读/TTS/换源/后台/页码） | `docs/design/02-数据流.md` §四 |
| 状态机（TTS 三态 / ReaderPage / 搜索 / 睡眠定时） | `docs/design/03-状态机.md` |
| 算法（分页/排序/解析/分块/LRU…） | `docs/design/04-算法设计.md` |
| ArkTS 严格模式、颜色、组件加载、WebView bridge、TTS 回调、AVSession、持久化、搜索、书源导入细则 | `docs/analysis/02-架构约束.md` |
| 外部黑盒的边界行为与取证方法 | `docs/architecture/blackbox-capabilities.md`（T3 交付） |
| 功能用例（做什么） | `docs/usecases/`（10 模块 163 项） |
| 为什么这么做（需求/风险/决策） | `docs/analysis/`（01/05/06/07/08/09/27） |
| 文档编号与登记规范 | `docs/architecture/conventions.md`（T4 交付） |

---

## 5. 维护规则（防复发，四条）

1. **行数只能由命令写入**：`line-counts.md` 的表格区由该文件 §3 的生成命令重写，手工改行数即视为违规（校验器 `scripts/doc-consistency-check.py` 会把「文档值 ≠ 实测值」判为错误）。
2. **禁止复制表格**：其他文档引用本目录内容时只写「见 `docs/architecture/<文件>.md`」一行，不复制数字。新增第二处行数/测试数/版本表即复发（计划 §4.2 表）。
3. **新增架构事实先在本目录登记**，再改代码；改代码后同步 `modules.md` 与 `line-counts.md`。
4. **单 owner**：`docs/README.md` 归 T4；本目录 6 份冻结文件（README/overview/modules/dependencies/line-counts/invariants）归架构 owner；`blackbox-capabilities.md` 归 T3。

> 依据：本文件每条结论的证据都在被引用文件的行号上；目录/文件形态依据 `.expert-plans/26-doc-cleanup-plan.md` §2 T2 与 `.expert-taskboards/read-listen-docs.json` 条目 T2。

---

## 6. 来源与迁移记录（旧文去向 / 删除清单 / 回滚）

> 收敛铁律（计划 §5.1-R1）：**先建新权威 → 再把旧文指针化 → 最后才允许删减**，每步独立可回滚。本节即这三步的账本。

### 6.1 每步的回滚方式

```bash
# 第 1 步「建新权威」的回滚：删掉本目录新增的 5 个文件即可（它们不产生依赖）
git status --porcelain docs/architecture/     # 确认只有新增
# 第 2/3 步「指针化 + 删减」的回滚：单文件取回原文（HEAD 5fcca35 保留全部旧文）
git show 5fcca35:docs/design/00-系统总览.md > docs/design/00-系统总览.md
git show 5fcca35:docs/design/01-架构设计.md > docs/design/01-架构设计.md
git show 5fcca35:docs/analysis/02-架构约束.md > docs/analysis/02-架构约束.md
git show 5fcca35:AGENTS.md > AGENTS.md
```

### 6.2 重复源指针化对照（4 处）

| 旧写入口 | 行数变化 | 迁出的架构内容去向 | 保留的领域内容 |
|----------|---------|--------------------|----------------|
| `docs/design/00-系统总览.md` | 251 → 90（-64%） | 架构图/文件结构/通信机制 → `overview.md` §2–§3、`modules.md`；技术约束 → `analysis/02`；行数 → `line-counts.md` | 使用指南、历史 Phase A–D 里程碑、已知问题（历史） |
| `docs/design/01-架构设计.md` | 477 → 199（-58%） | 四层/禁则 → `overview.md` §3；依赖图 → `codegraph`；模块职责矩阵 → `modules.md`；行数表 → `line-counts.md`；初始化时序 → `overview.md` §4；单例约定 → `modules.md` §2；外部依赖表 → `dependencies.md` §4；MainPage 契约 → `modules.md` §4 | 设计目标、4 条结构观察、3 条初始化硬约束、扩展点 §七、**ADR-1~6**（含 ADR-3 废弃标注） |
| `docs/analysis/02-架构约束.md` | 393 → 221（-44%） | **行数表（40 行）→ `line-counts.md`（74 行全覆盖）**；分层 → `overview.md`；初始化顺序 → `overview.md` §4；纯函数提取表 → `modules.md` §3；StyleSpec 63 项明细 → 仅存 `git show 5fcca35:` 副本 | ArkTS 严格模式、颜色、组件加载、WebView bridge、**TTS 回调（按 playType:1 重写）**、AVSession、持久化、搜索、书源导入、StyleSpec 结论摘要、AI 可读性 |
| `AGENTS.md`（文档体系/项目文档索引/架构原则/SSOT/TTS 架构 5 节） | 211 → 见 `wc -l AGENTS.md` | 索引与架构事实全部改为**一行指针**指向本目录 | 环境/编译/日志标签/技能体系/核心约束（保留，均为项目特有） |

### 6.3 删除清单（D1 裁决：直接删除，不归档）

执行前已确认**唯一事实已迁入权威文件**；恢复命令全部可用（HEAD `5fcca35` 保存原文件）。

| # | 路径 | 原行数 | 唯一事实去向 | 恢复命令 |
|---|------|-------:|--------------|----------|
| 1 | `PROGRESS.md` | 95 | 进度 → `git log --oneline`；数字 → `overview.md` §6 | `git show 5fcca35:PROGRESS.md > PROGRESS.md` |
| 2 | `findings.md` | 106 | 打磨发现 → `git log`；数字 → `overview.md` §6 | `git show 5fcca35:findings.md > findings.md` |
| 3 | `task_plan.md` | 45 | 状态机重构结论 → `docs/design/25-状态机驱动架构v2.md` | `git show 5fcca35:task_plan.md > task_plan.md` |
| 4 | `docs/design/05-对抗审核.md` | 148 | 对抗方法论 → `docs/design/17-测试体系与对抗式验证.md`；其「纯函数死代码」等审核发现 → 本目录 `modules.md` §7（零引用清单）；完整审核记录以 git 历史为唯一副本 | `git show 5fcca35:docs/design/05-对抗审核.md > "docs/design/05-对抗审核.md"` |
| 5 | `docs/reports/搜索乱象诊断-2026-10-24.md`（合并删） | 18 | **已并入** `docs/reports/14-搜索脏数据取证.md` 的「合并归档」节（4 条病象 + 3 条修复策略） | `git show 5fcca35:docs/reports/搜索乱象诊断-2026-10-24.md > …` |
| 6 | `docs/design/搜索结果页架构审视与优化方案-2026-10-24.md`（合并删） | 95 | **已并入** `docs/reports/14-搜索脏数据取证.md`「合并归档」节（根因 + 三层责任 + 落地核验）；实现落点 `entry/src/main/ets/pages/components/SearchResultsList.ets:43` | `git show 5fcca35:docs/design/搜索结果页架构审视与优化方案-2026-10-24.md > …` |

### 6.4 作废口径登记（新旧对照，禁止再写旧值）

| 事实 | 作废值 | 现行值 | 权威 |
|------|--------|--------|------|
| node UT | 463 / 465 / 516 / 549 / 741 / 743 / 941 | **601** | `overview.md` §6 |
| 设备 UT | 「925 项 UT」（混称） | **925 `it()` / 71 `describe()`（设备 UT，单列）** | `overview.md` §6 |
| 用例数 | 123 / 128 | **163** | `modules.md` §5 |
| 行数红线 | 「每个文件 <250 行」 | 分级上限（300/250/600/>800 拆分） | `dependencies.md` §5 |
| TTS 播放模式 | `playType:0` + AudioRenderer 自播 | **`playType:1` 系统播放** | `overview.md` §7、`analysis/02` §七 |
| TTS 单次上限 | 10,000 字符 | **8000** 字符 | `overview.md` §7 |
| design 编号范围 | 「00-26 连续」/「00-28」 | **00–33**（05 缺口不补；29–33 为 D2 重编号） | `conventions.md` §1–§2 |
| 测试脚本名 | 旧名 `run-tests`（文件从不存在） | `run-all-tests.ps1` | `AGENTS.md`『编译环境』 |
