# 第 41 轮验收报告：WiFi 真机安装与设备旅程（2026-11-29）

## 结论

本轮在 WiFi 真机（PSN-AL00）上把第 40 轮遗留的设备证据补齐：安装、857 项设备 UT、搜书、开书、目录跳章、杀进程恢复、手动翻页、末章边界、实际换源、听书/暂停/继续、退后台、锁屏控制、空章连播，**13 个旅程站点全部真机验过**。

过程中修掉两个真缺陷：

1. **目录跳章后顶栏章节名不刷新**——`ReaderTopBar.chapterName` 缺 `@Prop`；同时给 `arkui-audit` 增加 A8 门禁。
2. **本地 TXT 导入必失败**——picker 返回 `file://docs/...` 时 `statSync(uri)` / `createStreamSync(uri)` 报 ENOENT；改成 `openSync(uri)` + `readSync(fd)`。

全量 CI 为 **ALL GREEN**：node UT 776 PASS、depcruise 0 violations、lint / slop / arkui / doc-blackbox / consistency 全过、ArkTS `BUILD SUCCESSFUL`。

未做：人眼视觉、人耳听感、性能采样（见 §7），这三项不是功能闭环，不写成通过。

## 1. 设备与基线

| 项 | 值 |
|---|---|
| 设备 | PSN-AL00，1084×2412 |
| 连接 | `hdc tconn 192.168.0.100:34773` → `TCP Connected`（中途断连一次，重连即恢复） |
| 仓库基线 | `5c67cb9`，工作区干净，与 origin/master 同步 |
| 应用版本 | 2.3.20（`bm dump` 与包内一致） |
| 安装方式 | `install.ps1 -Device phone -Address …`，`-r` 覆盖安装，保留数据 |

手机不响应 ICMP，全程用 `hdc tconn` / TCP 判活。

## 2. 设备 UT

`.\run-all-tests.ps1 -DeviceId 192.168.0.100:34773`

| 项 | 值 |
|---|---|
| 套件 | 67 |
| 用例 | 857 |
| 结果 | `Tests run: 857, Failure: 0, Error: 0, Pass: 857, Ignore: 0` |
| 日志 | `test-reports/test_run_20261129_104253.log`（498KB） |

## 3. 用户旅程验收（13/13）

| 旅程站点 | 设备结果 | 证据 |
|---|---|---|
| 搜书 | **Passed** | 输入「剑来」→ `228/249 源 · 已出 909 本` → 合并 1345 条、显示前 100（`c16-results.json`） |
| 从搜索结果开书 | **Passed** | 点结果进阅读页，目录与正文加载完成（`c17/c18`） |
| 开书、恢复上次位置 | **Passed** | 书架「读到 第392章」→ 打开回到该章，标题与进度一致 |
| 目录跳章 | **Passed** | 跳到 393/397/399 章，正文、页码、进度同步，标题立即跟随（`verify-3-after`） |
| 杀进程后恢复 | **Passed** | 跳 399 后 `aa force-stop`，重开仍在第399章（404/2510）（`verify-12`） |
| 手动翻页 | **Passed** | 第2517章内 1/8 → 2/8 → … → 8/8（横向慢滑） |
| 末章边界 | **Passed** | 打开第2518/2518章，到 8/8 后继续左滑停住，进程存活、无异常日志（`c80`） |
| 换源（实际切换） | **Passed** | 切到「稻草书屋」后目录与正文正确；错书源会被自动切走（详见 §4.1） |
| 听书启动 | **Passed** | `createSystemEngine language=zh-CN` → OK，页面自动推进 1/15 → 2/15 |
| 暂停 / 继续 | **Passed** | `PLAYING→PAUSED_USER`（chunk 5/6）→ `→PLAYING`，沿用同一 chunk |
| 退后台播放 | **Passed** | Home 后仍在后台出声，音频帧时间戳持续跟进 |
| 锁屏播放与控制 | **Passed** | 锁屏媒体卡片；卡片暂停/播放 → `avcmd_pause` / `avcmd_play`，`bgTask=OK`，`rss≈160MB` |
| 空章连播 | **Passed** | 见 §4.2：1→3 章自动跳过空章，读完 3/3 停止 |

## 4. 三个值得记录的真机事实

### 4.1 换源：机制通过，候选源里混进了错书

切到「笔趣阁⑩⑤（29237章）」「棉花糖小说」「天域小说网」时，对方返回的目录其实是另一本书《陆地键仙》，App 的章节校验发现后**自动切走**，最终停在「稻草书屋（2518章）」，目录与正文正确。

- 切换动作：`Switched 偷香高手 to source …`，书架「读到」同步更新。
- 章节定位：章节名对不上时按**原索引**回退（本次从第399章落到第1章）；换源后建议先看标题再继续读。

### 4.2 空章连播：用本地样本构造出来了

真机上空的本地 TXT 章会被解析器直接丢掉（`body.length > 50` 才保留），所以「空章」要用**标记正文**构造：第二章正文 80 个 `<br>`（解析时 320 字保留，加载时清洗成空白）。

样本 `empty-chapter-test5.txt`：第一章 90 字 / 第二章 `<br>`×80 / 第三章 85 字，导入后 3 章。

实测：从第一章起播 → +7s 仍在第一章 → +15s 已在第三章（中间空章静默跳过）→ 读完 3/3 自动停止、按钮回到「听书」，进程存活。
手动打开纯空章（另一份样本）时显示「本地文件该章为空」，即手动路径不跳过、自动路径跳过，符合设计。

> 踩坑记录：正文里写「这是第一章…」会被扩展标题规则 `^.*第X章` 当成章节标题，把正文吞掉；样本正文要避开这类字样。

### 4.3 本地 TXT 导入：修掉一个必现缺陷

首次真机导入报 `pickLocalFile failed: No such file or directory`。加日志后拿到 URI：
`file://docs/storage/Users/currentUser/Download/com.huawei.hmos.browser/empty-chapter-test.txt`

根因：`fileIo.statSync(uri)` 与 `fileIo.createStreamSync(uri, 'r')` 都不接受 `file://docs/...`；`openSync(uri)` 可以。

修复：`openSync(uri)` 拿 fd → `statSync(fd)` 取大小 → `readSync(fd, buf)` 分块读；URI 打不开时退回 `new fileUri.FileUri(uri).path`。分块解码、编码探测、让出事件循环的语义不变。修复后真机导入成功（「共 3 章」），并顺带验证了空章样本。

## 5. 跳章标题缺陷（本轮前半段修复）

| 阶段 | 结果 |
|---|---|
| 现象 | 跳到第393章后正文/进度已到 398/2510，顶栏仍显示第392章，冷启动才恢复 |
| 根因 | `ReaderTopBar.chapterName` 是普通成员，ArkUI 只在创建时初始化；同行的 `currentIdx` 是 `@Prop` |
| 修复 | `@Prop chapterName`；`arkui-audit` 新增 A8（父组件传值但成员无 `@Prop`） |
| 先红后绿 | 加 A8 时命中 `ReaderTopBar.ets:17`（退出码 1）；改完 0 finding |
| 真机复验 | 跳到 397 后标题「正文 第397章 复仇的少女」，收开控制栏不回退；跳到 399 同样正确 |

## 6. 证据路径

| 内容 | 路径 |
|---|---|
| 签包/安装 | `.ai-notes/build-round41-install.log`、`.ai-notes/install-round41-wifi.log` |
| 设备 UT | `test-reports/test_run_20261129_104253.log` |
| 全量 CI | `.ai-notes/ci-round41-a8.log`、`.ai-notes/ci-round41-import.log` |
| 搜书 | `.ai-notes/c15-huawei-ime.json`、`c16-results.json`、`c17/c18` |
| 跳章/恢复 | `.ai-notes/verify-3-after.json`、`verify-11-jump399.json`、`verify-12-after-kill.json` |
| 换源 | `.ai-notes/c24-panel.json`、`c39-switch3.json`、`c40-toc1.json` |
| 末章 | `.ai-notes/c76-last-chapter.json`、`c80-last-page.json` |
| 导入修复 | `.ai-notes/c99-import4.json`（4 本）、`g6-imported3.json`（1 章过滤）、`h3-import4.json`、`i3-import5.json`（3 章） |
| 空章连播 | `.ai-notes/i7-mid.json`（7s 第一章）、`i9-t15.json`（15s 第三章）、`j1-final.json`（3/3 停止） |
| 截图 | `.ai-notes/device-lock.jpeg`、`.ai-notes/verify-5-fixed.jpeg` |

## 7. 未做清单（不冒充通过）

- **人眼视觉**：排版、字距、字体、面板样式没有人工目检；截图仅作证据留存。
- **人耳听感**：真实出声、音色、语速只能由音频帧与状态机推断。
- **性能数字**：只采到 `rss≈160MB` 一个点，不能据此声称更快或更省内存。

另记：设备原输入法（讯飞）会话卡死会让 `uitest uiInput text` 完全失效，切到华为输入法后中文注入正常；这是环境问题，不是 App 缺陷。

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

空章复验：导入 `empty-chapter-test5.txt`（第一章 90 字 / 第二章 `<br>`×80 / 第三章 85 字）→ 打开 → 听书 → 观察 7s 在第一章、15s 到第三章、读完 3/3 停止。
