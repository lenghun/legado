# 测试用例清单

## 模块用例

### M-TTS: TTSManager (15 用例)

| ID | 用例 | 步骤 | 预期 | 状态 |
|----|------|------|------|------|
| M-TTS-01 | splitText 基本分段 | 短文本（3段，<8000字） | 每段加 [p300]，合并为1 chunk | ✅ SelfTest |
| M-TTS-02 | splitText 长文本分段 | 10000字文本 | 多 chunk，每 chunk ≤8000字 | ✅ SelfTest |
| M-TTS-03 | splitText 超长单段 | 单段 10000字 | hardSplit 按 8000 字切割 | ✅ SelfTest |
| M-TTS-04 | splitText 空文本 | "" | 返回空数组 | ✅ SelfTest |
| M-TTS-05 | speak 初始化 chunks | speak(text, 0) | chunks 被填充，currentChunkIndex=0，isPlaying=true | ✅ SelfTest |
| M-TTS-06 | speak 带 startChunk | speak(text, 3) | currentChunkIndex=3 | ✅ SelfTest |
| M-TTS-07 | pause 停止播放 | pause() | isPlaying=false，engine.stop()，chunks 保留 | ✅ SelfTest |
| M-TTS-08 | resume 续播 | pause() → resume() | 从 currentChunkIndex 续播，不从头开始 | ✅ SelfTest |
| M-TTS-09 | hasContent 判断 | speak() → true; clear() → false | 正确反映 chunks 状态 | ✅ SelfTest |
| M-TTS-10 | setSpeed 不推进 index | setSpeed() 时 isPlaying=true | currentChunkIndex 不变，重新 speakCurrentChunk | ✅ SelfTest |
| M-TTS-11 | setSpeed 空内容时不崩 | chunks=[] 时 setSpeed() | 不调用 speakCurrentChunk | ✅ SelfTest |
| M-TTS-12 | onComplete 去重 | 同一 reqId 的 onComplete 触发两次 | onChunkComplete 只执行一次 | ✅ SelfTest |
| M-TTS-13 | onChunkComplete 最后一段 | currentChunkIndex 到末尾 | isPlaying=false，触发 chapterCompleteCallback | ✅ SelfTest |
| M-TTS-14 | next/previous 跳转 | next() / previous() | index 正确增减，wasPlaying 时续播 | ✅ SelfTest |
| M-TTS-15 | getSpeed/setSpeed 持久化 | setSpeed(2.0) → 重新实例化 → getSpeed() | 返回 2.0（从 Storage 读取） | ✅ SelfTest |

### M-LOCAL: LocalBookManager (8 用例)

| ID | 用例 | 步骤 | 预期 | 状态 |
|----|------|------|------|------|
| M-LOCAL-01 | parseChapters 有标题 | "第一章 开始\n内容...\n第二章 继续\n内容..." | 2 章，名称="第一章 开始"/"第二章 继续" | ✅ SelfTest |
| M-LOCAL-02 | parseChapters 无标题 | 纯文本无"第X章" | 按 3000 字分段，名称="第N节" | ✅ SelfTest |
| M-LOCAL-03 | parseChapters 序章 | "简介内容...\n第一章 开始" | 序章 + 第一章 | ✅ SelfTest |
| M-LOCAL-04 | parseChapters 空文本 | "" | 返回空数组 | ✅ SelfTest |
| M-LOCAL-05 | importBook 存取 | importBook("书名", content) → getChapterList() → getChapterContent() | 章节列表和内容正确 | ✅ SelfTest |
| M-LOCAL-06 | hasBook 判断 | importBook → hasBook=true; removeBook → hasBook=false | 正确反映存在状态 | ✅ SelfTest |
| M-LOCAL-07 | removeBook 清理 | removeBook(key) | 文件删除，hasBook=false | ✅ SelfTest |
| M-LOCAL-08 | getChapterContent 越界 | getChapterContent(key, 999) | 返回空字符串，不崩 | ✅ SelfTest |

### M-SHELF: BookshelfManager (12 用例)

| ID | 用例 | 步骤 | 预期 | 状态 |
|----|------|------|------|------|
| M-SHELF-01 | addBook 新书 | addBook("书名","作者","src","url","") | bookKey 正确，sourceUrls.length=1 | ✅ SelfTest |
| M-SHELF-02 | addBook 多源合并 | 同书不同源 addBook 两次 | sourceUrls.length=2，bookUrls 记录两个 | ✅ SelfTest |
| M-SHELF-03 | switchSource | switchSource(key, src2) | activeSourceUrl 更新，位置重置 | ✅ SelfTest |
| M-SHELF-04 | getBookUrl | getBookUrl(key, src1) | 返回对应 bookUrl | ✅ SelfTest |
| M-SHELF-05 | updatePosition | updatePosition(key, 5, "第五章", 3) | lastChapterIndex/Name/Chunk 更新 | ✅ SelfTest |
| M-SHELF-06 | updatePage/getPage | updatePage(key, 3) → getPage(key) | 返回 3 | ✅ SelfTest |
| M-SHELF-07 | removeSourceFromBooks | 删除书源 → 检查书籍 | 书籍中移除该源，无源书自动删除 | ✅ SelfTest |
| M-SHELF-08 | removeBook | removeBook(key) | getItem 返回 null | ✅ SelfTest |
| M-SHELF-09 | makeBookKey | makeBookKey("书名","作者") | "书名\|作者" 小写 | ✅ SelfTest |
| M-SHELF-10 | 本地书 addBook | addBook("名","本地导入","local","local_key","") | sourceUrls 含 "local" | ✅ SelfTest |
| M-SHELF-11 | getActiveSourceUrl | 设置后获取 | 返回 activeSourceUrl | ✅ SelfTest |
| M-SHELF-12 | getBookshelf | 添加多本后获取 | 返回所有书籍 | ✅ SelfTest |

### M-SRC: BookSourceManager (10 用例)

| ID | 用例 | 步骤 | 预期 | 状态 |
|----|------|------|------|------|
| M-SRC-01 | parseSourceCode Legado JSON | 标准 Legado JSON | 正确解析 name/url/rules | ✅ SelfTest |
| M-SRC-02 | parseSourceCode Tauri JS | Tauri JS 格式 | 从注释解析 name/url | ✅ SelfTest |
| M-SRC-03 | addSource 去重 | 同源 addSource 两次 | 只保留 1 条 | ✅ SelfTest |
| M-SRC-04 | toggleSource | toggleSource(url) | enabled 翻转 | ✅ SelfTest |
| M-SRC-05 | removeSource | removeSource(url) | getSource 返回 null | ✅ SelfTest |
| M-SRC-06 | getSourceCode | getSourceCode(url) | 返回 source.code | ✅ SelfTest |
| M-SRC-07 | getSources (仅可用) | 设置 enabled=false | getSources 不含禁用源 | ✅ SelfTest |
| M-SRC-08 | getAllSources (含禁用) | 设置 enabled=false | getAllSources 包含禁用源 | ✅ SelfTest |
| M-SRC-09 | getEnabledCount | 混合启用禁用 | 返回启用数 | ✅ SelfTest |
| M-SRC-10 | importFromUrl | 从 URL 导入 | 返回导入的源数组 | ❌ 需网络 |

### M-CACHE: ContentCache (6 用例)

| ID | 用例 | 步骤 | 预期 | 状态 |
|----|------|------|------|------|
| M-CACHE-01 | put+getChapterContent | put → get | 返回存入内容 | ✅ SelfTest |
| M-CACHE-02 | getChapterContent 未命中 | get 不存在的 key | 返回 null | ✅ SelfTest |
| M-CACHE-03 | put+getChapterList | put → get | 返回存入列表 | ✅ SelfTest |
| M-CACHE-04 | LRU 淘汰 | 存 105 条 → 检查第 0 条 | 第 0 条被淘汰 (null) | ✅ SelfTest |
| M-CACHE-05 | clearAll | clearAll → getCacheSize | 返回 0 | ✅ SelfTest |
| M-CACHE-06 | getCacheSize | 存 N 条 → getCacheSize | 返回 N | ✅ SelfTest |

### M-READER: ReaderPage (12 用例)

| ID | 用例 | 步骤 | 预期 | 状态 |
|----|------|------|------|------|
| M-READER-01 | loadContent 远程 | sourceCode != "local" | 从 ContentCache/Engine 加载 | ❌ 需设备 |
| M-READER-02 | loadContent 本地 | sourceCode == "local" | 从 LocalBookManager 加载 | ❌ 需设备 |
| M-READER-03 | buildPages 分页 | 250 字段落 | 正确分页，totalPages 正确 | ❌ 需设备 |
| M-READER-04 | flipLeft/flipRight | 翻页到末尾 → 下一章 | 正确切换章节 | ❌ 需设备 |
| M-READER-05 | togglePlay 播放 | 点听书 → isPlaying=true | 按钮→暂停 | ❌ 需设备 |
| M-READER-06 | togglePlay 暂停 | 点暂停 → isPlaying=false | 按钮→听书 | ❌ 需设备 |
| M-READER-07 | togglePlay 恢复续播 | 暂停 → 点听书 | resume() 续播，不从头 | ❌ 需设备 |
| M-READER-08 | cycleSpeed 不变听书 | 播放中点速度 | 按钮保持暂停，速度切换 | ❌ 需设备 |
| M-READER-09 | 位置保存恢复 | 翻页→退出→重进 | lastPageIndex 恢复 | ❌ 需设备 |
| M-READER-10 | loadContent 清空旧 chunks | 切换章节 | tts.clear() 被调用 | ❌ 需设备 |
| M-READER-11 | preloadAdjacent 本地书跳过 | sourceCode=="local" | preloadAdjacent 直接 return | ❌ 需设备 |
| M-READER-12 | handleChapterComplete 末章 | 最后一章播完 | statusMsg="本书已读完" | ❌ 需设备 |

### M-SHELFVIEW: BookshelfView (8 用例)

| ID | 用例 | 步骤 | 预期 | 状态 |
|----|------|------|------|------|
| M-SHELFVIEW-01 | 搜索本地书架 | 输入关键词 | 过滤书架书籍 | ❌ 需设备 |
| M-SHELFVIEW-02 | 搜索远程 | 输入关键词 | 多源搜索结果去重 | ❌ 需设备 |
| M-SHELFVIEW-03 | 打开搜索结果 | 点击搜索结果 | 加入书架→跳转章节列表 | ❌ 需设备 |
| M-SHELFVIEW-04 | 打开书架书籍 | 点击书架项 | 跳转章节列表(带位置) | ❌ 需设备 |
| M-SHELFVIEW-05 | 长按删除 | 长按书架项 | 弹窗确认→移出书架 | ❌ 需设备 |
| M-SHELFVIEW-06 | 导入本地 TXT | ⋮→导入本地→选文件 | FilePicker→解析→加入书架 | ❌ 需设备 |
| M-SHELFVIEW-07 | 本地书打开 | 点击本地书 | sourceCode="local"→ChapterListPage | ❌ 需设备 |
| M-SHELFVIEW-08 | 空书架状态 | 无书籍 | 显示"暂无书籍" | ❌ 需设备 |

### M-SRCVIEW: SourceView (8 用例)

| ID | 用例 | 步骤 | 预期 | 状态 |
|----|------|------|------|------|
| M-SRCVIEW-01 | 搜索过滤 | 输入关键词 | 过滤书源列表 | ❌ 需设备 |
| M-SRCVIEW-02 | 网络导入 | ⋮→网络导入→输入URL | 导入书源→检测可用性 | ❌ 需设备 |
| M-SRCVIEW-03 | 二维码导入 | ⋮→二维码导入 | ScanKit 扫码→URL→导入 | ❌ 需设备 |
| M-SRCVIEW-04 | 开关书源 | 切换 Toggle | enabled 翻转 | ❌ 需设备 |
| M-SRCVIEW-05 | 长按删除 | 长按书源 | 弹窗→删除+级联清理 | ❌ 需设备 |
| M-SRCVIEW-06 | 批量编辑 | ⋮→批量编辑→全选→删除 | 批量删除 | ❌ 需设备 |
| M-SRCVIEW-07 | 连接检测 | ⋮→连接检测 | 检测所有书源可用性 | ❌ 需设备 |
| M-SRCVIEW-08 | 空书源状态 | 无书源 | 显示"暂无书源" | ❌ 需设备 |

---

## 集成用例（主流程端到端）

| ID | 流程 | 步骤 | 关键验证点 | 状态 |
|----|------|------|-----------|------|
| I-01 | 搜索→阅读→TTS全流程 | 搜索小说→点击结果→章节列表→打开章节→点听书→暂停→恢复→翻页 | 播放/暂停/恢复正常，翻页不触发控件 | ❌ 需设备 |
| I-02 | 位置记忆 | 阅读到第3章第2页→退出→重新打开 | 恢复到第3章第2页 | ❌ 需设备 |
| I-03 | 速度切换 | 播放中→点速度(1x→2x→3x→1x) | 按钮保持暂停，声音变速，不从听书变回 | ❌ 需设备 |
| I-04 | 换源 | 阅读→换源→选择新源→内容加载 | 章节列表更新，内容正确 | ❌ 需设备 |
| I-05 | 本地TXT导入 | 书架⋮→导入本地→选TXT→解析→阅读→TTS | 章节正确解析，TTS可朗读 | ❌ 需设备 |
| I-06 | 书源导入→搜索 | 书源⋮→网络导入→搜索小说 | 书源可用，搜索有结果 | ❌ 需设备 |
| I-07 | 后台播放 | 播放中→切后台→锁屏 | 后台继续播放，锁屏可控制 | ❌ 需设备 |
| I-08 | 多源搜索去重 | 搜索同一小说 | 不同源结果合并，不重复 | ❌ 需设备 |
| I-09 | 睡眠定时 | 播放中→定时30min→等待 | 到时停止播放 | ❌ 需设备 |
| I-10 | 自动连读 | 播放完一章 | 自动加载下一章继续播放 | ❌ 需设备 |

---

## 回归测试（已修复的 bug）

| ID | Bug 描述 | 回归测试 | 状态 |
|----|---------|----------|------|
| R-01 | 速度切换后按钮变回听书 | setSpeed 时 isPlaying 保持 true | ✅ SelfTest |
| R-02 | onComplete 重复触发推进 index | 同 reqId onComplete 只处理一次 | ✅ SelfTest |
| R-03 | 暂停后恢复从头开始 | resume() 而非 speak(0) | ✅ SelfTest |
| R-04 | engine.stop 后立即 speak 被忽略 | 200ms 延迟 | ❌ 需设备 |
| R-05 | 文字溢出页码 | CHARS_PER_PAGE=250 + clip(true) | ❌ 需设备 |
| R-06 | 第一页标题导致分页不一致 | 标题合并到正文 | ❌ 需设备 |
| R-07 | 非首页文字被截断 | 统一 top padding | ❌ 需设备 |
| R-08 | MainPage 状态栏重叠 | 动态 statusBarInset | ❌ 需设备 |
| R-09 | 底栏不贴屏幕底部 | setWindowLayoutFullScreen | ❌ 需设备 |
| R-10 | 本地书章节内容为空 | LocalBookManager 正确存取 | ✅ SelfTest |
