# 项目进度

> 最后更新: 2026-08-11
> 版本: 1.1.7
> 状态: **555 项测试全绿 · Bundle ID 改为 com.opensource.audiobook · SSOT 双统一入口 · TTS段间间隙优化 · 安全合规审查通过**

## 当前里程碑：稳定优化期

### 本轮修复（2026-08-11）

| # | 修复 | 状态 | 验证 |
|---|------|------|------|
| 1 | setChapter SSOT 统一入口 | ✅ | 555全绿 |
| 2 | TTS [p300] 移除 — 间隙 370ms→70ms | ✅ | 真机确认 |
| 3 | TTS 语音切换 fallback person=0 | ✅ | 真机确认 |
| 4 | TTS 失败不阻塞阅读 | ✅ | 架构原则 |
| 5 | AVSession 静音 AudioRenderer 音频焦点 | ✅ | 编译通过 |
| 6 | Bundle ID → com.opensource.audiobook | ✅ | 真机确认 |
| 7 | 设置页排版重构（分区+箭头控制） | ✅ | 真机确认 |
| 8 | 问题反馈入口 → atomgit Issues | ✅ | 真机确认 |
| 9 | 书架搜索返回键 → 返回书架 | ✅ | AppStorage通信 |
| 10 | 书源搜索按钮移除（onChange 实时过滤） | ✅ | 真机确认 |
| 11 | 搜索已有书保留阅读进度 | ✅ | 代码修复 |
| 12 | 搜索结果「已在书架」标签 | ✅ | 代码修复 |
| 13 | 搜索结果去重（本地+网络） | ✅ | 代码修复 |
| 14 | 缓存上限 100→10000，淘汰50% | ✅ | 555全绿 |
| 15 | 书源「连接检测」→「检测清除」 | ✅ | 代码修复 |
| 16 | 启动不自动检测书源 | ✅ | 代码修复 |
| 17 | HTML实体清理（&nbsp; 等） | ✅ | 代码修复 |
| 18 | 换源界面已关联书源置顶不置灰 | ✅ | 代码修复 |
| 19 | 换源后错误信息清除 | ✅ | 代码修复 |
| 20 | 安全合规审查 + fetchUrl URL校验 | ✅ | SECURITY-AUDIT.md |
| 21 | 语音切换UI移除（系统不支持） | ✅ | 代码修复 |

### SSOT 统一入口总结

| 状态 | 统一入口 | 派生状态自动同步 |
|------|---------|----------------|
| currentPage | setPage(page) | updatePageParas + applyHighlight |
| currentIdx | setChapter(idx) | savedPage=0 |

### TTS 架构（v3.1）

- VoiceSelector: person=0 默认，失败回退
- TTSChunker: 每段一个 chunk，无 [p300] 标签
- TTSManager: FLUSH 模式，段间间隙 ~70ms
- 预热排队 queueMode:1 已验证不可用

### 文件行数

| 文件 | 行数 | 限制 | 状态 |
|------|------|------|------|
| ReaderPage.ets | ~830 | 800 | ⚠️ 超标 |
| TTSManager.ets | ~248 | 250 | ✅ |
| AVSessionManager.ets | 246 | 250 | ✅ |
| BookSourceEngine.ets | 242 | 250 | ✅ |
| SelfTest.ets | 525 | — | ✅ |
| SettingsView.ets | ~131 | 380 | ✅ |
| MainPage.ets | ~100 | 120 | ✅ |
| ChapterListPage.ets | 97 | 200 | ✅ |
| TTSChunker.ets | 79 | 250 | ✅ |
| VoiceSelector.ets | ~79 | 250 | ✅ |
| BookshelfView.ets | ~400 | 380 | ⚠️ 超标 |
| SourceView.ets | ~300 | 380 | ✅ |
| SearchResultsList.ets | ~95 | 200 | ✅ |
| SwitchSourceManager.ets | ~105 | 250 | ✅ |

### 测试: 555/555 全绿

### 版本历史

| 版本 | 主要变更 |
|------|---------|
| 1.1.7 | HTML实体清理 + 换源置顶不置灰 + 换源错误清除 |
| 1.1.6 | 已关联书源全部可点击置顶 |
| 1.1.5 | 换源错误信息清除 |
| 1.1.4 | 搜索界面空结果提示 + 书源说明完善 |
| 1.1.3 | 搜索输入不清空 + 开源书源格式说明 |
| 1.1.2 | onSearchOverlayChanged 不清空 keyword |
| 1.1.1 | 启动不检测书源 |
| 1.1.0 | 搜索界面无条件进入 + 暂无结果提示 |
| 1.0.9 | doSearch 立即显示本地结果 |
| 1.0.8 | checkAllSources 串行 + 延迟启动 |
| 1.0.7 | searchOne 详细日志 |
| 1.0.6 | 书源说明去除版权敏感内容 |
| 1.0.5 | 弹窗回退 AlertDialog.show |
| 1.0.4 | onChange 日志 + 双向匹配 |
| 1.0.3 | currentIdx @State + 搜索保留进度 |
| 1.0.2 | Bundle ID + 设置页箭头 + 搜索标签 |
| 1.0.1 | 初始版本 |
