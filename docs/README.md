# 文档体系总索引

> 三类文档 + 流程规范 + 报告。细节在子目录，本文件是索引。

## 目录结构

```
docs/
├── README.md              ← 本文件（总索引）
├── usecases/              ← 用例文档（定义软件"做什么"）
│   └── M03-听书播放.md     ← 模板范例（20 项 7 字段全细节）
├── analysis/              ← 分析文档（定义"为什么这么做"）
│   ├── 02-architecture-constraints.md   ← 架构约束
│   ├── 03-mistake-prevention.md         ← 踩坑笔记
│   ├── 04-mistake-notebook.md           ← 错题记录
│   └── 05-module-features-matrix.md     ← 模块特性 × 业界对比
├── design/                ← 设计文档（定义"怎么做"）
│   └── 00-software-overview.md          ← 系统总览
├── workflow/              ← 流程规范
│   ├── 01-workflow.md                  ← 9 阶段研发流程
│   ├── 05-doc-first-flow.md            ← 文档优先流程（硬约束）
│   ├── 06-codegraph-rules.md           ← CodeGraph 使用规则
│   ├── 07-test-constraints.md          ← 测试约束
│   └── 10-ai-slop-checklist.md         ← Slop 检查清单
├── reports/               ← 验证报告
│   └── 09-test-coverage.md             ← 覆盖率报告
└── _legacy/               ← 旧文档归档
    └── 08-test-cases-old.md            ← 旧用例（已拆分到 usecases/）
```

## 文档优先流程

> **改功能必须先改文档，再编码。** 详见 `workflow/05-doc-first-flow.md`。

```
用例先行 → 分析跟进 → 设计落地 → 编码 → 验证回填 → 文档同步
```

## 三类文档边界

| 类型 | 用途 | 颗粒度 | 位置 |
|------|------|--------|------|
| **用例** | 软件做什么（外部行为） | 场景级，7 字段 | `usecases/` |
| **分析** | 为什么这么做（需求/风险/决策） | 需求级 + 决策级 | `analysis/` |
| **设计** | 怎么做（接口/数据流/算法） | 模块级 + 接口级 | `design/` |

## 用例文档模板

每项用例 7 字段：前置条件 / 操作步骤 / 输入 / 期望结果 / 实际证据 / 状态 / 代码追溯。
模板范例：`usecases/M03-听书播放.md`

## 渐进式补充

不要求一次写全。改某个功能时，只更新该功能相关的文档。验证一个模块时，补全该模块的用例细节。
