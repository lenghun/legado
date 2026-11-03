# AGENTS.md — 开源听书 App

## 项目概述

开源听书是一个 HarmonyOS NEXT 6.1+ 的小说听书应用。支持导入第三方书源脚本（JSON 格式，兼容开源书源格式），搜索小说，TTS 朗读，后台连续听书。

- **Bundle Name**: `com.opensource.audiobook`
- **App 名称**: 开源听书
- **平台**: HarmonyOS NEXT API 24
- **语言**: ArkTS（严格模式）
- **工程目录**: `.`（根目录即 DevEco 工程）

## 当前版本状态（**只写指针，不写具体值**）

> 版本号 / HEAD / 测试数一律现取，禁止在本文件抄写数字（写了就会腐烂，历史教训见 `docs/reports/文档治理基线盘点-2026-11-03.md` L01/L05）。

- **版本号**：`grep -E "versionName|versionCode" AppScope/app.json5`（版本历史见根 `README.md` 版本表）
- **当前 HEAD**：`git rev-parse --short HEAD`
- **测试数（双口径，永不混称）**：node UT = `npm run test:node` 末行；设备 UT = `grep -c "^\s*it(" entry/src/ohosTest/ets/test/Ability.test.ets`
- **规模 / 行数 / 不变量 / 分层**：只看 `docs/architecture/`（入口 `docs/architecture/README.md`）
- **研发工具链**：codegraph CLI（快查 + sync）+ codebase-memory-mcp（深度分析 + ADR 知识服务，opencode 已接入）；改码必委托 opencode 后 grep 验证

## 目录结构

```
read-listen/              ← git 根目录 = DevEco 工程根目录
├── build-profile.json5   ← DevEco 工程配置
├── hvigorfile.ts         ← 构建脚本
├── oh-package.json5      ← 依赖管理
├── AppScope/             ← 应用级资源（app.json5：版本号 + bundleName）
├── entry/                ← 主模块
│   └── src/
│       ├── main/ets/
│       │   ├── common/   ← 业务逻辑（纯函数 + 单例，可测试）
│       │   ├── entryability/
│       │   └── pages/    ← UI 组件（薄，委托给 common/）
│       └── ohosTest/ets/ ← 设备测试代码
├── AGENTS.md             ← 本文件（项目指令索引）
├── CLAUDE.md             ← 指向 AGENTS.md
├── PRIVACY.md            ← 隐私政策
├── SECURITY-AUDIT.md     ← 安全合规审查报告
├── run-all-tests.ps1     ← 全量测试脚本（编译+UT+风格门禁）
├── test-reports/         ← 测试报告归档（git忽略，本地回溯）
├── docs/                 ← 文档体系（架构/用例/分析/设计/流程/报告）
│   ├── README.md         ← 文档体系总索引（唯一主索引）
│   ├── architecture/     ← **架构唯一权威入口**（见下一节）
│   ├── usecases/         ← 用例文档（按模块拆，7字段全细节）
│   ├── analysis/         ← 分析文档（需求/风险/约束/教训）
│   ├── design/           ← 设计文档（接口契约/数据流/算法/状态机）
│   ├── workflow/         ← 流程规范（工作流/文档优先/测试约束/Slop）
│   ├── reports/          ← 验证报告（覆盖率/验证结果/取证）
│   └── archive/          ← 归档任务文件
```

## 文档体系（**唯一权威在 `docs/architecture/`**）

- **架构事实**（分层 / 进程边界 / 模块清单 / 依赖与不变量 / 行数 / 黑盒能力）：`docs/architecture/README.md` → 先读它，按其中「三条阅读路径」走。
- **文档索引**（哪个文档在哪、编号与登记）：`docs/README.md`（唯一主索引；各专题目录的 `README.md` 只做本目录说明）。
- **本文件不再维护第二份文档索引与架构原则清单**——旧版「项目文档索引（27 行）」已删除，避免三处并行维护（历史冲突见台账 L36/L50）。

### 文档优先硬约束

> **改功能必须先改文档，再编码。** 详见 `docs/workflow/05-文档优先流程.md`。
> 流程：用例先行 → 分析跟进 → 设计落地 → 编码 → 验证回填 → 文档同步。

### 文档命名硬约束

> **docs/ 下所有 .md 文件名必须用中文，编号必须连续无缺口。**
> - design/analysis/workflow/reports 目录全部中文命名，不混英文（`docs/architecture/` 的英文名是既定例外，需在 `conventions.md` 登记）
> - 新增文件接续最大编号，不预留空号；历史缺口（如 analysis 10–26）**登记不补**
> - 新增文件时必须同时更新 `docs/README.md` 索引——无孤岛原则
> - 代码文件（.ets/.ts/.js）和脚本文件（.sh/.ps1）保持英文

## 核心约束

- ArkTS 严格模式，禁止 `any`/`unknown`/`delete`/`Set`
- WebView 1x1 像素，URL 拦截通信（`javaScriptProxy` 不可用）
- TTS `playType:1`（系统播放），`onComplete type=1` = 朗读完成直接推进（`common/TTSChunker.ets:58`、`common/TTSManager.ets:412`）
- TTS `person=0`（系统默认），语音切换已移除（系统 `listVoices` 返回的 person ID 被 createEngine 拒绝 1002300003）
- TTS 失败不阻塞阅读（阅读是主体，听书是附加层）
- bridge 返回结果必须带请求 ID
- 子组件必须在自身 `aboutToAppear` 中加载数据
- `openSync` 后必须 `try/finally closeSync`（防 fd 泄漏）
- 修一个 bug 后必须 grep 所有同类调用方（举一反三）
- **同类错题出现第二次时**：必须调研业界设计模式，从架构层面彻底解决（不只是打补丁），更新设计文档 + 分析文档
- 改代码前先 `codegraph explore` 查 blast radius；改代码后 `codegraph index` 更新索引 + `run-all-tests.ps1` 验证
- **UI 交互类用例优先用模拟器多轮验证到没问题为止，最后才上真机**
- **改功能必须先改文档**（用例→分析→设计→编码），详见 `docs/workflow/05-文档优先流程.md`
- **确认门控**：每个大环节开始前检查前序环节是否完成，未完成则从缺失环节从头再来
- **版本号每次编译 +0.01**，设置页显示当前版本号
- **启动时不检测书源** — 用户手动触发（书源→检测清除）

## 架构原则（8 条，细则在 `docs/architecture/`）

1. **业务逻辑在 `common/`，UI 在 `pages/`** → 分层与禁则：`docs/architecture/overview.md` §3 + `dependencies.md` §1
2. **纯函数提取到独立文件**（`Pagination`/`ReadingFlow`/`AVSessionFlow`…）→ 清单：`docs/architecture/modules.md` §3
3. **外部依赖明确隔离**（`BookSourceEngine`/`TTSManager`/`Storage`）→ 隔离表：`dependencies.md` §4
4. **每个文件单一职责，行数上限分级**（原「<250 行」表述已作废）→ **口径见 `docs/architecture/dependencies.md` §5**，逐文件实测见 `line-counts.md`
5. **hilog 覆盖关键路径**
6. **SSOT 双统一入口**：`setPage(page)` + `setChapter(idx)`（详见下节）
7. **阅读是主体，听书是附加层** — TTS 任何失败不阻塞阅读
8. **界面随数据变化** — 状态变量用 `@State`，UI 自动响应

## SSOT 统一入口

| 状态 | 统一入口 | 派生状态自动同步 |
|------|---------|----------------|
| currentPage | setPage(page) | updatePageParas + applyHighlight |
| currentIdx | setChapter(idx) | savedPage=0 |

## TTS 架构（要点；细则见 `docs/analysis/02-架构约束.md` §七）

- **引擎创建**：`textToSpeech.createEngine(initParams)`（`common/TTSManager.ets:166`），`person=0`、`playType:1` 系统播放
- **分块**：`TTSChunker` — 每段一个 chunk（`MAX_CHUNK_LENGTH = 8000`）
- **播放**：`TTSManager` 三态状态机（IDLE/SPEAKING/STOPPING）+ FLUSH（`queueMode:0`）；`pause()` 走 `engine.stop()` + 停稳协议
- **哑死守护**：doSpeak 后 4s 无 `onStart` → `recreateEngine()` 重建重读（每段 1 次）
- **不可用**：`queueMode:1` 预热排队（`onComplete` 41ms 即回调、实际未播放）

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

> **DOMAIN ↔ 模块对照表见 `docs/architecture/blackbox-capabilities.md` 附录 A**（`A0990X` 只是人读的助记标签，hilog 里只有数值；实测 `BookSourceEngine=0x9901`、`HttpHelper=0x9903`、`0x9900=EntryAbility/MyAbilityStage`）。
> 本文件不再复制该表——此处历史上写错过一次（把 `A09903` 记成 BookSourceEngine/HttpHelper），详见图谱 §4-E7。
