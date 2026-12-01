# 开源听书 · 文档（L0）

> **读者**：先读这里。人读层 8 篇；「代码怎么实现/谁调用谁」查代码图谱（GitNexus），不写进文档。
> **最后核验**：2026-11-25 ｜ 代码图谱（GitNexus，索引随提交刷新）｜ 文档 34 篇
> **可视化版本**：`docs-html/index.html`（由 `python scripts/docs-html.py` 生成，含全部文档与交互式架构图）

## 1. 这是什么（30 秒）

HarmonyOS NEXT 小说听书 App：导入 Legado 书源 → 搜索开书 → TTS 听书（后台/锁屏可播）→ 本地 TXT。
核心链：`BookSourceEngine`(门面) → `ArkBookSourceEngine`(纯 ArkTS 规则引擎) → `TTSManager`(朗读) → `AVSessionManager`(后台/通知栏)。

## 2. 阅读路径

| 我要… | 读 |
|---|---|
| 动代码前先知道什么不能违反 | [`context.md`](context.md) → [`architecture/constraints.md`](architecture/constraints.md) |
| 搞懂整体怎么跑（含 7 条主链路 / 4 台状态机） | [`architecture/overview.md`](architecture/overview.md) |
| ArkUI/ArkTS 审查清单 | [`architecture/arkui-review-rules.md`](architecture/arkui-review-rules.md) |
| 查某个函数的调用者/影响面 | **代码图谱**：`gitnexus` MCP（`context` / `impact`），见 ADR-003 |
| 查外部依赖（TTS/AVSession/内存/编码）的坑 | [`architecture/blackbox-capabilities.md`](architecture/blackbox-capabilities.md) |
| 查“为什么这么设计” | [`adr/`](adr/README.md) |
| 查验收口径 | `usecases/` + 测试代码 |
| 跑门禁/提交流程 | [`workflow/11-质量门禁.md`](workflow/11-质量门禁.md) ｜ [`workflow/12-流程与门禁审查.md`](workflow/12-流程与门禁审查.md) ｜ [`workflow/13-验证手册.md`](workflow/13-验证手册.md) |

## 3. 文档清单（31 篇正文 + 本索引 = 32 篇）

| 路径 | 类型 | 一句话内容 |
|------|------|------------|
| `docs/context.md` | 核心 | Context：read-listen（开源听书） |
| `docs/adr/ADR-001-rule-engine-arkts.md` | ADR | ADR-001：书源规则引擎改为纯 ArkTS，不执行源脚本 |
| `docs/adr/ADR-002-docs-strategy.md` | ADR | ADR-002：文档分层——少量人读 + 机器可读 |
| `docs/adr/ADR-003-code-graph-arkts.md` | ADR | ADR-003：代码图谱接入 GitNexus，并为 ArkTS(.ets) 打扩展补丁 |
| `docs/adr/ADR-004-bg-no-rebuild.md` | ADR | ADR-004：退后台不再销毁重建 TTS 引擎 |
| `docs/adr/ADR-005-js-subset-evaluator.md` | ADR | ADR-005：用「受限表达式求值器」替代「一律不执行脚本」 |
| `docs/adr/ADR-006-engine-compat-expansion.md` | ADR | ADR-006：规则引擎兼容性扩展（模板/选择器/JSON/兜底/Cookie/base64 |
| `docs/adr/ADR-007-tts-state-property-tests.md` | ADR | ADR-007：TTS 状态机性质测试 + 显式状态探索（不是形式化证明） |
| `docs/adr/ADR-008-ttsmanager-split-decision.md` | ADR | ADR-008：TTSManager 暂不拆到 400 行以内（触发条件与拆分顺序） |
| `docs/adr/README.md` | ADR | ADR（架构决策记录） |
| `docs/architecture/arkui-review-rules.md` | 架构 | ArkUI/ArkTS 审查规则（吸收自 Open Code Review 内置规则包） |
| `docs/architecture/blackbox-capabilities.md` | 架构 | 黑盒能力图谱（Blackbox Capabilities） |
| `docs/architecture/constraints.md` | 架构 | 架构约束与实现细则（constraints） |
| `docs/architecture/conventions.md` | 架构 | 文档规范（conventions） |
| `docs/architecture/dependencies.md` | 架构 | 依赖规则与不变量（dependencies） |
| `docs/architecture/line-counts.md` | 架构 | 行数表（line-counts） |
| `docs/architecture/overview.md` | 架构 | 架构总览（overview） |
| `docs/usecases/M01-导入搜索.md` | 验收 | M01 导入与搜索 — 用例文档（A01-A21） |
| `docs/usecases/M02-阅读翻页.md` | 验收 | M02 阅读翻页 — 用例文档（B01-B15） |
| `docs/usecases/M03-听书播放.md` | 验收 | M03 听书播放 — 用例文档（C01-C20） |
| `docs/usecases/M04-断点续读.md` | 验收 | M04 断点续读 — 用例文档（D01-D10） |
| `docs/usecases/M05-换源.md` | 验收 | M05 换源 — 用例文档（E01-E10） |
| `docs/usecases/M06-书源管理.md` | 验收 | M06 书源管理 — 用例文档（F01-F10） |
| `docs/usecases/M07-书架管理.md` | 验收 | M07 书架管理 — 用例文档（G01-G10） |
| `docs/usecases/M08-设置缓存.md` | 验收 | M08 设置与缓存 — 用例文档（H01-H08） |
| `docs/usecases/M09-异常边界.md` | 验收 | M09 异常与边界 — 用例文档（I01-I15） |
| `docs/usecases/M10-睡眠定时.md` | 验收 | M10 睡眠定时 — 用例文档（J01-J05） |
| `docs/usecases/M11-规则引擎.md` | 验收 | M11 规则引擎与正文抓取 — 用例文档（R01-R12） |
| `docs/usecases/README.md` | 验收 | 用例文档索引（本目录说明） |
| `docs/workflow/01-研发流程.md` | 流程 | 开发工作流 |
| `docs/workflow/11-质量门禁.md` | 流程 | 质量门禁 |
| `docs/workflow/12-流程与门禁审查.md` | 流程 | 门禁审查记录（历史快照+逐轮修订；当前口径以 `workflow/11` 为准） |
| `docs/workflow/13-验证手册.md` | 流程 | 唯一验证命令入口：本地/提交前/编译/设备 UT/验收/音频排查 |
