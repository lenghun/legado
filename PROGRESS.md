# 项目进度

> 最后更新: 2026-08-12
> 版本: 1.2.8
> 状态: **MIT 开源 · 555 测试 · Bundle ID: com.opensource.audiobook · TTS 预加载跨页无缝 · 页面底部溢出修复**

## 当前里程碑：稳定优化期

### 本轮修复（2026-08-12）

| # | 修复 | 状态 |
|---|------|------|
| 1 | TTS 预加载下一页 chunk（方案C） | ✅ 踩坑#25 |
| 2 | 调换 speakPreloaded/setPage 顺序（TTS 先于 UI 重渲染） | ✅ |
| 3 | 页面底部文字溢出（PAGE_INDICATOR_HEIGHT 估算修正 + 安全余量） | ✅ 踩坑#26 |
| 4 | MIT License 添加 | ✅ |

### 历史修复（2026-08-11）

| # | 修复 | 状态 |
|---|------|------|
| 5 | 全部文件减行达标（ReaderPage 791, BookshelfView 365, BookSourceEngine 244） | ✅ |
| 6 | splitMergedChapters 相对路径 URL 补全 | ✅ |
| 7 | 调试日志清理 24 行 | ✅ |
| 8 | 踩坑#21-#24 归档 | ✅ |

### 历史修复（2026-08-10）

| # | 修复 | 状态 |
|---|------|------|
| 9 | Bundle ID → com.opensource.audiobook | ✅ |
| 10 | 设置页重构（分区+箭头+版本号） | ✅ |
| 11 | 书架搜索实时过滤 | ✅ |
| 12 | 换源已关联书源置顶不置灰 | ✅ |
| 13 | HTML 标签+实体清理 | ✅ |
| 14 | 书源格式兼容（extractArray + splitMergedChapters） | ✅ |
| 15 | 全链路日志框架 | ✅ |
| 16 | 章节缓存扩容 10000 | ✅ |

## 技术栈

| 项 | 值 |
|---|---|
| Bundle ID | com.opensource.audiobook |
| License | MIT |
| 版本 | 1.2.8 (versionCode 1000031) |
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
