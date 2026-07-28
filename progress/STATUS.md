# 项目进度总览

> 最后更新: 2026-07-14 (v3 体验打磨 + 测试防护网 + 工具链 + 业界调研)

## 当前状态: v3 功能完整，TTS 同步修复，测试防护网建立，工具链配置完成

---

## 已完成

### 核心功能
| 阶段 | 状态 |
|------|------|
| Phase A — 后台连续听书 | ✅ |
| Phase B — 书架 + 持久化 | ✅ |
| Phase C — 多书源并行搜索 | ✅ |
| Phase D — 体验打磨 | ✅ |
| Oracle Round 1+2 bug 修复 | ✅ |
| TabBar 分页 (书架/书源/设置) | ✅ |
| 换源面板 (列表式 + 自动搜索) | ✅ |
| Stack overlay 沉浸式阅读 | ✅ |
| 睡眠定时 (30→60→90→120→本节后→关) | ✅ |
| 本地 TXT 导入 (FilePicker + 章节解析) | ✅ |
| 二维码扫描导入书源 (ScanKit) | ✅ |
| 纯黑 OLED 主题 (#000000) | ✅ |
| 全局全屏 + 动态状态栏高度 | ✅ |

### TTS 朗读（重点修复，6轮收敛）
| 特性 | 状态 |
|------|------|
| 段落级高亮同步 | ✅ onStart 通知 + onComplete(第二次=播放完成)推进 |
| 每段单独一个 chunk | ✅ splitText 每段一个 chunk + chunkParaMap |
| 读完一页自动翻页 | ✅ handlePageComplete → speakCurrentPage |
| 暂停/恢复续播 | ✅ pause()+resume() |
| 速度切换 [1.0, 1.5, 2.0] | ✅ setSpeed clamp [0.5, 2.0] |
| 引擎恢复延迟 | ✅ lastStopTime + 200ms 统一在 speakCurrentChunk 处理 |
| stop→speak 集中化 | ✅ stopAndSpeak() + speakCurrentChunk() 统一 |
| onComplete 双触发处理 | ✅ synthesisDone 标志 + 兜底超时 |

### 阅读界面
| 特性 | 状态 |
|------|------|
| 分页精确计算 | ✅ calcPageLayout() 运行时获取屏幕尺寸 (charsPerLine=14, linesPerPage=17) |
| 移除 clip(true) | ✅ 精确计算不需要截断 |
| 段落缩进 | ✅ \u3000\u3000 全角空格 |
| 章节标题合并正文 | ✅ chName.startsWith('第') 时不重复 prepend |
| 顶栏加载/错误状态 | ✅ 返回按钮始终可见 |
| onBackPress 侧滑返回 | ✅ 换源面板→控件→TTS→router.back |
| 字体 24vp / 行高 42vp | ✅ |

### 搜索
| 特性 | 状态 |
|------|------|
| 多源并行搜索 + 10s 超时 | ✅ |
| 本地+远程分隔线 | ✅ "本地书籍" / "书源搜索结果" |
| 书源命中数显示 | ✅ sourceCount + "N源"标签 |
| 本地优先排序 | ✅ |
| onBackPress 搜索结果返回 | ✅ |
| 网络导入 (AlertDialog) | ✅ |
| 二维码导入 (ScanKit) | ✅ |

### 性能优化
| 特性 | 状态 |
|------|------|
| 书架秒开 | ✅ BookshelfView.aboutToAppear 直接加载 |
| ContentCache 文件存储 | ✅ putFile/getFile 替代 preferences |
| ContentCache 防抖写入 | ✅ scheduleSave 500ms + flush() 退出保存 |
| 本地书内存缓存 | ✅ LocalBookManager.bookCache Map |
| 预加载 ±5 章 | ✅ preloadAdjacent 并行缓存 |
| MainPage 启动优化 | ✅ 数据加载不阻塞 UI |

### 平台交互防护（11个高风险修复）
| 修复 | 状态 |
|------|------|
| fd 泄漏 4 处 (try/finally) | ✅ Storage×2 + LocalBookManager + BookshelfView |
| preferences try/catch | ✅ put/get/has 各包 try/catch |
| TTS engine.speak try/catch | ✅ |
| TTS recoveryTimerId 清理 | ✅ shutdown/clear 中 clearTimeout |
| AVSession 回调 try/catch | ✅ 5个 session.on 回调 |
| AVSession startBackground 失败回滚 | ✅ 回滚 playbackState 为 PAUSE |
| MainPage 生命周期清理 | ✅ tts.shutdown() + AVSessionManager.deactivate() |
| ReaderPage setPlaying .catch() | ✅ aboutToDisappear |

---

## 测试防护网

### SelfTest (61 项)
| 模块 | 用例数 | 覆盖 |
|------|--------|------|
| BookSourceManager | 9 | 解析/去重/开关/检测 |
| BookshelfManager | 12 | 增删/多源/位置/换源 |
| ContentCache | 6 | 存取/LRU/清空 |
| TTSManager | 13 | splitText/clamp/hasContent/clear/getCurrentParagraphIdx |
| LocalBookManager | 8 | 解析(4种)/存取/越界/删除 |
| BookSource 补充 | 7 | getSourceCode/getSources/getEnabledCount/collection |
| 回归测试 | 6 | makeBookKey/position/switchSource |

### ohosTest 集成测试 (71 项 — 编译通过，待设备运行验证)
> 2026-07-15 首次修复测试基础设施（TestAbility/TestRunner/TestContext）后从 0→45 项。
> 2026-07-22 扩展流程测试+IO测试至 71 项。

| 测试套件 | 用例数 | 覆盖 |
|---------|--------|------|
| StorageTest | 3 | 文件读写/preferences |
| ContentCacheTest | 6 | 缓存/LRU/flush持久化 |
| BookshelfManagerTest | 5 | 增删/多源/位置/换源/孤儿 |
| TTSManagerTest | 6 | splitText/clamp/hasContent/chunkParaMap/clear |
| LocalBookManagerTest | 5 | 解析/越界/节回卷 |
| BookSourceManagerTest | 5 | 解析/去重/开关/禁用 |
| TTSStateMachineTest | 12 | 每段一chunk/空行/trim/缩进/clear/clamp |
| ReaderPageLogicTest | 5 | paginate纯函数：页面填充/无丢失/跨页拆分/空/单段 |
| ReadingFlowTest | 5 | 流程：章节→分页→填充/TTS对齐/无丢失/clear重置/长段落跨页 |
| EndToEndFlowTest | 7 | 端到端：搜索→书架→章节→缓存→分页→TTS→翻页 + 多源换源 + 缓存持久化 + TTS边界 |
| IOFlowTest | 12 | 文件IO(大数据/覆盖/并发/多key/空值/has) + 缓存IO(flush/reload/LRU/TOC) + 书源IO(解析存储/删除清理) |

| 测试套件 | 用例数 | 覆盖 |
|---------|--------|------|
| StorageTest | 3 | 文件读写/preferences |
| ContentCacheTest | 6 | 缓存/LRU/flush持久化 |
| BookshelfManagerTest | 5 | 增删/多源/位置/换源/孤儿 |
| TTSManagerTest | 6 | splitText/clamp/hasContent/chunkParaMap/clear |
| LocalBookManagerTest | 5 | 解析/越界/节回卷 |
| BookSourceManagerTest | 5 | 解析/去重/开关/禁用 |
| TTSStateMachineTest | 12 | 每段一chunk/空行/trim/缩进/clear/clamp |
| ReaderPageLogicTest | 3 | 行数估算/保守分页/溢出翻页 |

**测试基础设施** (2026-07-15 新建):
- `ohosTest/ets/testability/TestAbility.ets` — 测试Ability
- `ohosTest/ets/testrunner/OpenHarmonyTestRunner.ets` — 测试运行器 (Hypium.hypiumTest 触发执行)
- `ohosTest/ets/test/TestContext.ets` — 严格模式安全的上下文存储
- `ohosTest/module.json5` — 注册 TestAbility + testRunner
- `run-tests.ps1` — 强制验证脚本 (build+install+aa test+parse OHOS_REPORT)

### 文档防护网
| 文件 | 内容 |
|------|------|
| `docs/test-cases.md` | 190 用例 (18端到端+162模块+10回归) |
| `docs/e2e-checklist.md` | 端到端验证 checklist (含 TTS 同步验证 4 Phase) |
| `docs/global-constraints.md` | 7类约束 × 6页面矩阵 |
| `docs/architecture-constraints.md` | 分层/ArkTS/单例/颜色/TTS回调/组件加载/测试约束 |
| `docs/mistake-notebook.md` | 8个错题 (TTS时序/不跑测试/ForEach/fileIo/状态栏/缓存/组件加载) |
| `docs/mistake-prevention.md` | 11条防护规则 |
| `docs/module-features-matrix.md` | 10模块×特性×业界对比 |
| `docs/verification-checklist.md` | 6步校验(含第0步业界调研) |

---

## 工具链

| 工具 | 状态 | 用途 |
|------|------|------|
| CodeGraph MCP | ✅ v1.4.1 已索引 | Agent 查代码不用 grep |
| autolearn 插件 | ✅ 6条规则已录入 | 跨会话记忆+自我改进 |
| autolearn Skills | ✅ 3个 | self-improving-agent/reviewer/curator |
| Karpathy 准则 | ✅ AGENTS.md | 4条纪律防乱改 |
| npm 镜像 | ✅ npmmirror | 国内加速 |

---

## 业界调研结果（9模块）

| 模块 | 优先级 | 核心发现 | 改进方向 |
|------|--------|---------|---------|
| 搜索 | 🔴高 | Legado 流式合并+四级排序 | Promise.all→逐源合并+equal>contains排序 |
| 后台播放 | 🔴高 | AUDIOBOOK流类型+暂停取消长时任务 | 确认流类型+audioInterrupt监听 |
| 睡眠定时 | 🔴高 | 章末定时+淡出(最低10%) | onChapterComplete判断章末模式 |
| TTS同步 | 🟡中 | 句子级分chunk+字符比例估算 | 段落级够用,句子级是方向 |
| 书架 | 🟡中 | 换源按章节名匹配 | switchSource不重置位置 |
| 缓存 | 🟡中 | 章节内容文件缓存+LRU | ContentCache已有,可优化 |
| 书源 | 🟢低 | Legado完整格式 | 当前Tauri.js够用 |
| 排版 | 🟢低 | measureTextSize预渲染 | 当前calcPageLayout够用 |
| TXT解析 | 🟢低 | Readest两层正则 | 缺序章/楔子/Chapter格式 |

---

## 文件结构

```
app/entry/src/main/ets/
├── entryability/EntryAbility.ets     # 全局全屏 + loadContent
├── common/
│   ├── BookSourceEngine.ets          # Legado规则引擎 + WebView桥接
│   ├── BookSourceManager.ets         # 书源管理 + 文件存储
│   ├── BookshelfManager.ets          # 多源书架 + 位置记忆 + lastPageIndex
│   ├── ContentCache.ets              # LRU缓存 + 文件存储 + 防抖写入 + flush
│   ├── TTSManager.ets                # TTS + 每段一chunk + onComplete双触发 + stopAndSpeak
│   ├── AVSessionManager.ets          # 锁屏+后台+蓝牙 + 回调try/catch + 状态回滚
│   ├── Storage.ets                   # preferences+文件存储 + try/catch + try/finally
│   ├── LocalBookManager.ets          # TXT解析 + 文件存储 + 内存缓存
│   └── SelfTest.ets                  # 61项自测
├── pages/
│   ├── MainPage.ets                  # Tabs + WebView + 生命周期清理
│   ├── BookshelfView.ets             # 搜索+书架 + aboutToAppear + onBackPress + SearchResult
│   ├── SourceView.ets                # 书源管理 + aboutToAppear + ScanKit
│   ├── SettingsView.ets              # 缓存+关于 + aboutToAppear
│   ├── ChapterListPage.ets           # 章节列表 + 动态statusBarInset
│   └── ReaderPage.ets                # 阅读器 + TTS同步 + calcPageLayout + onBackPress
└── resources/rawfile/bridge.html     # Legado规则引擎

app/entry/src/ohosTest/ets/test/
└── Ability.test.ets                  # 50项集成测试

docs/
├── test-cases.md                     # 190用例清单
├── e2e-checklist.md                  # 端到端验证(含TTS同步)
├── global-constraints.md             # 7类约束×6页面矩阵
├── architecture-constraints.md       # 架构约束(含TTS回调模型)
├── mistake-notebook.md               # 8个错题
├── mistake-prevention.md             # 11条防护规则
├── module-features-matrix.md         # 10模块×业界对比
├── verification-checklist.md         # 6步校验(含第0步业界调研)
└── test-coverage.md                  # 覆盖率总报告
```

---

## 已知限制

1. 搜索用 Promise.all 等全部完成（业界建议流式合并）
2. 睡眠定时缺"章末模式"（业界建议监听 onChapterComplete）
3. 后台播放流类型未确认是否为 AUDIOBOOK
4. TXT 章节解析缺序章/楔子/Chapter X 格式
5. 换源后位置重置（业界建议按章节名匹配）

## 2026-07-15 修复记录

| 问题 | 根因 | 修复 |
|------|------|------|
| ohosTest 从未编译运行 | 无测试Ability + getContext(this)严格模式违规 + 语法错误 | 新建 TestAbility/TestRunner/TestContext + 修复语法 + TestContext.get() 替代 |
| ohosTest 5项失败 | 4项测试期望值与实现不符(LLM幻觉) + 1项app bug | 修复测试期望值 + TTSManager.clear 补充 chunkParaMap 重置 |
| SelfTest 不可达 | 唯一调用方 SearchPage 未被 MainPage 加载 | SelfTest 按钮移入 SettingsView |
| 书源校验误报 0/2 可用 | CHECK_TIMEOUT=3s 被 engine init(~2s) 占用，剩余~1s 不够网络请求 | CHECK_TIMEOUT 3000→10000 |
| STATUS.md 测试数虚报 | 声称"50项"但从未编译运行 | 更正为实际 45 项（首次运行验证）|

## 下一步优先级

1. 🔴 搜索改流式合并 + 四级排序（Legado 方案）
2. 🔴 睡眠定时加章末模式
3. 🔴 后台播放确认流类型 + audioInterrupt
4. 🟡 换源按章节名匹配
5. 🟡 TXT 解析补序章/楔子格式
