# AGENTS.md — 开源听书 App

## 项目概述

开源听书是一个 HarmonyOS NEXT 6.1+ 的小说听书应用。支持导入第三方书源脚本（JSON 格式，兼容开源书源格式），搜索小说，TTS 朗读，后台连续听书。

- **Bundle Name**: `com.opensource.audiobook`
- **App 名称**: 开源听书
- **平台**: HarmonyOS NEXT API 24
- **语言**: ArkTS（严格模式）
- **工程目录**: `.`（根目录即 DevEco 工程）


## 当前版本状态（v2.2.8, 2026-10-18）

- **HEAD**: 3190dd0 v2.2.8 + 00a9adf docs（远端已同步）
- **UT**: 463/463 全绿（tests/node/，三层架构）
- **音频架构核心**: TTS流在系统TTS服务进程；保活=AVSession+长时任务+心跳15s+focusRenderer 0.001音量真实播放；DUCK/UNDUCK只取证不动作（高频事件，handler必须幂等）
- **研发工具链**: codegraph CLI（快查+sync）+ codebase-memory-mcp（深度分析+ADR知识服务，opencode已接入）；改码必委托opencode后grep验证
- **文档同步纪律**: 版本迭代必须同步 docs/analysis/02-架构约束.md（行数表）+ 04-错题记录 + 06-锁屏分析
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
├── PRIVACY.md            ← 隐私政策
├── SECURITY-AUDIT.md     ← 安全合规审查报告
├── run-tests.ps1         ← 强制验证脚本
├── test-reports/         ← 测试报告归档（git忽略，本地回溯）
├── docs/                 ← 文档体系（三类：用例/分析/设计 + 流程/报告）
│   ├── README.md         ← 文档体系总索引
│   ├── usecases/         ← 用例文档（按模块拆，7字段全细节）
│   ├── analysis/         ← 分析文档（需求/风险/数据模型/约束/ADR）
│   ├── design/           ← 设计文档（架构/接口契约/数据流/算法）
│   ├── workflow/         ← 流程规范（工作流/文档优先/测试约束/Slop）
│   ├── reports/          ← 验证报告（覆盖率/验证结果）
│   └── archive/          ← 归档任务文件
└── PROGRESS.md           ← 进度跟踪
```

## 文档体系（2026-08-02 重构）

**三类文档 + 流程规范 + 报告**，细节在子目录，顶层是索引。

### 文档优先硬约束

> **改功能必须先改文档，再编码。** 详见 `docs/workflow/05-文档优先流程.md`。
> 流程：用例先行 → 分析跟进 → 设计落地 → 编码 → 验证回填 → 文档同步。

### 文档命名硬约束

> **docs/ 下所有 .md 文件名必须用中文，编号必须连续无缺口。**
> - design/analysis/workflow/reports 目录全部中文命名，不混英文
> - 新增文件接续最大编号，不预留空号
> - 新增文件时必须同时更新 `docs/README.md` 索引——无孤岛原则
> - 代码文件（.ets/.ts/.js）和脚本文件（.sh/.ps1）保持英文

### 渐进式文档读取

按需读取，不要一次全读：

| 文档 | 路径 | 何时读 |
|------|------|--------|
| **文档优先流程** | `docs/workflow/05-文档优先流程.md` | **改任何功能前必读** — 先文档后编码硬约束 |
| 研发工作流 | `docs/workflow/01-研发流程.md` | 开始工作前 — 9 阶段研发流程 + TDD + 模拟器闭环 |
| 用例总索引 | `docs/usecases/` | 改功能前 — 找对应模块用例，先改用例再编码 |
| 用例模板范例 | `docs/usecases/M03-听书播放.md` | 写用例时参考 7 字段模板 |
| 架构约束 | `docs/analysis/02-架构约束.md` | **修改代码前必读** — 分层/ArkTS/通信机制 |
| 模块特性矩阵 | `docs/analysis/05-模块特性矩阵.md` | 修改BUG/增加特性前 — 先查业界方案 |
| 踩坑笔记 | `docs/analysis/03-踩坑笔记.md` | 修改代码前 — 踩过的坑 |
| 错题记录 | `docs/analysis/04-错题记录.md` | 修改代码前 — 错题记录 |
| 系统总览 | `docs/design/00-系统总览.md` | 了解项目全貌 — 架构 + 功能 + 使用指南 |
| CodeGraph 规则 | `docs/workflow/06-代码图谱规则.md` | 修改代码前 — CodeGraph 使用规则 |
| 测试约束 | `docs/workflow/07-测试约束.md` | 写测试/声称完成前 — 防虚假UT |
| Slop 检查 | `docs/workflow/10-人工智能代码质量检查.md` | 3+文件改动后 — Slop 9类检查 |
| 覆盖率报告 | `docs/reports/03-测试覆盖率.md` | 修改代码后 — 覆盖率 |
| `PROGRESS.md` | 根目录 | 了解当前进度 + 待验证项 |

## 项目文档索引

### 设计文档
- docs/design/02-数据流.md — 7条核心数据流（搜索/导入/阅读/TTS/换源/后台/页码）
- docs/design/21-听书交互规则.md — 听书行为规则（暂停恢复、锁屏、翻页、失败处理）
- docs/design/22-TTS播放状态机设计.md — wasInterrupted+isUserPaused状态机
- docs/design/23-TTS调用路径清单.md — 所有TTS调用路径+历史问题记录
- docs/design/03-状态机.md — 4套核心状态机（TTS/ReaderPage/搜索/睡眠定时）
- docs/design/04-算法设计.md — 8个核心算法（分页/排序/解析/分块/LRU等）
- docs/design/00-系统总览.md — 全局架构 + 使用指南

### 分析文档
- docs/analysis/02-架构约束.md — 分层/ArkTS/通信机制（修改代码前必读）
- docs/analysis/03-踩坑笔记.md — 踩过的坑（11条）
- docs/analysis/04-错题记录.md — 错题记录（9条）
- docs/analysis/05-模块特性矩阵.md — 模块特性 × 业界对比
- docs/analysis/09-harmonyos音频知识归档.md — HarmonyOS音频焦点/后台保活知识

### 研发流程
- docs/workflow/代码修改检查清单.md — 每次改代码前必读（改前改后检查+虚拟架构师审核门控）
- docs/workflow/01-研发流程.md — 9阶段研发流程 + TDD + 模拟器闭环
- docs/workflow/05-文档优先流程.md — 文档优先流程（硬约束：先文档后编码）
- scripts/quality-scan.py — 代码质量扫描脚本（集成到build.ps1）
- build.ps1 — 编译脚本（含质量扫描+编译错误检查）
- install.ps1 — 安装脚本（含版本验证+HAP新鲜度检查）
- run-all-tests.ps1 — 全量测试脚本

## 核心约束

- ArkTS 严格模式，禁止 `any`/`unknown`/`delete`/`Set`
- WebView 1x1 像素，URL 拦截通信（javaScriptProxy 不可用）
- TTS playType:1（系统播放），onComplete=播放完成直接推进
- TTS person=0（系统默认），语音切换已移除（系统 listVoices 返回的 person ID 被 createEngine 拒绝 1002300003）
- TTS 失败不阻塞阅读（阅读是主体，听书是附加层）
- bridge 返回结果必须带请求 ID
- 子组件必须在自身 aboutToAppear 中加载数据
- openSync 后必须 try/finally closeSync（防 fd 泄漏）
- 修一个 bug 后必须 grep 所有同类调用方（举一反三）
- **同类错题出现第二次时**：必须调研业界设计模式，从架构层面彻底解决（不只是打补丁），更新设计文档+分析文档
- 改代码前先 `codegraph explore` 查 blast radius
- 改代码后必须 `codegraph index` 更新索引 + `run-tests.ps1` 验证
- **CodeGraph 嵌入研发流程**：改代码前查 blast radius，改代码后更新索引
- **UI 交互类用例优先用模拟器多轮验证到没问题为止，最后才上真机**
- **改功能必须先改文档**（用例→分析→设计→编码），详见 `docs/workflow/05-文档优先流程.md`
- **确认门控**：每个大环节开始前检查前序环节是否完成，未完成则从缺失环节从头再来
- **版本号每次编译 +0.01**，设置页显示当前版本号
- **启动时不检测书源** — 用户手动触发（书源→检测清除）

## 架构原则

1. **业务逻辑在 `common/`，UI 在 `pages/`**
2. **纯函数提取到独立文件**（Pagination/ReadingFlow/AVSessionFlow）
3. **外部依赖明确隔离**（BookSourceEngine/TTSManager/Storage）
4. **每个文件单一职责，<250 行**
5. **hilog 覆盖关键路径**
6. **SSOT 双统一入口**：`setPage(page)` + `setChapter(idx)`
7. **阅读是主体，听书是附加层** — TTS 任何失败不阻塞阅读
8. **界面随数据变化** — 状态变量用 @State，UI 自动响应

## SSOT 统一入口

| 状态 | 统一入口 | 派生状态自动同步 |
|------|---------|----------------|
| currentPage | setPage(page) | updatePageParas + applyHighlight |
| currentIdx | setChapter(idx) | savedPage=0 |

## TTS 架构（v3.1）

- **引擎创建**: VoiceSelector.createEngine — person=0 默认，失败回退 person=0
- **分块**: TTSChunker — 每段一个 chunk，无 [p300] 标签
- **播放**: TTSManager — FLUSH 模式（queueMode:0），段间间隙 ~70ms
- **预热排队**: queueMode:1 已验证不可用（onComplete 41ms 未真正播放）

## 编译环境

```
JAVA_HOME       = E:\soft\DevEco Studio\jbr
DEVECO_SDK_HOME = E:\soft\DevEco Studio\sdk
hvigorw         = E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat
hdc             = E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe
ohpm            = E:\soft\DevEco Studio\tools\ohpm\bin\ohpm.bat
```

## 技能体系索引

> 完整文档: `docs/workflow/14-技能体系与研发流程.md`

### 12步研发流程与skill对应

| 步骤 | skill/工具 | 触发时机 |
|------|-----------|---------|
| 1. 需求追问 | grill-me | 需求模糊时 |
| 2. 计划创建 | planning-with-files | 复杂任务(3+步) |
| 3. 文档优先门控 | document-first-development | 改功能前 |
| 4. TDD编码 | test-driven-development | 写代码前 |
| 5. 编译验证 | harmonyos-arkts-development | 编译时 |
| 6. 全量测试 | run-all-tests.ps1 | 编译后 |
| 7. 系统调试 | systematic-debugging | 遇bug时 |
| 8. 代码审查 | requesting-code-review | 提交前 |
| 9. RCA回溯 | rca-release-gate | 发布前 |
| 10. 风格审核 | release.ps1 Step 6.5 | 发布前 |
| 11. 一键发布 | release.ps1 | RCA通过后 |
| 12. 生命周期检查 | lifecycle-hooks | 发布后 |

### 保留技能（12个 + superpowers插件）

- **自建(11)**: lifecycle-hooks, grill-me, honesty-discipline, tiered-delegation, delegation-boundary, document-first-development, test-driven-development, systematic-debugging, rca-release-gate, requesting-code-review, harmonyos-arkts-development
- **独立(1)**: planning-with-files
- **插件**: superpowers（整体保留）

### 全局规则技能

- **honesty-discipline**: 详见全局 ~/AGENTS.md 第8节

## 日志标签

- `A09901` — MainPage / ReaderPage / ContentCache / Storage / SelfTest / BookSourceManager
- `A09902` — TTSManager / AVSessionManager / VoiceSelector
- `A09903` — BookSourceEngine / HttpHelper
- `A09904` — BookshelfManager
- `A09905` — LocalBookManager
