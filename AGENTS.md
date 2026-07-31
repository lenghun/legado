# AGENTS.md — 听书 App 项目指令

## 项目概述

听书是一个 HarmonyOS NEXT 6.1+ 的小说听书应用。导入 Legado Tauri .js 书源，搜索小说，TTS 朗读，后台连续听书。

- **Bundle Name**: `com.legadoTeam.app`
- **平台**: HarmonyOS NEXT API 24
- **语言**: ArkTS（严格模式）
- **工程目录**: `.`（根目录即 DevEco 工程）

## 目录结构

```
read-listen/              ← git 根目录 = DevEco 工程根目录
├── build-profile.json5   ← DevEco 工程配置
├── hvigorw               ← 构建工具
├── oh-package.json5      ← 依赖管理
├── AppScope/             ← 应用级资源
├── entry/                ← 主模块
│   ├── build-profile.json5
│   ├── oh-package.json5
│   └── src/
│       ├── main/ets/
│       │   ├── common/   ← 业务逻辑（纯函数 + 单例，可测试）
│       │   ├── entryability/
│       │   └── pages/    ← UI 组件（薄，委托给 common/）
│       └── ohosTest/ets/ ← 测试代码
│           ├── test/          ← Ability.test.ets (71项)
│           ├── testability/   ← TestAbility
│           └── testrunner/    ← OpenHarmonyTestRunner
├── AGENTS.md             ← 项目指令（agent 自动发现）
├── run-tests.ps1         ← 强制验证脚本
├── docs/                 ← 设计文档 + 技术约束
├── progress/             ← 进度跟踪（STATUS.md）
└── README.md
```

## 关键文件

| 文件 | 作用 |
|------|------|
| `app/entry/src/main/ets/common/BookSourceEngine.ets` | 书源引擎核心（WebView bridge + HTTP + 书源执行） |
| `app/entry/src/main/ets/common/TTSManager.ets` | TTS 朗读管理（每段一chunk + onComplete双触发 + stopAndSpeak集中化） |
| `app/entry/src/main/ets/common/BookshelfManager.ets` | 书架持久化（多源合并 + 位置记忆 + lastPageIndex） |
| `app/entry/src/main/ets/common/ContentCache.ets` | LRU缓存（文件存储 + 防抖写入 + flush） |
| `app/entry/src/main/ets/common/Storage.ets` | preferences + 文件存储（try/catch + try/finally） |
| `app/entry/src/main/ets/common/LocalBookManager.ets` | 本地TXT导入（章节解析 + 文件存储 + 内存缓存） |
| `app/entry/src/main/ets/common/AVSessionManager.ets` | 锁屏+后台+蓝牙（回调try/catch + 状态回滚） |
| `app/entry/src/main/ets/common/SelfTest.ets` | 61项自测 |
| `app/entry/src/main/ets/pages/MainPage.ets` | Tabs容器 + WebView + 生命周期清理 |
| `app/entry/src/main/ets/pages/BookshelfView.ets` | 搜索+书架（aboutToAppear + onBackPress + SearchResult） |
| `app/entry/src/main/ets/pages/SourceView.ets` | 书源管理（ScanKit + 批量编辑） |
| `app/entry/src/main/ets/pages/ReaderPage.ets` | 阅读器（TTS同步 + calcPageLayout + onBackPress） |
| `app/entry/src/main/ets/pages/ChapterListPage.ets` | 章节目录（动态statusBarInset） |
| `app/entry/src/main/resources/rawfile/bridge.html` | WebView JS 引擎 + legado.* API |
| `app/entry/src/main/ets/common/Pagination.ets` | 分页纯函数（从 ReaderPage.buildPages 提取，可测） |
| `app/entry/src/main/ets/common/ReadingFlow.ets` | 朗读流程纯函数（shouldAdvanceOnComplete + getNextReadingTarget） |
| `app/entry/src/ohosTest/ets/test/Ability.test.ets` | 71项集成测试 |
| `app/entry/src/ohosTest/ets/testability/TestAbility.ets` | 测试Ability（启动 hypium + 存储 TestContext） |
| `app/entry/src/ohosTest/ets/testrunner/OpenHarmonyTestRunner.ets` | 测试运行器（启动 TestAbility） |
| `app/entry/src/ohosTest/ets/test/TestContext.ets` | 严格模式安全的上下文存储 |
| `run-tests.ps1` | 强制验证脚本（编译+安装+aa test+解析结果） |

## 编译环境

```
JAVA_HOME       = E:\soft\DevEco Studio\jbr
DEVECO_SDK_HOME = E:\soft\DevEco Studio\sdk
hvigorw         = E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat
hdc             = E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe
```

## 编译命令

```powershell
$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:PATH = "E:\soft\DevEco Studio\jbr\bin;$env:PATH"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"
& "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

> **注意**：编译命令在项目根目录执行，不需要 `--workdir app`。

## 架构原则（AI 友好）

1. **业务逻辑在 `common/`，UI 在 `pages/`**
   - `common/` 里的代码不依赖 ArkUI，可以单独测试
   - `pages/` 里的 @Component 尽量薄，委托给 `common/`

2. **纯函数提取到独立文件**
   - `Pagination.ets` — `paginate()` 从 ReaderPage.buildPages 提取
   - `ReadingFlow.ets` — `shouldAdvanceOnComplete()` + `getNextReadingTarget()` 从 TTSManager/ReaderPage 提取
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

## 当前状态

v3 功能完整，TTS 同步修复（6 轮收敛），测试防护网建立（SelfTest 61 项 + ohosTest 89 项），工具链配置完成（CodeGraph + autolearn + Karpathy）。详见 `progress/STATUS.md`。

## 开发约束

修改代码前必读以下文档：

### 必读文档（按优先级）
| 文档 | 何时读 |
|------|--------|
| `docs/architecture-constraints.md` | 修改代码前 — 分层/ArkTS/颜色/TTS回调模型/组件加载/测试约束 |
| `docs/mistake-prevention.md` | 修改代码前 — 11 条防护规则（踩过的坑） |
| `docs/mistake-notebook.md` | 修改代码前 — 8 个错题完整记录 |
| `docs/module-features-matrix.md` | 修改BUG/增加特性前 — 先查业界方案（第0步） |
| `docs/verification-checklist.md` | 修改代码后 — 6 步校验流程 |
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
- ❌ 忽略 staleness 警告（`⚠️ Some files referenced below were edited since the last index sync`）— 这些文件需 Read 确认最新内容

### 关键约束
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

### 测试真实性约束（防虚假 UT）

> **背景**：2026-07-15 发现 ohosTest 声称"50项"但 0 项能编译——语法错误、getContext(this) 严格模式违规、无测试 Ability 基础设施、测试期望值是 LLM 幻觉（常量全错、复制了同样的 bug、不调用实际代码）。以下规则防止重演。

1. **测试必须调用实际代码，不能重新实现逻辑**
   - ❌ 在测试里写 `Math.ceil(text.length / 38) + 1` 然后断言结果——这测的是测试自己的公式
   - ✅ 调用 `paginate(paragraphs, 14, 17, 2)` 然后断言返回值——这测的是实际代码

2. **测试常量必须用运行时真实值，不能编造**
   - ❌ `CHARS_PER_LINE = 38`（编造的，实际是 14）
   - ✅ `CHARS_PER_LINE = 14`（从 hilog `calcPageLayout` 确认的运行时值）
   - 验证方法：`hdc shell "hilog -x | grep calcPageLayout"`

3. **测试必须编译通过才能声称存在**
   - ❌ 在 STATUS.md 写"50项测试"但从未编译
   - ✅ `hvigorw assembleHap --mode module -p module=entry@ohosTest` 编译通过后才计数

4. **测试必须在设备上运行通过才能声称通过**
   - ❌ "编译通过 = 测试通过"
   - ✅ `.\run-tests.ps1` 退出码 0 = 全绿
   - `OHOS_REPORT_CODE: 0` = 全绿，`-1` = 有失败

5. **private 方法必须提取为纯函数才能测试**
   - ❌ 测试重新实现 `buildPages` 的逻辑（无法验证实际代码）
   - ✅ 提取 `paginate()` 到 `Pagination.ets`，测试调用纯函数

6. **测试期望值必须对照实现代码确认，不能凭猜测**
   - ❌ "一段文字应该返回 1 个 chunk"（实际是 2，因为每段一个 chunk）
   - ✅ 读 `splitText` 实现：`paragraphs = text.split(/\n+/)`，2 段 = 2 chunk

7. **STATUS.md 测试数量只能写已验证的数字**
   - ❌ "ohosTest 50项"（从未编译运行）
   - ✅ "ohosTest 71项（编译通过，待设备运行验证）" 或 "71项（run-tests.ps1 验证 71/71 全绿）"

8. **改代码前先锁基线，改后对比**
   - 改前：`run-tests.ps1` 录基线 + hilog 录"当前正常"
   - 改后：再跑一遍，对比差异
   - 不锁基线 = 不知道改坏了什么

### 功能验证约束（防"编译通过就声称完成"）

> **背景**：2026-07-29 TTS 流畅度改动和锁屏通知栏改动只编译通过 + ohosTest 全绿就标记"完成"，但从未在设备上实际验证效果。这是另一种幻觉——**编译通过 ≠ 功能正常，UT 全绿 ≠ 用户体验正确**。

**核心规则：改动什么就验证什么，不能跳过。**

| 改动类型 | 编译通过 | ohosTest | 设备验证 | 标记"完成"条件 |
|---------|---------|----------|---------|--------------|
| 纯函数（paginate 等） | ✅ 必须 | ✅ 必须 | ❌ 不需要 | 编译 + UT 全绿 |
| TTS 时序/延迟改动 | ✅ 必须 | ✅ 必须 | ✅ **必须** | hilog 确认 onComplete 间隔符合预期 |
| AVSession/后台/锁屏 | ✅ 必须 | ✅ 必须 | ✅ **必须** | 锁屏后继续播放 + 通知栏显示控制 |
| UI 布局/分页改动 | ✅ 必须 | ✅ 必须 | ✅ **必须** | 布局 dump 确认页面填满 + 无截断 |
| 书源导入/搜索流程 | ✅ 必须 | ✅ 必须 | ✅ **必须** | 实际导入书源 + 搜索返回结果 |
| Storage/Cache IO | ✅ 必须 | ✅ 必须 | ✅ **必须** | flush → reload → 数据完整 |
| 资源文件（图标/字符串） | ✅ 必须 | ❌ 不需要 | ✅ **必须** | 设备上看到新图标/文字 |

**禁止：**
- ❌ "编译通过"就标记完成
- ❌ "ohosTest 全绿"就标记完成（UT 不覆盖 TTS 播放/锁屏/UI 渲染）
- ❌ "代码审查确认逻辑正确"就标记完成
- ❌ 改了 TTS 延迟但不听实际效果
- ❌ 改了锁屏逻辑但不测试锁屏

**必须：**
- ✅ 改了 TTS → 设备上听书 + hilog 确认时序
- ✅ 改了 AVSession → 设备上锁屏 + 检查通知栏
- ✅ 改了 UI → 设备上 dump 布局 + 看效果
- ✅ 改了 IO → 设备上 flush + reload + 验证数据

**模拟器优先：** 日常验证用模拟器（不断连），真机用于 TTS 声音/锁屏/蓝牙等硬件相关验证。

### 修改代码后必须执行的步骤

> **强制规则**：每次完成任务必须附带测试报告。报告格式见下方"测试报告模板"。

0. 业界方案调研（查 module-features-matrix.md）
1. 编译通过（hvigorw assembleHap）
2. ohosTest 全绿（run-tests.ps1，模拟器或真机）
3. 受影响模块用例验证
4. 设备验证（hilog + 布局 dump）
5. 回归场景检查（TTS/布局/数据）
6. 更新覆盖报告

### 测试报告模板（每次完成任务必须附带）

```
## 测试报告

### UT 总览
- ohosTest 总数: N 项
- 当前任务运行: N 项
- 通过: N | 失败: N | 错误: N
- OHOS_REPORT_CODE: 0/-1
- 运行环境: 模拟器(127.0.0.1:5555) / 真机(设备ID)

### 当前任务运行的测试套件
| 套件 | 项数 | 通过 | 说明 |
|------|------|------|------|
| XxxTest | N | N | 覆盖什么 |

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
0. 业界方案调研（查 module-features-matrix.md）
1. 编译通过（hvigorw assembleHap）
2. SelfTest 0 failed（设备运行 61 项）
3. 受影响模块用例验证
4. 设备布局 dump 验证
5. 回归场景检查（TTS/布局/数据）
6. 更新覆盖报告

### AI Slop 检查清单（每次大改动后执行）

> 来源：remove-ai-slops skill，精简为适用于本项目的检查清单。
> 执行时机：3+ 文件改动或功能迭代后，在 `run-tests.ps1` 通过后、提交前执行。

**检查 9 类 slop：**

| # | 类别 | 检查内容 | 处理 |
|---|------|---------|------|
| 1 | 明显注释 | 注释只是在复述代码（如 `// 设置x为0` 后跟 `x = 0`） | 删除 |
| 2 | 过度防御 | 空 catch 块、对不可能为 null 的值做 null 检查、`catch(e){}` 无处理 | 精简或加具体处理 |
| 3 | 过度复杂 | 嵌套 >3 层、函数 >50 行做太多事、长参数列表 >5 个 | 拆分/提取纯函数 |
| 4 | 无用抽象 | 单一实现的 interface、只调构造函数的工厂、pass-through wrapper | 删除直接调用 |
| 5 | 边界违反 | UI 层直接操作存储、handler 里写业务逻辑 | 移到正确的 common/ 层 |
| 6 | 死代码 | 未使用的 import、不可达分支、console.log/debug 残留 | 删除 |
| 7 | 重复代码 | copy-paste 的分支、重复的 helper | 提取共享函数 |
| 8 | 性能等价优化 | 循环内重复计算、O(n²) 可改 O(n)、不必要的中间集合 | 优化（行为不变前提下） |
| 9 | 超大文件 | 纯代码 >250 行（不含空行注释） | 按职责拆分 |

**保留规则（不删除）：**
- 解释 WHY 的注释（业务逻辑、边界条件、踩坑记录）
- 系统边界的输入校验（用户输入、外部 API）
- IO 错误处理
- `ponytail:` 注释（标记有意简化）

### Oracle 审查流程（大改动后执行）

> 来源：review-work skill，精简为 2-agent 版本（去掉 QA/安全/上下文挖掘，模拟器验证已覆盖 QA，本项目无敏感数据）。

**执行时机：** ULTRAWORK loop 完成时，用 Oracle 做 2 项审查：
1. **目标验证**：改动是否完整实现了用户需求？有无遗漏？
2. **代码质量**：有无 bug、类型安全问题、死代码、违反项目约束？

**Oracle 输出必须包含：**
- PASS/FAIL 判定
- 具体问题列表（文件+行号+修复建议）
- Blocking issues（必须修复才能通过）

## 日志标签

- `A09901` — SearchPage / MainPage / ReaderPage / ContentCache / Storage / SelfTest
- `A09902` — TTSManager / AVSessionManager
- `A09903` — BookSourceEngine
- `A09904` — BookshelfManager
- `A09905` — LocalBookManager
