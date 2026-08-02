# AGENTS.md — 开源听书 App

## 项目概述

开源听书是一个 HarmonyOS NEXT 6.1+ 的小说听书应用。导入 Legado Tauri .js 书源，搜索小说，TTS 朗读，后台连续听书。

- **Bundle Name**: `com.legadoTeam.app`
- **App 名称**: 开源听书
- **平台**: HarmonyOS NEXT API 24
- **语言**: ArkTS（严格模式）
- **工程目录**: `.`（根目录即 DevEco 工程）

## 目录结构

```
read-listen/              ← git 根目录 = DevEco 工程根目录
├── build-profile.json5   ← DevEco 工程配置
├── hvigorfile.ts         ← 构建脚本
├── oh-package.json5      ← 依赖管理
├── AppScope/             ← 应用级资源
├── entry/                ← 主模块
│   └── src/
│       ├── main/ets/
│       │   ├── common/   ← 业务逻辑（纯函数 + 单例，可测试）
│       │   ├── entryability/
│       │   └── pages/    ← UI 组件（薄，委托给 common/）
│       └── ohosTest/ets/ ← 测试代码
├── AGENTS.md             ← 本文件（项目指令索引）
├── CLAUDE.md             ← 指向 AGENTS.md
├── run-tests.ps1         ← 强制验证脚本
├── test-reports/         ← 测试报告归档（git忽略，本地回溯）
├── docs/                 ← 文档体系（三类：用例/分析/设计 + 流程/报告）
│   ├── README.md         ← 文档体系总索引
│   ├── usecases/         ← 用例文档（按模块拆，7字段全细节）
│   ├── analysis/         ← 分析文档（需求/风险/数据模型/约束/ADR）
│   ├── design/           ← 设计文档（架构/接口契约/数据流/算法）
│   ├── workflow/         ← 流程规范（工作流/文档优先/测试约束/Slop）
│   ├── reports/          ← 验证报告（覆盖率/验证结果）
│   └── _legacy/          ← 旧文档归档（迁移参考）
└── PROGRESS.md           ← 进度跟踪
```

## 文档体系（2026-08-02 重构）

**三类文档 + 流程规范 + 报告**，细节在子目录，顶层是索引。

### 文档优先硬约束

> **改功能必须先改文档，再编码。** 详见 `docs/workflow/05-doc-first-flow.md`。
> 流程：用例先行 → 分析跟进 → 设计落地 → 编码 → 验证回填 → 文档同步。

### 渐进式文档读取

按需读取，不要一次全读：

| 文档 | 路径 | 何时读 |
|------|------|--------|
| **文档优先流程** | `docs/workflow/05-doc-first-flow.md` | **改任何功能前必读** — 先文档后编码硬约束 |
| 研发工作流 | `docs/workflow/01-workflow.md` | 开始工作前 — 9 阶段研发流程 + TDD + 模拟器闭环 |
| 用例总索引 | `docs/usecases/` | 改功能前 — 找对应模块用例，先改用例再编码 |
| 用例模板范例 | `docs/usecases/M03-听书播放.md` | 写用例时参考 7 字段模板 |
| 架构约束 | `docs/analysis/02-architecture-constraints.md` | **修改代码前必读** — 分层/ArkTS/通信机制 |
| 模块特性矩阵 | `docs/analysis/05-module-features-matrix.md` | 修改BUG/增加特性前 — 先查业界方案 |
| 踩坑笔记 | `docs/analysis/03-mistake-prevention.md` | 修改代码前 — 踩过的坑 |
| 错题记录 | `docs/analysis/04-mistake-notebook.md` | 修改代码前 — 错题记录 |
| 系统总览 | `docs/design/00-software-overview.md` | 了解项目全貌 — 架构 + 功能 + 使用指南 |
| CodeGraph 规则 | `docs/workflow/06-codegraph-rules.md` | 修改代码前 — CodeGraph 使用规则 |
| 测试约束 | `docs/workflow/07-test-constraints.md` | 写测试/声称完成前 — 防虚假UT |
| Slop 检查 | `docs/workflow/10-ai-slop-checklist.md` | 3+文件改动后 — Slop 9类检查 |
| 覆盖率报告 | `docs/reports/09-test-coverage.md` | 修改代码后 — 覆盖率 |
| `PROGRESS.md` | 根目录 | 了解当前进度 + 待验证项 |

## 核心约束

- ArkTS 严格模式，禁止 `any`/`unknown`/`delete`/`Set`
- WebView 1x1 像素，URL 拦截通信（javaScriptProxy 不可用）
- TTS 每段一个 chunk，onComplete 后用 PCM 字节数计算播放时长设定时器推进（AudioRenderer 不触发 STATE_STOPPED）
- bridge 返回结果必须带请求 ID
- 子组件必须在自身 aboutToAppear 中加载数据
- openSync 后必须 try/finally closeSync（防 fd 泄漏）
- 修一个 bug 后必须 grep 所有同类调用方（举一反三）
- 改代码前先 `codegraph_explore` 查 blast radius
- 改代码后必须 `run-tests.ps1` 验证
- **改功能必须先改文档**（用例→分析→设计→编码），详见 `docs/workflow/05-doc-first-flow.md`

## 架构原则

1. **业务逻辑在 `common/`，UI 在 `pages/`**
2. **纯函数提取到独立文件**（Pagination/ReadingFlow/AVSessionFlow）
3. **外部依赖明确隔离**（BookSourceEngine/TTSManager/Storage）
4. **每个文件单一职责，<250 行**
5. **hilog 覆盖关键路径**

## 编译环境

```
JAVA_HOME       = E:\soft\DevEco Studio\jbr
DEVECO_SDK_HOME = E:\soft\DevEco Studio\sdk
hvigorw         = E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat
hdc             = E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe
ohpm            = E:\soft\DevEco Studio\tools\ohpm\bin\ohpm.bat
```

## 日志标签

- `A09901` — MainPage / ReaderPage / ContentCache / Storage / SelfTest / BookSourceManager
- `A09902` — TTSManager / AVSessionManager
- `A09903` — BookSourceEngine
- `A09904` — BookshelfManager
- `A09905` — LocalBookManager
