# ADR（架构决策记录）

> **读者**：想知道“为什么现在是这样”的人/Agent。**不写**：实现细节（看代码图谱）、过程推演。
> 每个 ADR：Status / Context / Decision / Consequences / Agent constraint（可执行的 MUST/MUST NOT）。

## 状态约定

| 状态 | 含义 |
|---|---|
| `candidate` | 自动捕获或人工新提，待审 |
| `accepted` | 已拍板，约束对 Agent 生效 |
| `superseded` | 被新 ADR 取代（保留原文件，链接到新的） |

## 索引

| 编号 | 标题 | 状态 |
|---|---|---|
| [ADR-001](ADR-001-rule-engine-arkts.md) | 书源规则引擎改为纯 ArkTS，不执行源脚本 | accepted |
| [ADR-002](ADR-002-docs-strategy.md) | 文档分层：少量人读 + 机器可读（图谱/上下文/ADR） | accepted |
| [ADR-003](ADR-003-code-graph-arkts.md) | 代码图谱接入 GitNexus，并为 ArkTS(.ets) 打扩展补丁 | accepted |
| [ADR-004](ADR-004-bg-no-rebuild.md) | 退后台不再销毁重建 TTS 引擎（消除 1~3s 静默） | accepted |
| [ADR-005](ADR-005-js-subset-evaluator.md) | 用受限表达式求值器替代「一律不执行脚本」 | accepted |
| [ADR-006](ADR-006-engine-compat-expansion.md) | 规则引擎兼容性扩展（模板/选择器/JSON/兜底/Cookie/base64/XPath/ajax） | accepted |
| [ADR-007](ADR-007-tts-state-property-tests.md) | TTS 状态机用性质测试 + 显式状态探索（不是形式化证明） | accepted |
| [ADR-008](ADR-008-ttsmanager-split-decision.md) | TTSManager 暂不拆到 400 行以内（附触发条件与拆分顺序） | accepted |
