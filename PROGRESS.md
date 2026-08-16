# 项目进度

> 最后更新: 2026-08-16
> 版本: 1.3.2
> 状态: **真机安装成功 · 准备重新审核上架 · 规则体系重构（诚实纪律强制式门控） · M01+M02验证通过 · Bundle ID: com.opensource.audiobook**

## 当前里程碑：发布准备期（v1.3.2 重新审核上架）

### 本轮完成（2026-08-16 第二轮 — 真机安装+规则收敛）

| # | 修复 | 状态 |
|---|------|------|
| 24 | v1.3.2 编译安装到模拟器和真机，应用正常运行 | ✅ |
| 25 | 规则体系重构 — 全局 AGENTS.md 第8节诚实纪律强制式门控（从禁止式改为强制式，100轮对抗测试收敛） | ✅ |
| 26 | memory 更新 — 委托铁律+诚实纪律+输出前5问+三步错误分析 | ✅ |
| 27 | 对抗测试100轮收敛，生成强制式 checklist | ✅ |
| 28 | PowerShell 编译规则确认（bash 下签名 parseAlgParameters 失败，PowerShell 正常） | ✅ |
| 29 | M02 阅读翻页验证 — 3项通过（进入ReaderPage零等待、自动换源逻辑、错误覆盖层） | ✅ |
| 30 | 审核意见核对中 | 🔄 进行中 |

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
| 版本 | 1.3.2 (versionCode 1000035) |
| 测试 | 555/555 |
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
