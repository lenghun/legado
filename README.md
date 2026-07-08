# 听书 App

HarmonyOS NEXT 6.1+ 小说听书应用。导入 Legado 书源 → 搜索小说 → TTS 朗读 → 后台连续听书。

## 功能

- 导入 Legado Tauri .js 书源（从 yckceo.com）
- 多书源并行搜索，结果去重
- 章节列表 + TTS 朗读
- 后台播放 + 自动连读
- 书架 + 阅读位置记忆
- 倍速调节（0.5x~2.0x）+ 睡眠定时

## 目录结构

```
read-listen/
├── app/          # HarmonyOS 工程
├── docs/         # 设计文档 + 技术约束
│   ├── LISTENBOOK-DESIGN.md     # 完整设计与使用文档
│   ├── ux-polish-design.md      # 体验打磨设计
│   └── constraints.md           # 技术约束清单
├── reviews/      # 代码检视报告
│   └── oracle-round1.md         # Oracle 第一轮检视（6 CRITICAL + 14 MODERATE + 7 MINOR）
├── progress/     # 进度跟踪
│   ├── STATUS.md                # 当前进度总览
│   └── todo.md                  # 待办清单
├── signing/      # 签名材料
└── AGENTS.md     # 项目指令
```

## 快速开始

### 编译

```powershell
$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:PATH = "E:\soft\DevEco Studio\jbr\bin;$env:PATH"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"
& "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

### 安装

```powershell
& "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe" install "app\entry\build\default\outputs\default\entry-default-signed.hap"
```

### 查看日志

```powershell
& "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe" shell "hilog -x 2>/dev/null | grep 'A09901' | tail -30"
```

## 使用

1. 打开「听书」App
2. 点「书源」→ 粘贴书源 URL → 导入
   - 推荐：`https://www.yckceo.com/legadotauri/shuyuan/json/id/36`（天悦小说）
3. 输入小说名 → 搜索
4. 点击结果 → 自动加入书架
5. 选择章节 → 点 ▶ 朗读

## 技术栈

| 能力 | 来源 |
|------|------|
| TTS | HarmonyOS Core Speech Kit（聆小珊女声） |
| 书源 | Legado Tauri .js 格式 |
| 存储 | HarmonyOS preferences |
| 后台播放 | backgroundModes + AVSession |
| 通信 | WebView URL 拦截（bridge:// 协议） |

## 当前状态

CRITICAL bug 修复中。详见 `progress/STATUS.md`。
