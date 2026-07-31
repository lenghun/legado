# AGENTS.md — 开源听书 App 项目指令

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
├── code-linter.json5     ← 代码规范
├── AppScope/             ← 应用级资源（图标、名称、字符串）
├── entry/                ← 主模块
│   ├── build-profile.json5
│   ├── oh-package.json5
│   └── src/
│       ├── main/ets/
│       │   ├── common/          ← 业务逻辑（纯函数 + 单例，可测试）
│       │   │   ├── BookSourceEngine.ets      ← 网络 + WebView bridge
│       │   │   ├── BookSourceManager.ets     ← 书源导入/删除/校验/查询
│       │   │   ├── BookshelfManager.ets      ← 书架 + 位置记忆
│       │   │   ├── ContentCache.ets          ← LRU缓存 + 文件存储
│       │   │   ├── Storage.ets               ← preferences + 文件存储
│       │   │   ├── TTSManager.ets            ← TTS 朗读管理
│       │   │   ├── AVSessionManager.ets      ← 锁屏 + 后台 + 通知栏
│       │   │   ├── LocalBookManager.ets      ← 本地TXT导入
│       │   │   ├── SelfTest.ets              ← 61项设备端自测
│       │   │   ├── Pagination.ets            ← 分页纯函数（可测）
│       │   │   ├── ReadingFlow.ets           ← 朗读流程纯函数（可测）
│       │   │   └── AVSessionFlow.ets         ← AVSession决策纯函数（可测）
│       │   ├── entryability/                 ← EntryAbility
│       │   └── pages/               ← UI 组件（薄，委托给 common/）
│       │       ├── MainPage.ets              ← Tabs容器
│       │       ├── BookshelfView.ets         ← 搜索 + 书架
│       │       ├── SourceView.ets            ← 书源管理
│       │       ├── SettingsView.ets          ← 设置 + 自测 + 测试书导入
│       │       ├── ReaderPage.ets            ← 阅读器 + TTS同步
│       │       └── ChapterListPage.ets       ← 章节目录
│       ├── main/resources/rawfile/bridge.html ← WebView JS 引擎
│       └── ohosTest/ets/           ← 测试代码（108项）
│           ├── test/Ability.test.ets         ← 全部测试
│           ├── test/TestContext.ets          ← 严格模式安全上下文
│           ├── testability/TestAbility.ets   ← 测试Ability
│           └── testrunner/OpenHarmonyTestRunner.ets ← 测试运行器
├── AGENTS.md             ← 项目指令（agent 自动发现）
├── CLAUDE.md             ← 指向 AGENTS.md
├── run-tests.ps1         ← 强制验证脚本（编译+安装+aa test+解析结果）
├── docs/                 ← 设计文档 + 技术约束
│   ├── architecture-constraints.md          ← 架构约束
│   ├── mistake-prevention.md                ← 11条防护规则
│   ├── mistake-notebook.md                  ← 8个错题记录
│   ├── module-features-matrix.md            ← 业界方案对比
│   ├── verification-checklist.md            ← 验证流程
│   ├── test-cases.md                        ← 测试用例清单
│   ├── test-coverage.md                     ← 覆盖率报告
│   ├── e2e-checklist.md                     ← 端到端验证
│   ├── global-constraints.md                ← 全局约束
│   └── LISTENBOOK-DESIGN.md                 ← 完整设计文档
├── progress/
│   └── STATUS.md         ← 进度跟踪
└── README.md
```

## 编译环境

```
JAVA_HOME       = E:\soft\DevEco Studio\jbr
DEVECO_SDK_HOME = E:\soft\DevEco Studio\sdk
hvigorw         = E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat
hdc             = E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe
ohpm            = E:\soft\DevEco Studio\tools\ohpm\bin\ohpm.bat
```

## 开发工作流

### 核心原则：模拟器闭环，真机只做最终验收

```
日常开发 → UT + 模拟器验证 → 多轮迭代到无问题 → 真机验收（仅一次）
```

**禁止：**
- ❌ 每次改动都用真机验证（太慢）
- ❌ UT 全绿就声称商用就绪（UT 不覆盖 UI 渲染/TTS 播放/锁屏）
- ❌ 跳过模拟器验证直接真机

**真机验收条件（全部满足才上真机）：**
1. ohosTest 108+ 项全绿
2. 模拟器全流程通过（导入→搜索→阅读→TTS→翻页→锁屏→通知栏）
3. Oracle 审查 PASS
4. AI Slop 检查通过
5. 无已知 bug 待修

### 1. 方案设计

```
用户需求
  ↓
查 docs/module-features-matrix.md（业界方案调研）
  ↓
codegraph_explore("相关函数名")（查 blast radius + 测试覆盖）
  ↓
设计方案（纯函数提取 + 接口隔离 + 测试策略）
  ↓
用户确认
```

### 2. 编码

```
codegraph_explore("要改的函数")（确认当前实现 + 影响范围）
  ↓
提取纯函数到 common/（private 逻辑要测 → 提取为纯函数）
  ↓
修改 common/ 业务逻辑（不依赖 ArkUI）
  ↓
修改 pages/ UI（薄，委托给 common/）
  ↓
hilog 覆盖关键路径
```

**架构原则（AI 友好）：**

1. **业务逻辑在 `common/`，UI 在 `pages/`**
   - `common/` 不依赖 ArkUI，可以单独测试
   - `pages/` 的 @Component 尽量薄，委托给 `common/`

2. **纯函数提取到独立文件**
   - `Pagination.ets` — `paginate()` 从 ReaderPage.buildPages 提取
   - `ReadingFlow.ets` — `shouldAdvanceOnComplete()` + `getNextReadingTarget()`
   - `AVSessionFlow.ets` — `stopButtonAction()` + `shouldUpdateMetadata()`
   - 规则：private 逻辑要测 → 提取为纯函数 → 测试调用纯函数

3. **外部依赖明确隔离**
   - `BookSourceEngine` — 网络 + WebView（测试时用假数据注入替代）
   - `TTSManager` — TTS 引擎（测试时提取决策逻辑为纯函数）
   - `Storage` — 文件 + preferences（测试时用 TestContext 提供真实上下文）

4. **每个文件单一职责，<250 行**
   - 大文件拆分时，提取纯函数到新文件
   - 文件名 = 函数名或模块名，AI 容易定位

5. **hilog 覆盖关键路径**
   - 每个 `common/` 模块在入口和出口加 hilog
   - AI 验证时看 hilog 确认代码执行，不依赖 UI 自动化

**关键约束：**
- ArkTS 严格模式，禁止 `any`/`unknown`/`delete`/`Set`
- WebView 1x1 像素，URL 拦截通信（javaScriptProxy 不可用）
- HTTP 头过滤 Origin/Referer/Host
- TTS 每段一个 chunk（确保 onStart 按段触发）
- TTS onComplete 触发两次：第一次=合成完成（忽略），第二次=播放完成（推进）
- bridge 返回结果必须带请求 ID
- 子组件必须在自身 aboutToAppear 中加载数据（不依赖父组件 @Prop @Watch）
- openSync 后必须 try/finally closeSync（防 fd 泄漏）
- 有实际回调时不估算（如 TTS onComplete 第二次 = 播放完成）
- 修一个 bug 后必须 grep 所有同类调用方（举一反三）
- 改代码后必须运行 SelfTest（编译通过 ≠ 测试通过）

### 3. 编译

```powershell
# main hap
$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:PATH = "E:\soft\DevEco Studio\jbr\bin;$env:PATH"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"
& "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon

# ohosTest hap
& "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p module=entry@ohosTest -p product=default -p buildMode=debug --no-daemon
```

> 编译命令在项目根目录执行。

### 4. 测试（模拟器闭环）

```powershell
# 自动化测试（ohosTest）
.\run-tests.ps1

# 手动设备端测试（SelfTest 61项）
# 设置页 → 自测 → 运行
```

**模拟器验证流程（hilog + UI 自动化）：**
```
1. 安装 hap → 启动 app → hilog 确认全子系统 init
2. 导入书源合集 → hilog 确认 Imported N from collection
3. 搜索 → hilog 确认 execute OK + resultLen > 0
4. 打开阅读器 → 布局 dump 确认页面填满
5. 点听书 → hilog 确认 TTS onComplete 双触发 + 推进
6. 锁屏 → hilog 确认 TTS 继续 + Background running
7. 解锁 → 布局 dump 确认无异常
```

**ohosTest 测试分层（108项）：**

| 层 | 套件 | 项数 | 覆盖 |
|---|------|------|------|
| L1 单函数 | StorageTest/CacheTest/BookshelfTest/TTSManagerTest/BookSourceManagerTest/LocalBookTest | 30 | 零件验证 |
| L1 单函数 | TTSStateMachineTest/ReaderPageLogicTest | 17 | 状态机/分页 |
| L2 流程 | ReadingFlowTest | 5 | 章节→分页→TTS链路 |
| L3 端到端 | EndToEndFlowTest | 7 | 搜索→书架→缓存→TTS→翻页 |
| L4 IO | IOFlowTest | 12 | 文件/缓存/书源 IO |
| L4 回调 | TTSCallbackTest/PageTransitionTest/AVSessionFlowTest | 13 | TTS决策/翻页/AVSession |
| L4 引擎 | BookSourceEngineTest | 5 | bridge解析/空结果 |
| L4 导入 | SourceImportTest/LocalBookImportTest | 9 | 集合/单源/TXT |
| L4 看护组 | CollectionImportGuardTest/AVSessionStopSyncTest | 10 | 防bug复发 |

### 5. 多轮迭代（直到无法优化）

```
迭代 1: 功能实现 → UT + 模拟器验证 → 发现问题 → 修复
迭代 2: 修复后 → UT + 模拟器验证 → 发现问题 → 修复
...
迭代 N: UT 全绿 + 模拟器全流程通过 + Oracle PASS + Slop 通过 → 商用就绪
```

**迭代结束条件（全部满足）：**
1. ohosTest 全绿
2. 模拟器全流程无异常
3. Oracle 审查 PASS
4. AI Slop 检查通过
5. 无已知 bug
6. 测试报告附带

### 6. 门禁（提交前必须全部通过）

```
┌─ 编译通过（main + ohosTest BUILD SUCCESSFUL）
├─ ohosTest 全绿（run-tests.ps1 退出码 0）
├─ 模拟器验证（hilog + 布局 dump，按改动类型）
├─ AI Slop 检查（9类，3+文件改动时执行）
├─ Oracle 审查（大改动后，目标验证 + 代码质量）
└─ 测试报告（每次完成任务必须附带）
```

### 7. 真机验收（仅一次，商用前）

**条件：模拟器闭环全部通过后，才上真机做最终验收。**

真机验证项（模拟器无法覆盖的）：
- TTS 声音效果（聆小珊女声）
- 锁屏通知栏控制按钮显示
- 蓝牙耳机控制
- 真实网络延迟下的搜索性能
- 长时间后台播放稳定性

## 开发约束

### 必读文档

| 文档 | 何时读 |
|------|--------|
| `docs/architecture-constraints.md` | 修改代码前 — 分层/ArkTS/颜色/TTS回调/组件加载/测试约束 |
| `docs/mistake-prevention.md` | 修改代码前 — 11 条防护规则 |
| `docs/mistake-notebook.md` | 修改代码前 — 8 个错题记录 |
| `docs/module-features-matrix.md` | 修改BUG/增加特性前 — 先查业界方案 |
| `docs/verification-checklist.md` | 修改代码后 — 验证流程 |
| `docs/test-cases.md` | 修改代码后 — 确认用例覆盖 |

### CodeGraph 使用规则（改代码前必须执行）

> CodeGraph 是已索引的代码知识图谱（`.codegraph/`），一次调用返回符号源码 + 调用关系 + 测试覆盖状态。

**初始化（首次或重建索引）：**
```bash
cd E:\workspace\read-listen
codegraph init
```

**更新索引（每次提交后或大改动后）：**
```bash
codegraph sync
```
> CodeGraph 有文件监听器，通常自动同步。但大改动后建议手动 `codegraph sync` 确保索引最新。
> 如果看到 `⚠️ Some files referenced below were edited since the last index sync`，说明索引过期，需 `codegraph sync`。

**升级 CodeGraph：**
```bash
codegraph upgrade
```

**规则：修改任何 `common/` 或 `pages/` 文件前，先 `codegraph_explore` 查 blast radius。**

```typescript
// 改 parseSourceCode 前先查：
codegraph_explore("parseSourceCode importFromUrl checkSource")
```

**查询内容：**
1. **目标函数源码** — 确认当前实现（不需要 Read）
2. **Blast radius** — 谁调了这个函数？改了会影响哪些文件？
3. **测试覆盖** — `⚠️ no covering tests found` = 改前必须先写测试

**禁止：**
- ❌ 不查 CodeGraph 直接改代码（除非是单行 typo 修复）
- ❌ CodeGraph 标 `⚠️ no covering tests` 的函数改了不补测试
- ❌ 忽略 staleness 警告 — 需 Read 确认最新内容

### 测试真实性约束（防虚假 UT）

> **背景**：2026-07-15 发现 ohosTest 声称"50项"但 0 项能编译。以下规则防止重演。

1. **测试必须调用实际代码，不能重新实现逻辑**
   - ❌ 在测试里写公式然后断言结果——这测的是测试自己的公式
   - ✅ 调用 `paginate(paragraphs, 14, 17, 2)` 然后断言返回值

2. **测试常量必须用运行时真实值，不能编造**
   - ❌ `CHARS_PER_LINE = 38`（编造的，实际是 14）
   - ✅ `CHARS_PER_LINE = 14`（从 hilog 确认的运行时值）

3. **测试必须编译通过才能声称存在**
   - ❌ 在 STATUS.md 写"50项"但从未编译
   - ✅ `hvigorw assembleHap --mode module -p module=entry@ohosTest` 编译通过后才计数

4. **测试必须在设备上运行通过才能声称通过**
   - ❌ "编译通过 = 测试通过"
   - ✅ `.\run-tests.ps1` 退出码 0 = 全绿

5. **private 方法必须提取为纯函数才能测试**
   - ❌ 测试重新实现逻辑
   - ✅ 提取 `paginate()` 到 `Pagination.ets`

6. **测试期望值必须对照实现代码确认，不能凭猜测**

7. **STATUS.md 测试数量只能写已验证的数字**

8. **改代码前先锁基线，改后对比**
   - 改前：`run-tests.ps1` 录基线
   - 改后：再跑一遍，对比差异

### 测试报告模板（每次完成任务必须附带）

```
## 测试报告

### UT 总览
- ohosTest 总数: N 项
- 当前任务运行: N 项
- 通过: N | 失败: N | 错误: N
- OHOS_REPORT_CODE: 0/-1
- 运行环境: 模拟器(127.0.0.1:5555) / 真机(设备ID)

### 模拟器验证
| 验证项 | 状态 | 证据 |
|--------|------|------|
| 功能A | ✅/❌ | hilog/布局dump证据 |

### 未验证项（需真机）
| 验证项 | 原因 |
|--------|------|
| 功能B | 需真机硬件 |
```

**禁止：**
- ❌ 不带测试报告就声称完成
- ❌ 测试报告写"应该通过"而不是实际运行结果
- ❌ 隐藏失败的测试

### AI Slop 检查清单（3+ 文件改动后执行）

| # | 类别 | 检查内容 | 处理 |
|---|------|---------|------|
| 1 | 明显注释 | 注释复述代码 | 删除 |
| 2 | 过度防御 | 空 catch 块、不可能 null 的 null 检查 | 精简 |
| 3 | 过度复杂 | 嵌套 >3 层、函数 >50 行 | 拆分 |
| 4 | 无用抽象 | 单一实现 interface、pass-through | 删除 |
| 5 | 边界违反 | UI 层直接操作存储 | 移到 common/ |
| 6 | 死代码 | 未使用 import、debug 残留 | 删除 |
| 7 | 重复代码 | copy-paste 分支 | 提取共享 |
| 8 | 性能等价 | 循环内重复计算 | 优化 |
| 9 | 超大文件 | 纯代码 >250 行 | 按职责拆分 |

**保留：** WHY注释 / 边界校验 / IO错误 / `ponytail:`注释

### Oracle 审查流程（大改动后执行）

**执行时机：** ULTRAWORK loop 完成时，用 Oracle 做 2 项审查：
1. **目标验证**：改动是否完整实现了用户需求？有无遗漏？
2. **代码质量**：有无 bug、类型安全问题、死代码、违反项目约束？

**Oracle 输出必须包含：** PASS/FAIL 判定 + 具体问题列表 + Blocking issues

## 日志标签

- `A09901` — SearchPage / MainPage / ReaderPage / ContentCache / Storage / SelfTest / BookSourceManager
- `A09902` — TTSManager / AVSessionManager
- `A09903` — BookSourceEngine
- `A09904` — BookshelfManager
- `A09905` — LocalBookManager
