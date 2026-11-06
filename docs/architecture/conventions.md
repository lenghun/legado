# 文档规范（conventions）

> **读者**：人 + AI。**不写**：产品内容（进 L1/L2）、历史（已删除）。
> **最后核验**：2026-11-06

---

## 1. 结构（唯一目录约定）

```
docs/
├── README.md             L0：一页纸 + 路由（唯一索引）
├── architecture/         白盒 L1：overview / modules / constraints / dependencies /
│                         line-counts / blackbox-capabilities / conventions / how-to-read
├── design/               白盒 L2：单模块/单机制手册（NN-中文名.md）
├── usecases/             用例：MNN-模块名.md（每个模块一篇）
├── workflow/             研发流程：NN-中文名.md（与产品内容分开）
└── reference/            L3 证据：外部引擎原文、抓包样本等只读资料（不维护）
```

**判据**：写「我们自己代码怎么搭」→ `architecture/` 或 `design/`；写「外部世界怎么动」→ `architecture/blackbox-capabilities.md`；写「怎么验证」→ `usecases/`。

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
| design | 24 | 内容标识驱动（targetChunk 单真相）并入 `design/11-语音听书引擎.md` §12 | 不补 |
| design | 25 | 状态机 v2 并入 `design/11-语音听书引擎.md` §3 | 不补 |
| design | 28 | 跨页后退审计为过程性报告，结论已并入 `design/11` §5 | 不补 |
| design | 21 | 听书交互规则并入 `design/11-语音听书引擎.md` §13 | 不补 |
| design | 29 | 书源检测清除方案为提案（已实施），现行为见 `design/09-书源管理.md` | 不补 |
| design | 30 | 换源当日任务缓存并入 `design/09-书源管理.md` 三链路一节 | 不补 |
| design | 31 | 搜书换源最终架构并入 `design/09-书源管理.md` 三链路一节 | 不补 |
| design | 06 | 书架与搜索：搜书管线见 `design/09`，书架/位置见 `design/13-书架与位置管理.md` | 不补 |
| design | 22 | 播放状态机并入 `design/11-语音听书引擎.md` §3（白盒单篇） | 不补 |
| design | 23 | TTS 调用路径清单并入 `design/11-语音听书引擎.md` §11 检查清单 | 不补 |
| design | 26 | 哑死重建并入 `design/11-语音听书引擎.md` §5（恢复路径） | 不补 |
| workflow | 06 | 代码图谱规则已由 `dependencies.md` 与 depcruise 配置承接 | 不补 |
| workflow | 10 | AI 代码质量检查规则并入 `workflow/11-质量门禁.md` | 不补 |
| workflow | 12 | SkillHub 流程为外部工具约定，仓库不再维护 | 不补 |
| workflow | 13 | 自动化检查并入 `workflow/11-质量门禁.md` | 不补 |
| workflow | 14 | 技能体系与研发流程合并进 `workflow/01-研发流程.md` | 不补 |
| workflow | 15 | 研发流程提示词为一次性产物 | 不补 |
| workflow | 16 | 看门狗设计经验并入 `blackbox-capabilities.md` BB-01 与 `constraints.md` §六 | 不补 |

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
> 下列 9 篇均为模块手册，内容为现状接口/实现约束；拆分计划：先拆「实现思路」到子页，再拆「状态管理」。

| 路径 | 实测 | 处置 |
|---|---|---|
| `AGENTS.md` | 163 行 | 索引类超限，随下次精简 |
| `docs/design/10-设置与自测.md` | 655 行 | 模块手册，待拆「实现思路/状态管理」子页 |
| `docs/design/09-书源管理.md` | 606 行 | 模块手册，待拆「实现思路/状态管理」子页 |
| `docs/design/13-书架与位置管理.md` | 604 行 | 模块手册，待拆「实现思路/状态管理」子页 |
| `docs/usecases/M03-听书播放.md` | 505 行 | 模块手册，待拆「实现思路/状态管理」子页 |
| `docs/design/04-算法设计.md` | 502 行 | 模块手册，待拆「实现思路/状态管理」子页 |
| `docs/design/15-媒体会话与后台播放.md` | 479 行 | 模块手册，待拆「实现思路/状态管理」子页 |
| `docs/usecases/M02-阅读翻页.md` | 462 行 | 模块手册，待拆「实现思路/状态管理」子页 |
| `docs/design/14-缓存与预加载.md` | 441 行 | 模块手册，待拆「实现思路/状态管理」子页 |
| `docs/design/16-本地书籍与TXT解析.md` | 436 行 | 模块手册，待拆「实现思路/状态管理」子页 |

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
