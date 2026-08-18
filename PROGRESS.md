# 项目进度

> 最后更新: 2026-08-19
> 版本: 1.3.3
> 状态: **AGC审核问题修复完成 · UT全量通过(716/716) · 端到端UT覆盖 · RCA全PASS(32/32) · 正式app生成 · Bundle ID: com.opensource.audiobook**

## 当前里程碑：发布准备期（v1.3.3 AGC审核问题修复+全量验证）

### 本轮完成（2026-08-19 — AGC审核问题修复+UT全量通过+端到端UT+RCA全PASS）

| # | 修复 | 状态 |
|---|------|------|
| 31 | 文件名URL编码乱码修复（LocalBookImport.ets decodeURI） | ✅ |
| 32 | 章节加载验证放宽（空目录显示"无目录"，空章节显示"无章节"） | ✅ |
| 33 | checkSource误判Legado JSON书源修复（书源不再被全删） | ✅ |
| 34 | bridge.html JSON响应解析+@put/@get支持 | ✅ |
| 35 | AVSession stop事件防抖（朗读没声音修复） | ✅ |
| 36 | 顶部双重间距修复（BookshelfView/SourceView/SettingsView移除重复padding） | ✅ |
| 37 | 换源页状态栏适配（SwitchSourcePanel statusBarInset） | ✅ |
| 38 | 章节目录界面风格统一（ChapterListPage StyleSpec） | ✅ |
| 39 | 页面框架固定（无书源/无目录时菜单不消失） | ✅ |
| 40 | TTSAudioHelper/AlertDialogHelper/MockBookSourceEngine 新建 | ✅ |
| 41 | IBookSourceEngine接口+端到端UT（5个流程mock数据） | ✅ |
| 42 | 716个UT全量通过（7个失败修复） | ✅ |
| 43 | run-all-tests.ps1 一键测试脚本 | ✅ |
| 44 | rca-check.py RCA检查脚本 | ✅ |
| 45 | RCA回溯32个BUG全PASS | ✅ |
| 46 | 正式app生成（default签名+assembleApp release） | ✅ |
| 47 | 固定编译/测试/发布脚本+清理临时文件 | ✅ |

### 固定脚本使用说明（2026-08-19）

工程根目录下有4个固定脚本，以后直接调用不再重复创建：

| 脚本 | 用途 | 用法 |
|------|------|------|
| `build.ps1` | 通用编译（hap/app/test三模式） | `.\build.ps1 [-Mode hap\|app\|test]` |
| `install.ps1` | 安装到设备（模拟器/真机/全部） | `.\install.ps1 [-Device emulator\|phone\|all]` |
| `release.ps1` | 一键发布流程 | `.\release.ps1` |
| `run-all-tests.ps1` | 一键全流程测试 | `.\run-all-tests.ps1 [-DeviceId 127.0.0.1:5555]` |

**build.ps1 — 通用编译脚本**
- `-Mode hap`（默认）：编译hap，用zidong签名（真机测试用）
  - 产物：`entry\build\default\outputs\default\entry-default-signed.hap`
- `-Mode app`：编译正式app，用default签名（正式发布用）
  - 产物：`build\outputs\default\read-listen-default-signed.app`
- `-Mode test`：编译ohosTest模块
  - 产物：`entry\build\default\outputs\ohosTest\entry-ohosTest-signed.hap`
- 环境变量固定设置（JAVA_HOME、DEVECO_SDK_HOME、PATH）
- 编译失败输出完整错误并退出码1，成功输出产物路径和大小
- 日志保存到 `test-reports\build_<mode>_<timestamp>.log`

**install.ps1 — 安装到设备脚本**
- `-Device emulator`（默认）：安装到模拟器 `127.0.0.1:5555`
- `-Device phone`：安装到真机 `6CS9K26108013767`
- `-Device all`：两个都装
- 流程：卸载旧版 → 安装新版 → 启动app（aa start）
- signingConfig在编译时已设好，安装脚本不改配置
- hdc路径用反斜杠，禁止hdc kill

**release.ps1 — 一键发布流程**
1. 改signingConfig为default（正式签名）
2. 编译assembleApp（release）
3. 改回signingConfig为zidong（测试签名）
4. 输出.app文件路径和大小
5. git add -A && git commit && git push
6. 运行rca-check.py确认全PASS（38/38）
7. 输出发布摘要

**run-all-tests.ps1 — 一键全流程测试**
- 编译主模块 → 编译测试模块 → 安装 → 运行测试 → 解析结果
- 退出码0=全通过，1=任何失败
- 日志保存到 `test-reports\` 目录

**已清理的临时脚本（不再使用）：**
- 工程根目录：build_release.ps1, build_icon_verify.ps1, build_run.ps1, run-tests.ps1
- 用户目录：build_app.ps1, build_hap.ps1, build_hap_relaxed.ps1, build_relax.ps1, build_relax2.ps1, build_relax3.ps1, build_test_hap_relaxed.ps1, check_wfp.ps1

### 本轮修复（2026-08-16 第一轮）

| # | 修复 | 状态 |
|---|------|------|
| 1 | 版本号 1.3.1→1.3.2（app.json5 versionCode=1000035 + SettingsView） | ✅ |
| 2 | 编译成功，signed hap 已生成安装到模拟器 | ✅ |
| 3 | 规则体系重构 — 全局 AGENTS.md（职责边界+行动前checklist+并行执行+错误分析纪律） | ✅ |
| 4 | memory 精简到核心规则+索引 | ✅ |
| 5 | 新建 delegation-boundary skill（委托边界判定） | ✅ |
| 6 | hermes-skills 仓库推送 global-AGENTS.md 和 delegation-boundary skill | ✅ |
| 7 | M01 导入搜索验证 — 7项全通过（A01,A05,A08,A09,F01,F08,G10） | ✅ |

### 用例验证结果（2026-08-16）

| 模块 | 验证范围 | 通过/总数 | 状态 |
|------|----------|-----------|------|
| M01 导入搜索 | A01,A05,A08,A09,F01,F08,G10 | 7/7 | ✅ 全通过 |
| M02 阅读翻页 | 进入ReaderPage零等待、自动换源逻辑、错误覆盖层 | 3/3 | ✅ 全通过 |
| M03 听书播放 | — | — | ⛔ 书源API问题无法验证 |
| M04 断点续读 | — | — | ⛔ 书源API问题无法验证 |
| M05 换源 | — | — | ⛔ 书源API问题无法验证 |
| M06 书源管理 | — | — | ⛔ 书源API问题无法验证 |
| M07 书架管理 | — | — | ⛔ 书源API问题无法验证 |
| M08 设置缓存 | — | — | ⛔ 书源API问题无法验证 |
| M09 异常边界 | — | — | ⛔ 书源API问题无法验证 |
| M10 睡眠定时 | — | — | ⛔ 书源API问题无法验证 |

### 历史修复（2026-08-12）

| # | 修复 | 状态 |
|---|------|------|
| 8 | TTS 预加载下一页 chunk（方案C） | ✅ 踩坑#25 |
| 9 | 调换 speakPreloaded/setPage 顺序（TTS 先于 UI 重渲染） | ✅ |
| 10 | 页面底部文字溢出（PAGE_INDICATOR_HEIGHT 估算修正 + 安全余量） | ✅ 踩坑#26 |
| 11 | MIT License 添加 | ✅ |

### 历史修复（2026-08-11）

| # | 修复 | 状态 |
|---|------|------|
| 12 | 全部文件减行达标（ReaderPage 791, BookshelfView 365, BookSourceEngine 244） | ✅ |
| 13 | splitMergedChapters 相对路径 URL 补全 | ✅ |
| 14 | 调试日志清理 24 行 | ✅ |
| 15 | 踩坑#21-#24 归档 | ✅ |

### 历史修复（2026-08-10）

| # | 修复 | 状态 |
|---|------|------|
| 16 | Bundle ID → com.opensource.audiobook | ✅ |
| 17 | 设置页重构（分区+箭头+版本号） | ✅ |
| 18 | 书架搜索实时过滤 | ✅ |
| 19 | 换源已关联书源置顶不置灰 | ✅ |
| 20 | HTML 标签+实体清理 | ✅ |
| 21 | 书源格式兼容（extractArray + splitMergedChapters） | ✅ |
| 22 | 全链路日志框架 | ✅ |
| 23 | 章节缓存扩容 10000 | ✅ |

## 技术栈

| 项 | 值 |
|---|---|
| Bundle ID | com.opensource.audiobook |
| License | MIT |
| 版本 | 1.3.3 (versionCode 1000036) |
| 测试 | 716/716 |
| 编译 | BUILD SUCCESSFUL |
| 文件行数 | 全部达标（TTSManager 243, ReaderPage 791, BookshelfView 365, BookSourceEngine 244） |

## 架构

- **SSOT**: setPage(page) + setChapter(idx)
- **TTS**: FLUSH 模式（queueMode:1 broken）+ 段间间隙 70ms + 预加载下一页 chunk
- **TTS 预加载**: 当前页播到倒数第二 chunk 时预计算下一页 splitTextIntoChunks，翻页时直接 doSpeak
- **TTS 翻页顺序**: 先 speakPreloaded（TTS 异步启动）→ 再 setPage（UI 重渲染不阻塞 TTS）
- **分页**: PAGE_INDICATOR_HEIGHT=32 + linesPerPage -1 安全余量
- **缓存**: MAX_CHAPTERS=10000, EVICT_RATIO=0.5
- **阅读主体**: TTS 失败不阻塞阅读
