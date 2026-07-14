# AGENTS.md — 听书 App 项目指令

## 项目概述

听书是一个 HarmonyOS NEXT 6.1+ 的小说听书应用。导入 Legado Tauri .js 书源，搜索小说，TTS 朗读，后台连续听书。

- **Bundle Name**: `com.legadoTeam.app`
- **平台**: HarmonyOS NEXT API 24
- **语言**: ArkTS（严格模式）
- **工程目录**: `app/`

## 目录结构

```
read-listen/
├── app/          # HarmonyOS 工程（DevEco Studio 项目）
├── docs/         # 设计文档 + 技术约束
├── reviews/      # 代码检视报告
├── progress/     # 进度跟踪（STATUS.md + todo.md）
├── signing/      # 签名材料（cert/profile/p12）
├── AGENTS.md     # 本文件
└── README.md     # 项目说明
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
| `app/entry/src/ohosTest/ets/test/Ability.test.ets` | 50项集成测试 |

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

## 当前状态

v3 功能完整，TTS 同步修复（6 轮收敛），测试防护网建立（SelfTest 61 项 + ohosTest 50 项），工具链配置完成（CodeGraph + autolearn + Karpathy）。详见 `progress/STATUS.md`。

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

### 修改代码后必须执行的 6 步
0. 业界方案调研（查 module-features-matrix.md）
1. 编译通过（hvigorw assembleHap）
2. SelfTest 0 failed（设备运行 61 项）
3. 受影响模块用例验证
4. 设备布局 dump 验证
5. 回归场景检查（TTS/布局/数据）
6. 更新覆盖报告

## 日志标签

- `A09901` — SearchPage / MainPage / ReaderPage / ContentCache / Storage / SelfTest
- `A09902` — TTSManager / AVSessionManager
- `A09903` — BookSourceEngine
- `A09904` — BookshelfManager
- `A09905` — LocalBookManager
