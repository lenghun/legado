# 第 41 轮验收报告：WiFi 真机安装与设备旅程（2026-11-29）

## 结论

本轮在 WiFi 真机（PSN-AL00）上补齐了第 40 轮遗留的设备证据：安装、857 项设备 UT、搜书、开书、目录跳章、杀进程恢复、实际换源、听书/暂停/继续、退后台、锁屏控制、末章边界都实际跑过。

真机复验时发现并修复了一个 UI 缺陷：**从目录跳章后，顶栏章节名不刷新**。修复后同一操作立即显示新章节名；同时给 `arkui-audit.py` 增加 A8 检查，拦「父组件传值但没声明 `@Prop`」的成员。

唯一没闭环的是**空章连播**：它需要一本「第二章为空」的本地 TXT，而真机文件选择器是系统 UIExtension，`dumpLayout` 看不到内部条目，脚本无法选中文件。该逻辑只有 node UT 证据，设备上未构造出场景。

全量 CI 为 **ALL GREEN**：node UT 776 PASS、depcruise 0 violations、lint / slop / arkui / doc-blackbox / consistency 全过、ArkTS `BUILD SUCCESSFUL`。

## 1. 设备与基线

| 项 | 值 |
|---|---|
| 设备 | PSN-AL00，1084×2412 |
| 连接 | `hdc tconn 192.168.0.100:34773` → `TCP Connected` |
| 仓库基线 | `5c67cb9`，工作区干净，与 origin/master 同步 |
| 应用版本 | 2.3.20（`bm dump` 与包内一致） |
| 安装方式 | `install.ps1 -Device phone -Address …`，`-r` 覆盖安装，保留数据 |

手机不响应 ICMP，全程用 `hdc tconn` / TCP 判活，没有用 ping 判「设备离线」。中途无线调试断过一次，`hdc tconn` 重连即恢复。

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
| 搜书 | **Passed** | 输入「剑来」→ `搜索中… 228/249 · 已出 909 本` → 完成后 `已合并 1345 条，显示前 100` |
| 从搜索结果开书 | **Passed** | 点结果进入阅读页，目录与正文加载完成（`第11章…`，1/10 页） |
| 开书、恢复上次位置 | **Passed** | 书架「读到 第392章」→ 打开回到该章；标题与进度一致 |
| 目录跳章 | **Passed** | 跳到 393 / 397 / 399 章，正文、页码、进度同步；顶栏标题立即跟随（修复后） |
| 杀进程后恢复 | **Passed** | 跳到第399章后 `aa force-stop`，重开进书仍停在第399章（404/2510） |
| 手动翻页 | **Passed** | 第2517章内 1/8 → 2/8 → … → 8/8（横向慢滑） |
| 末章边界 | **Passed** | 打开第2518/2518章（第2517章 大结局），到 8/8 后继续左滑，停在本章末页，进程存活、无异常日志 |
| 换源（实际切换） | **Passed（有数据质量备注）** | 见 §4.1：源确实切换、书架更新、目录重载、正文为该源内容；章节定位按索引保留 |
| 听书启动 | **Passed** | `createSystemEngine language=zh-CN` → OK，页面自动推进 1/15 → 2/15 |
| 暂停 / 继续 | **Passed** | `PLAYING→PAUSED_USER`（chunk=5/6）→ `→PLAYING`，沿用同一 chunk |
| 退后台播放 | **Passed** | Home 后 App 在后台，音频帧时间戳持续跟进 |
| 锁屏播放与控制 | **Passed** | 锁屏媒体卡片；卡片上暂停/播放 → `avcmd_pause` / `avcmd_play`，`bgTask=OK`，`rss≈160MB` |
| 空章连播 | **NotRun** | 需要本地 TXT（第二章为空），文件选择器无法脚本选中，见 §6 |

## 4. 两处需要说明的真机现象

### 4.1 换源：机制通过，但候选源里混入了错书

实测把《偷香高手》依次切到「笔趣阁⑩⑤（29237章）」「棉花糖小说（2890章）」「天域小说网」，这三家返回的章节目录其实是另一本书《陆地键仙》（首章「新书【陆地键仙】发布」）。App 的章节校验发现异常后**自动切走**（`ChapterListLoader: Auto-switched to: 天域小说网`），最终停在「稻草书屋（2518章）」，章节目录正确（第0001章 宋青书的前世今生），正文正确。

- 切换动作本身：`Switched 偷香高手 to source http://… (kept chapterName=…)`，书架「读到」同步更新。
- 章节定位：日志 `switch chapter: target=403 saved=正文 第399章 old=403`——当新源章节名与旧名对不上时，按**原索引**回退；索引不同源的编号规则不同，用户可能落到别的位置（本次从第399章落到第1章）。
- 书架「读到」在返回书架那一刻可能还是旧章节名（数据已更新，重开书能恢复到正确位置），属于渲染时序，不影响恢复。

### 4.2 输入法导致的「搜不了书」

第一次输入中文时，`uitest uiInput text` 无任何效果，App 日志刷 `stopInputSession failed: input method client error … the edit box is not focused`。原因是设备当前输入法是讯飞（`com.iflytek.inputmethod.iFlytekInputIME`，FULL_EXPERIENCE_MODE），输入法会话卡住。

`ime -s com.huawei.hmos.inputmethod` 切到华为输入法后，中文注入立刻正常（`TextInput text='剑来'`）。这不是 App 缺陷，是设备环境；记录在此以免下次误判。

## 5. 缺陷：跳章后标题「卡在上一章」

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

## 6. 未做清单（不冒充通过）

- **空章连播**：需要「第二章为空」的本地 TXT。设备只允许 shell 写 `/data/local/tmp`，文件选择器不可见；改走浏览器下载到「下载」目录后，系统文件选择器是 UIExtension，`dumpLayout` 只能看到外层「最近/浏览」标签，选不中文件。该逻辑仅有 node UT（`decideEmptyChapterAction`、`reader_emptyChapter_autoSkipUsesPageCompletion`），**设备未验**。
- **人眼视觉**：排版、字距、字体、面板样式没有人工目检；截图仅作证据留存。
- **人耳听感**：真实出声、音色、语速只能由音频帧与状态机推断，未用人耳确认。
- **性能数字**：只采到 `rss≈160MB` 一个点，不能据此声称更快或更省内存。

## 7. 证据路径

| 内容 | 路径 |
|---|---|
| 签包日志 | `.ai-notes/build-round41-install.log`、`test-reports/build_hap_20261129_100138.log` |
| 安装日志 | `.ai-notes/install-round41-wifi.log` |
| 设备 UT 日志 | `test-reports/test_run_20261129_104253.log` |
| 全量 CI | `.ai-notes/ci-round41-a8.log` |
| 搜书输入与结果 | `.ai-notes/c15-huawei-ime.json`、`c16-results.json` |
| 搜索结果开书 | `.ai-notes/c17-open-from-search.json`、`c18-opened.json` |
| 跳章复验（修复后） | `.ai-notes/verify-3-after.json`、`verify-4-toggle.json` |
| 杀进程恢复 | `.ai-notes/verify-11-jump399.json`、`verify-12-after-kill.json` |
| 换源面板与切换 | `.ai-notes/c24-panel.json`、`c39-switch3.json`、`c40-toc1.json` |
| 末章边界 | `.ai-notes/c76-last-chapter.json`、`c80-last-page.json` |
| 锁屏媒体卡片 | `.ai-notes/fg-after-lock.json` |
| 文件选择器受阻 | `.ai-notes/c57-picker-all.json`、`c61-reader.json`、`c83-picker-recent.json` |
| 截图 | `.ai-notes/device-lock.jpeg`、`.ai-notes/verify-5-fixed.jpeg` |

## 8. 复现命令

```powershell
cd E:\workspace\read-listen
& 'E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe' tconn 192.168.0.100:34773
.\run-all-tests.ps1 -DeviceId 192.168.0.100:34773
.\build.ps1 -Mode hap
.\install.ps1 -Device phone -Address 192.168.0.100:34773
python scripts\arkui-audit.py          # 应输出 0 finding
& 'C:\Program Files\Git\bin\bash.exe' scripts/ci.sh
```

真机跳章复验：书架点书 → 点屏幕中央出控制栏 → 「目录」→ 选目标章 → 顶栏标题应与进度一致。
真机末章复验：目录内多次上滑到底 → 点第2518章 → 横向慢滑到 8/8 → 继续左滑应停住。
