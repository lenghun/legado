# 打磨计划 — 5轮skill验证

## 目标
逐个验证12个skill是否真正有效，输出打磨效果报告。

## Phase 1: 文件名乱码 + 书源导入回归验证
- **技能链**: lifecycle-hooks → grill-me → planning-with-files → tiered-delegation → TDD → build → test → verify
- **状态**: in_progress
- **失败条件**: build失败, test失败, UT覆盖不足
- **验证项**: 7个文件名UT, 8个书源解析UT

## Phase 2: TTS朗读流程 + AVSession防抖验证
- **技能链**: grill-me → systematic-debugging → TDD → build → test → verify
- **状态**: pending
- **验证项**: 13个AVSession测试, 锁屏/stop事件/空章节/网络超时

## Phase 3: 章节加载放宽验证
- **技能链**: grill-me → systematic-debugging → TDD → rca-check.py
- **状态**: pending
- **验证项**: 0章/1章/空内容/非法内容/网络失败

## Phase 4: 风格一致性 + 代码审查
- **技能链**: requesting-code-review → verify → 风格审核报告
- **状态**: pending
- **验证项**: 22个不一致项状态

## Phase 5: 发布流程端到端
- **技能链**: lifecycle-hooks → release.ps1 → rca-check.py → honesty-discipline
- **状态**: pending
- **验证项**: 全流程端到端

## Comparable Projects
| Project | Approach | Transferable | NOT copyable |
|---------|----------|---------------|--------------|
| obra/superpowers | TDD+systematic-debugging | test-first, 4-phase debug | 其pytest场景, ArkTS用ohosTest |
| Game-Studios | 3层委托 | 方向→拆解→实现 | 49 agent太重 |

## Pre-Mortem
| 风险 | 概率 | 影响 | 缓解 |
|------|------|------|------|
| build.ps1超时 | 低 | 高 | 设置合理timeout |
| skill描述与实际不符 | 中 | 中 | 记录差异, patch skill |
| AVSession逻辑难以静态验证 | 中 | 中 | 读代码+UT关键词双验证 |

## Cost Reality
- Prototype: 验证已有功能, 零新增成本
- Launch: 5轮 × ~5min = ~25min
- Growth: N/A (验证任务非产品)
