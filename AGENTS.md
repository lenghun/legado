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
├── docs/                 ← 设计文档 + 技术约束（按需读取）
└── PROGRESS.md            ← 进度跟踪
```

## 渐进式文档读取

按需读取，不要一次全读：

| 文档 | 何时读 | 行数 |
|------|--------|------|
| `docs/workflow.md` | **开始工作前必读** — 9 阶段研发流程 + TDD 强制 + 模拟器闭环 | 147 |
| `docs/architecture-constraints.md` | **修改代码前必读** — 分层/ArkTS/颜色/TTS回调/AVSession/搜索/导入 | 188 |
| `docs/mistake-prevention.md` | 修改代码前 — 踩过的坑 | 67 |
| `docs/mistake-notebook.md` | 修改代码前 — 错题记录 | 115 |
| `docs/module-features-matrix.md` | 修改BUG/增加特性前 — 先查业界方案 | 156 |
| `docs/codegraph-rules.md` | 修改代码前 — CodeGraph 使用规则 | 25 |
| `docs/test-constraints.md` | 写测试/声称完成前 — 防虚假UT + 功能验证 + 测试报告模板 | 58 |
| `docs/ai-slop-checklist.md` | 3+文件改动后 — Slop 9类检查 + Oracle 审查 | 22 |
| `docs/test-cases.md` | 修改代码后 — 确认用例覆盖 | 394 |
| `docs/test-coverage.md` | 修改代码后 — 覆盖率报告 | 49 |
| `PROGRESS.md` | 了解当前进度 | — |

> `docs/verification-checklist.md`、`docs/e2e-checklist.md`、`docs/global-constraints.md` 已合并到上述文档，保留为占位引用。

## 核心约束

- ArkTS 严格模式，禁止 `any`/`unknown`/`delete`/`Set`
- WebView 1x1 像素，URL 拦截通信（javaScriptProxy 不可用）
- TTS 每段一个 chunk，onComplete 触发两次（第一次=合成完成忽略，第二次=播放完成推进）
- bridge 返回结果必须带请求 ID
- 子组件必须在自身 aboutToAppear 中加载数据
- openSync 后必须 try/finally closeSync（防 fd 泄漏）
- 修一个 bug 后必须 grep 所有同类调用方（举一反三）
- 改代码前先 `codegraph_explore` 查 blast radius
- 改代码后必须 `run-tests.ps1` 验证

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
