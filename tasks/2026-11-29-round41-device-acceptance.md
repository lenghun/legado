# 第 41 轮验收报告：WiFi 真机安装与设备旅程（2026-11-29）

## 结论

本轮把第 40 轮遗留的「设备证据」补上了：WiFi 真机安装成功，**857 项设备 UT 全绿**，开书、目录跳章、杀进程恢复、听书/暂停/继续、退后台、锁屏媒体控制都在 PSN-AL00 上实际跑过。

真机复验时发现并修复了一个 UI 缺陷：**从目录跳章后，顶栏章节名不刷新**。修复后同一操作立即显示新章节名；同时给 `arkui-audit.py` 增加 A8 检查，防止同类「父组件传值但没声明 `@Prop`」的成员再进仓。

全量 CI 为 **ALL GREEN**：node UT 776 PASS、depcruise 0 violations、lint / slop / arkui / doc-blackbox / consistency 全过、ArkTS `BUILD SUCCESSFUL`。

**没有验证的部分写在最后一节**，不拿脚本可执行冒充人眼/人耳验收。

## 1. 设备与基线

| 项 | 值 |
|---|---|
| 设备 | PSN-AL00，1084×2412 |
| 连接 | `hdc tconn 192.168.0.100:34773` → `TCP Connected`（沿用 11-27 的地址，端口未变） |
| 仓库基线 | `5c67cb9`，工作区干净，与 origin/master 同步 |
| 应用版本 | 2.3.20（`bm dump` 与包内一致） |
| 安装方式 | `install.ps1 -Device phone -Address …`，`-r` 覆盖安装，保留数据 |

手机不响应 ICMP，全程用 `hdc tconn` / TCP 判活，没有用 ping 判「设备离线」。

## 2. 设备 UT

`.\run-all-tests.ps1 -DeviceId 192.168.0.100:34773`

| 项 | 值 |
|---|---|
| 套件 | 67 |
| 用例 | 857 |
| 结果 | `Tests run: 857, Failure: 0, Error: 0, Pass: 857, Ignore: 0` |
| 日志 | `test-reports/test_run_20261129_104253.log`（498KB） |

解析方式：按 `OHOS_REPORT_STATUS: test=` 去重得到 857 个用例名，末行 `OHOS_REPORT_RESULT` 与 `TestFinished-ResultCode: 0` 一致。

## 3. 用户旅程验收

| 旅程站点 | 设备结果 | 证据与说明 |
|---|---|---|
| 搜书 | **NotRun** | 本轮没有操作搜索框，不能写通过 |
| 开书、恢复上次位置 | **Passed** | 书架「读到 第392章」→ 打开回到该章；恢复后控制栏标题与进度一致 |
| 目录跳章 | **Passed（修复后）** | 跳到第393/397/399章，正文、页码、进度同步变化；修复前标题不刷新，见 §4 |
| 杀进程后恢复 | **Passed** | 跳到第399章后 `aa force-stop`，重开并进书仍停在第399章（404/2510） |
| 翻页 / 上一章 / 下一章 | **部分** | 只验了目录跳章与 TTS 自动翻页；未单独点「上一章/下一章」按钮 |
| 末章边界 | **NotRun** | 该书 2510 章，未跳到末尾 |
| 自动连播遇空章 | **NotRun** | 需要构造空章场景，本轮未做 |
| 换源面板 | **Passed（仅打开）** | 面板列出当前源「三九小说」与候选（笔趣阁⑩⑤ 29237章、棉花糖小说、笔趣阁⑮…）；**未实际切源** |
| 听书启动 | **Passed** | `TTSManager createSystemEngine language=zh-CN person=0` → `OK`，页面自动推进（1/15 → 2/15） |
| 暂停 / 继续 | **Passed** | 状态机日志 `PLAYING→PAUSED_USER`（chunk=5/6）→ `PAUSED_USER→PLAYING`（沿用 chunk=5/6） |
| 退后台播放 | **Passed** | Home 后 App 仍在后台，音频帧持续（`AudioLogUtils` 时间戳跟进） |
| 锁屏播放 | **Passed** | `power-shell suspend` 后音频帧继续；锁屏出现媒体卡片，标题为当前章节 |
| 锁屏控制 | **Passed** | 锁屏卡片点暂停/播放 → `cause=avcmd_pause` / `avcmd_play`，`bgTask=OK`，`rss≈160MB` |

## 4. 发现并修复的缺陷

### 现象

从目录跳到「正文 第393章」后：正文已换、页码 `1/15`、进度 `398/2510章`，但顶栏标题仍是「正文 第392章」。收起再打开控制栏仍不刷新；冷启动后才正确。

### 根因

`entry/src/main/ets/pages/components/ReaderTopBar.ets` 里 `chapterName` 是普通成员：

```ts
@Prop currentIdx: number;      // 会跟随父组件刷新
chapterName: string = '';      // 只在创建时初始化
```

ArkUI 的普通成员只在组件创建时由父组件初始化，父组件重渲染不会更新；同一行的进度文本用 `@Prop currentIdx`，所以「进度会变、标题不变」。

### 修复

- `chapterName` 改为 `@Prop chapterName: string = ''`。
- `scripts/arkui-audit.py` 增 **A8**：struct 里无装饰器的 `string/number/boolean` 成员，若出现在父组件 `Struct({ key: … })` 的顶层参数里即报错。

### 先红后绿

| 阶段 | 结果 |
|---|---|
| 加 A8，未改组件 | `arkui-audit` 退出码 1，命中 1 处：`ReaderTopBar.ets:17  ReaderTopBar.chapterName` |
| 改 `@Prop` 后 | `arkui-audit: 0 finding(s)（扫描 45 个 .ets）`，A1~A8 全 0 |

### 真机复验

| 操作 | 修复前 | 修复后 |
|---|---|---|
| 目录跳到第393章 | 标题停在第392章 | — |
| 目录跳到第397章 | — | 标题「正文 第397章 复仇的少女」，进度 402/2510 |
| 收开控制栏 | 仍是旧标题 | 仍是第397章（未回退） |
| 跳到第399章后收开控制栏 | — | 标题「正文 第399章 托付终身」，进度 404/2510 |

## 5. 证据路径

| 内容 | 路径 |
|---|---|
| 签包日志 | `.ai-notes/build-round41-install.log`、`test-reports/build_hap_20261129_100138.log` |
| 安装日志 | `.ai-notes/install-round41-wifi.log` |
| 设备 UT 日志 | `test-reports/test_run_20261129_104253.log` |
| 全量 CI | `.ai-notes/ci-round41-a8.log` |
| 跳章前（标题正确） | `.ai-notes/verify-1-before.json` |
| 跳章后（修复前，标题停留 392） | `.ai-notes/reader-after-jump.json`、`verify-3-after.json` 的前置对照 |
| 跳章后（修复后 397） | `.ai-notes/verify-3-after.json`、`verify-4-toggle.json` |
| 跳到 399 后杀进程再恢复 | `.ai-notes/verify-11-jump399.json`、`verify-12-after-kill.json` |
| 换源面板 | `.ai-notes/verify-6-switch-panel.json` |
| 锁屏媒体卡片 | `.ai-notes/fg-after-lock.json` |
| 截图 | `.ai-notes/device-lock.jpeg`、`.ai-notes/verify-5-fixed.jpeg` |

## 6. 未做清单

- **实际换源切换**：只验证面板候选列表，没有点选其他源并确认正文/章节定位。
- **末章边界**：没有跳到 2510 章验证「下一章不越界」。
- **空章连播**：没有构造空章，未验「静默跳过 + 超限提示换源」。
- **搜书**：没有操作搜索入口。
- **人眼视觉**：排版、字距、字体、面板样式没有人工目检；截图仅作证据留存。
- **人耳听感**：真实出声、音色、语速只能由音频帧与状态机推断，未用人耳确认。
- **性能数字**：只采到 `rss≈160MB` 一个点，不能据此声称更快或更省内存。

## 7. 复现命令

```powershell
cd E:\workspace\read-listen
& 'E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe' tconn 192.168.0.100:34773
.\run-all-tests.ps1 -DeviceId 192.168.0.100:34773
.\build.ps1 -Mode hap
.\install.ps1 -Device phone -Address 192.168.0.100:34773
python scripts\arkui-audit.py          # 应输出 0 finding
& 'C:\Program Files\Git\bin\bash.exe' scripts/ci.sh
```

真机跳章复验：书架点书 → 点屏幕中央出控制栏 → 点「目录」→ 选目标章 → 看顶栏标题是否与进度一致。
