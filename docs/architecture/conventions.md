# 文档规范（conventions）

> **读者**：人 + AI。**不写**：产品内容（进 L1/L2）、历史（已删除）。
> **最后核验**：2026-11-06

---

## 1. 结构（唯一目录约定）

```
docs/
├── README.md              L0：一页纸 + 路由（唯一索引）
├── context.md             RCL：受管目录 + 五条铁律 + 改前必读（门禁依据）
├── adr/                   架构决策记录（accepted 生效；candidates/ 待审）
├── architecture/          人读契约层：overview / blackbox-capabilities / constraints /
│                          conventions / dependencies+line-counts（后两者为脚本生成的现状快照）
├── usecases/              验收口径（M01–M11 + README）
└── workflow/              研发流程（01 研发流程 / 11 质量门禁）
tools/rcl-hooks/           DSH 原生钩子插件（编辑前必读 context.md + ADR 候选捕获）
```

**判据**：代码结构/调用关系 → **查代码图谱（GitNexus）**，不写文档；外部依赖行为 → `architecture/blackbox-capabilities.md`；
为什么这么定 → `adr/`；怎么验收 → `usecases/`；改前须知 → `context.md`。

## 2. 编号缺口登记（**只登记，不补号**）

> 口径：`design/`、`workflow/` 内编号必须连续；删除造成的空号在处置列写「不补」即视为已登记。

| 目录 | 缺口 | 原因 | 处置 |
|---|---|---|---|
| design | 05 | 早期对抗审核并入 `design/17-测试体系与对抗式验证.md` 后删除 | 不补；新增接 35 |
| design | 12 | 书源引擎 WebView 版设计随 L4 删除（现行见 `design/34-规则引擎ArkTS化-L4.md`） | 不补 |
| design | 19 | 设计审计清单内容并入 `architecture/constraints.md` 后删除 | 不补 |
| design | 27 | 字号调节设计一次性文档，实现已并入 `design/07-阅读器.md` | 不补 |
| design | 32 | 播放状态机设计并入 `design/22-TTS播放状态机设计.md` 后删除 | 不补 |
| design | 33 | 音频架构审核为过程性报告，结论已进 `blackbox-capabilities.md` BB-01 | 不补 |
| design | 00 | 系统总览与里程碑属过程性内容，现状由 `architecture/overview.md` + `docs/README.md` 承担 | 不补 |
| design | 01 | 架构设计各节均已迁入 `architecture/`，原文件只剩指针 | 不补 |
| design | 24 | 内容标识驱动（targetChunk 单真相）并入 `architecture/constraints.md` §六 §12 | 不补 |
| design | 25 | 状态机 v2 并入 `architecture/constraints.md` §六 §3 | 不补 |
| design | 28 | 跨页后退审计为过程性报告，结论已并入 `architecture/constraints.md` §六 §5 | 不补 |
| design | 21 | 听书交互规则并入 `architecture/constraints.md` §六 §13 | 不补 |
| design | 29 | 书源检测清除方案为提案（已实施），现行为见 `design/09-书源管理.md` | 不补 |
| design | 30 | 换源当日任务缓存并入 `design/09-书源管理.md` 三链路一节 | 不补 |
| design | 31 | 搜书换源最终架构并入 `design/09-书源管理.md` 三链路一节 | 不补 |
| design | 06 | 书架与搜索：搜书管线见 `design/09`，书架/位置见 `design/13-书架与位置管理.md` | 不补 |
| design | 22 | 播放状态机并入 `architecture/constraints.md` §六 §3（白盒单篇） | 不补 |
| design | 23 | TTS 调用路径清单并入 `architecture/constraints.md` §六 §11 检查清单 | 不补 |
| design | 26 | 哑死重建并入 `architecture/constraints.md` §六 §5（恢复路径） | 不补 |
| workflow | 06 | 代码图谱规则已由 `dependencies.md` 与 depcruise 配置承接 | 不补 |
| workflow | 10 | AI 代码质量检查规则并入 `workflow/11-质量门禁.md` | 不补 |
| workflow | 12 | SkillHub 流程为外部工具约定，仓库不再维护 | 不补 |
| workflow | 13 | 自动化检查并入 `workflow/11-质量门禁.md` | 不补 |
| workflow | 14 | 技能体系与研发流程合并进 `workflow/01-研发流程.md` | 不补 |
| workflow | 15 | 研发流程提示词为一次性产物 | 不补 |
| workflow | 16 | 看门狗设计经验并入 `blackbox-capabilities.md` BB-01 与 `constraints.md` §六 | 不补 |
| design | 04,07,08,09,10,13,14,15,16,17,18,20 | 模块实现手册按 ADR-002 退役（改由图谱回答） | 不补 |
| design | 34 | L4 规则引擎迁移记录改写为 `docs/adr/ADR-001-rule-engine-arkts.md` | 不补 |
| design | 35,36,37,38,39,40,41 | 拆页产物随模块手册一并退役 | 不补 |
| design | 02,03,11 | 数据流/状态机/TTS 白盒并入 `architecture/overview.md` §8/§9 与 `constraints.md` §六，`docs/design/` 目录整体退役 | 不补 |
| workflow | 02,03,04,05,07,08,09,17 | 流程细节并入 `workflow/01-研发流程.md` 与 `workflow/11-质量门禁.md` | 不补 |

## 3. 命名白名单（**豁免孤岛/命名检查**）

| # | 例外对象 | 规则偏离 | 理由（为什么允许） | 谁维护 |
|---|---|---|---|---|
| 1 | `docs/architecture/*.md` | 英文名 + 无编号 | 架构入口跨工具约定；编号对 8 份文件无信息量 | 架构 owner |
| 2 | `docs/usecases/MNN-*.md` | `MNN-` 前缀 | `MNN` 是模块 ID，贯穿用例编号与代码追溯 | 用例 owner |
| 3 | `docs/reference/*` | 英文名/无编号/只读 | 外部证据原文，不参与维护与编号 | 不维护 |
| 4 | `docs/README.md` | 无编号 | L0 索引 | 文档 owner |

## 4. 内容规则（只写现状，不写过程）

| # | 规则 |
|---|---|
| R1 | **只写「现在是什么」**。禁止“最初/后来/曾考虑过/权衡后/暂时/待定”等过程叙述 |
| R2 | 一个决定只留**结论 + 一句原因**，不写备选方案对比 |
| R3 | 已废弃的实现（如 WebView 引擎）**直接删除相关段落**，不留“历史参考” |
| R4 | 数字只写一遍：行数 → `line-counts.md`；测试数/版本号 → `overview.md` §6 |
| R5 | 每篇文档头部固定 4 行：读者 / 不写什么 / 最后核验日期 / 关联代码路径 |
| R6 | 篇幅：L0 ≤120 行、`architecture/*` ≤250 行、`design/*` ≤400 行、`usecases/*` ≤400 行 |

## 5. 黑盒 vs 白盒（互斥，不得混写）

| | 黑盒条目（`blackbox-capabilities.md`） | 白盒文档（`architecture/`、`design/`） |
|---|---|---|
| 回答 | 外部依赖的可观测行为与硬约束 | 本仓库代码的结构与决策 |
| 内容 | ①黑盒名 ②为什么是黑盒 ③边界行为表 ④硬约束 ⑤取证命令 ⑥证据位置 ⑦核验日期 ⑧失效信号 | ①职责 ②对外 API/入口 ③数据流或时序 ④状态机 ⑤不变量 ⑥扩展点 ⑦UT 映射 |
| 判定 | 必须能用命令取证 | 必须能指向具体 `.ets` 文件 |

## 6. 文档行数上限

| 文档类别 | 上限 |
|---|---|
| 文档：常规（`docs/**`、根文档） | ≤400 行 |
| README.md / AGENTS.md（索引类） | ≤150 行 |

### 6.2 文档存量超限登记（**只登记，不豁免质量**）

> 第一列写仓库相对路径（支持 glob），超限但已登记的文件不阻断门禁。

| 路径 | 实测 | 处置 |
|---|---|---|
| `AGENTS.md` | 163 行 | 索引类超限，随下次精简 |
| `docs/usecases/M02-阅读翻页.md` | 462 行 | 用例文档按场景连续编号，拆页会切断 B01-B29 序列 |
| `docs/usecases/M03-听书播放.md` | 505 行 | 同上（C01-C31） |

## 7. L0 索引规则

- 唯一索引：`docs/README.md`，每个现行文档一行（6 列：路径/类型/编号/一句话/权威|专题/状态）
- 状态只允许 `现行`；废弃即删除文件，不留历史条目
- 索引行数 ≤ 文档总数 + 20

## 8. 机器校验（门禁接线）

| 检查 | 脚本 | 失败条件 |
|---|---|---|
| 索引↔文件、编号、白名单、破损引用 | `scripts/lint-check.py` | 任一不符 |
| 行数对账 / 用例追溯 | `scripts/doc-consistency-check.py` | 与实测不符 |
| 黑盒条目 8 字段 | `scripts/doc-blackbox-check.py` | 字段缺失 / 失效信号失败 |
| 反幻觉 | `scripts/claim-audit.py` | 文档数字/路径与实测不符 |
| AI 代码质量 | `scripts/slop-scan.sh` | slop 命中 |

### 8.1 一次跑全

```bash
bash scripts/consistency-check.sh
python scripts/lint-check.py
python scripts/doc-blackbox-check.py
bash scripts/slop-scan.sh
```

## 9. 已知破损引用登记

| 引用（仓库内不存在） | 类别 | 理由 | 处置 |
|---|---|---|---|
| `run-tests.ps1` | 反例 | `blackbox-capabilities.md` 故意保留的错误入口名，用作对照 | 不动（反例本身是证据） |
