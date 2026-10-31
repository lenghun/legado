# 设计手册索引

> 怎么做（接口/数据流/算法）。模块级+接口级。渐进式，00-26连续编号 + DESIGN.md token规范。

## 文件列表

| 编号 | 文件 | 内容 |
|------|------|------|
| 00 | 00-系统总览.md | 全局架构 + 使用指南 |
| 01 | 01-架构设计.md | 分层架构 + 通信机制 + 状态管理 |
| 02 | 02-数据流.md | 7条数据流（搜索/导入/阅读/TTS/换源/后台/页码） |
| 03 | 03-状态机.md | 4套状态机（TTS/ReaderPage/搜索/睡眠定时） |
| 04 | 04-算法设计.md | 8个核心算法（分页/排序/解析/分块/LRU等） |
| 05 | 05-对抗审核.md | 设计与代码一致性审核 |
| 06 | 06-书架与搜索.md | BookshelfView + SearchSort + AlertDialogHelper |
| 07 | 07-阅读器.md | ReaderPage + ProgressBar + Pagination |
| 08 | 08-章节目录.md | ChapterListPage + ChapterListLoader |
| 09 | 09-书源管理.md | SourceView + BookSourceManager + SourceParser |
| 10 | 10-设置与自测.md | SettingsView + SelfTest + ohosTest |
| 11 | 11-语音听书引擎.md | TTSManager + TTSChunker + ReadingFlow |
| 12 | 12-书源引擎.md | BookSourceEngine + BridgeProtocol + bridge.html |
| 13 | 13-书架与位置管理.md | BookshelfManager + Storage |
| 14 | 14-缓存与预加载.md | ContentCache |
| 15 | 15-媒体会话与后台播放.md | AVSessionManager + AVSessionFlow |
| 16 | 16-本地书籍与TXT解析.md | LocalBookManager + TxtParser |
| 17 | 17-测试体系与对抗式验证.md | 741项测试 + 11个bug + 对抗方法论 |
| 18 | 18-统一日志框架.md | hilog统一封装 + LogExporter |
| 19 | 19-设计审计清单.md | 设计审计token + 风格规范检查表 |
| 20 | 20-UI设计规范.md | 全App统一UI设计规范（布局/配色/字体/交互） |
| 21 | 21-听书交互规则.md | 听书行为规则（暂停恢复、锁屏、翻页、失败处理） |
| 22 | 22-TTS播放状态机设计.md | wasInterrupted+isUserPaused状态机 |
| 23 | 23-TTS调用路径清单.md | 所有TTS调用路径+历史问题记录 |
| 24 | 24-内容标识驱动架构.md | 内容标识驱动（SSOT）架构说明 |
| 25 | 25-状态机驱动架构v2.md | 状态机驱动架构 v2 |
| 26 | 26-TTS引擎哑死自动重建设计.md |
| 27 | 27-字号调节设计-2026-10-26.md |
| 28 | 28-跨页后退数段-架构审核-2026-10-27.md | 跨页后退: 终案=退后台销毁重建TTS+删减1(stepBack)补丁(17号简报) | 阅读页Aa字号面板: A±步进16~32/持久化/重排保持当前段（已实现 2026-10-27） | startWatchdog: doSpeak后4秒无onStart→recreateEngine重读（每段1次） |
| — | DESIGN.md | Google DESIGN.md token 规范 |
