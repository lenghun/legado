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
| `app/entry/src/main/ets/common/TTSManager.ets` | TTS 朗读管理（分块 + 自动续播） |
| `app/entry/src/main/ets/common/BookshelfManager.ets` | 书架持久化 |
| `app/entry/src/main/ets/common/Storage.ets` | preferences 封装 |
| `app/entry/src/main/ets/pages/SearchPage.ets` | 搜索 + 书架 + 书源导入 + bridge 拦截 |
| `app/entry/src/main/ets/pages/ChapterListPage.ets` | 章节目录 |
| `app/entry/src/main/ets/pages/ReaderPage.ets` | 阅读 + TTS 控制 |
| `app/entry/src/main/resources/rawfile/bridge.html` | WebView JS 引擎 + legado.* API |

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

项目处于 CRITICAL bug 修复阶段。Oracle 第一轮检视发现 6 CRITICAL + 14 MODERATE + 7 MINOR。CRITICAL bug 代码已编辑但未真机验证。详见 `progress/STATUS.md`。

## 开发约束

修改代码前必读 `docs/constraints.md`。关键约束：
- ArkTS 严格模式，禁止 `any`/`unknown`
- WebView 1x1 像素，URL 拦截通信（javaScriptProxy 不可用）
- HTTP 头过滤 Origin/Referer/Host
- TTS 单次上限 10000 字符
- bridge 返回结果必须带请求 ID

## 日志标签

- `A09901` — SearchPage
- `A09902` — TTSManager
- `A09903` — BookSourceEngine
- `A09904` — BookshelfManager
