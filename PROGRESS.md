# 项目进度

> 最后更新: 2026-08-11
> 版本: 1.2.4
> 状态: **555 项测试用例 · Bundle ID: com.opensource.audiobook · SSOT 双统一入口 · TTS段间间隙70ms · 书源格式兼容**

## 当前里程碑：稳定优化期

### 本轮修复（2026-08-11）

| # | 修复 | 状态 |
|---|------|------|
| 1 | Bundle ID → com.opensource.audiobook | ✅ |
| 2 | 设置页排版重构（分区+箭头+版本号+0.01） | ✅ |
| 3 | 书架搜索实时过滤 + 搜索界面无条件进入 | ✅ |
| 4 | 搜索结果去重 + 已在书架标签 | ✅ |
| 5 | 搜索已有书保留阅读进度 | ✅ |
| 6 | 换源界面已关联书源置顶不置灰 | ✅ |
| 7 | 换源后错误信息清除 | ✅ |
| 8 | HTML标签清理（<br>/<p>/&nbsp;/(第X/Y页)） | ✅ |
| 9 | 书源格式兼容（extractArray + splitMergedChapters） | ✅ |
| 10 | 启动不自动检测书源 | ✅ |
| 11 | currentIdx @State 修复底部栏不刷新 | ✅ |
| 12 | 章节缓存扩容 100→10000，淘汰50% | ✅ |
| 13 | 书源说明去版权敏感 | ✅ |
| 14 | 语音切换UI移除（系统不支持） | ✅ |
| 15 | TTS [p300] 移除 — 间隙 370ms→70ms | ✅ |
| 16 | 安全合规审查 + fetchUrl URL校验 | ✅ |
| 17 | checkAllSources 串行避免WebView阻塞 | ✅ |
| 18 | AlertDialogHelper 回退 AlertDialog.show | ✅ |
| 19 | 调试日志清理（24行临时日志） | ✅ |
| 20 | 踩坑笔记 #21-#24 更新 | ✅ |

### SSOT 统一入口

| 状态 | 统一入口 | 派生状态自动同步 |
|------|---------|----------------|
| currentPage | setPage(page) | updatePageParas + applyHighlight |
| currentIdx | setChapter(idx) | savedPage=0 |

### TTS 架构（v3.1）

- VoiceSelector: person=0 默认，失败回退
- TTSChunker: 每段一个 chunk，无 [p300] 标签
- TTSManager: FLUSH 模式，段间间隙 ~70ms
- 预热排队 queueMode:1 已验证不可用

### 书源格式兼容

| 格式 | 处理函数 | 状态 |
|------|---------|------|
| 直接数组 | extractArray | ✅ |
| 对象含数组 | extractArray | ✅ |
| JSON字符串 | extractArray | ✅ |
| 合并格式拆分 | splitMergedChapters | ✅ |
| HTML标签清理 | loadContent | ✅ |

### 文件行数

| 文件 | 行数 | 限制 | 状态 |
|------|------|------|------|
| ReaderPage.ets | ~837 | 800 | ⚠️ 减行中 |
| BookshelfView.ets | ~406 | 380 | ⚠️ 减行中 |
| BookSourceEngine.ets | ~312 | 250 | ⚠️ 减行中 |
| TTSManager.ets | 248 | 250 | ✅ |
| SettingsView.ets | 133 | 380 | ✅ |
| MainPage.ets | 103 | 120 | ✅ |

### 测试: 555 用例 + C31新增11个 = 566

### 待解决

1. **章节内容为空**（biquges123.com 书源，splitMergedChapters 拆分后 URL 可能异常）
2. **ohosTest clean 后需 DevEco 重新编译**
3. **ReaderPage/BookshelfView/BookSourceEngine 减行**（OpenCode 进行中）
4. **AVSession 音频焦点未真机验证**
5. **Bug2 翻页打断听书未真机验证**
