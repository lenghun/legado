# 听书

HarmonyOS NEXT 小说听书应用。导入 Legado 书源 → 搜索小说 → TTS 朗读 → 后台连续听书。

## 功能

- 导入 Legado 书源（单个 + 合集 URL）
- 多书源并行搜索，结果去重
- 章节列表 + TTS 朗读（每段高亮同步）
- 后台播放 + 锁屏控制 + 通知栏常驻
- 书架 + 阅读位置记忆
- 倍速调节（0.5x~2.0x）+ 睡眠定时
- 本地 TXT 导入
- 二维码扫描导入书源
- 换源面板
- 纯黑 OLED 主题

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
│       └── ohosTest/ets/ ← 测试代码（108 项）
│           ├── test/          ← Ability.test.ets
│           ├── testability/   ← TestAbility
│           └── testrunner/    ← OpenHarmonyTestRunner
├── AGENTS.md             ← 项目指令（agent 自动发现）
├── CLAUDE.md             ← 指向 AGENTS.md
├── run-tests.ps1         ← 强制验证脚本
├── docs/                 ← 设计文档 + 技术约束
├── PROGRESS.md           ← 进度跟踪（已知限制 + 模拟器验证状态）
└── README.md
```

## 快速开始

### 编译

```powershell
$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:PATH = "E:\soft\DevEco Studio\jbr\bin;$env:PATH"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"
& "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

### 运行测试

```powershell
.\run-tests.ps1
```

### 安装到设备/模拟器

```powershell
$hdc = "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
& $hdc install "entry\build\default\outputs\default\entry-default-signed.hap"
```

## 技术栈

| 能力   | 来源                           |
| ---- | ---------------------------- |
| TTS  | HarmonyOS Core Speech Kit    |
| 书源   | Legado Tauri .js 格式          |
| 存储   | HarmonyOS preferences + 文件存储 |
| 后台播放 | backgroundModes + AVSession  |
| 通信   | WebView URL 拦截（bridge:// 协议） |
| 测试   | @ohos/hypium (108 项 ohosTest) |
