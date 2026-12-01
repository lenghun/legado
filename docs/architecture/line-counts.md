# 行数表（line-counts）

> **本文件是「每个 .ets 多少行、上限多少」的唯一写入口。**
> **表格区由脚本生成，禁止手工维护**：手工改行数 = 违规（校验器 `scripts/doc-consistency-check.py` 的 `[1/3]` 段会把「文档值 ≠ 实测值」判为错误并中断提交）。
> 上限口径的唯一出处是 `dependencies.md` §5；本文件只负责「实测值 + 是否超限」。
> 行数口径：`wc -l`（只数换行符），与校验器 `wc_lines()` 同源。

---

## 1. 分级上限（摘要，权威见 `dependencies.md` §5）

| 类别 | 上限 | 判定方式 |
|------|-----:|----------|
| 编排层（`common/*Manager.ets`、`*Engine.ets`） | 600 | 异步状态/回调集中处 |
| 其余代码文件（Helper/Parser/Types/Logger/ability） | 450 | 默认 |
| 纯函数 Flow（`common/*Flow.ets`） | 250 | 纯函数 |
| UI 页面（`pages/*.ets`） | 800 | 页面 |
| UI 子组件（`pages/components/*.ets`） | 300 | 子组件 |
| 任意文件 | **>800 必须拆分** | 硬红线，无豁免 |

---

## 2. 表格区（`<!-- BEGIN:LINE-TABLE -->` 与 `<!-- END:LINE-TABLE -->` 之间由脚本重写）

<!-- BEGIN:LINE-TABLE -->
| 文件 | 职责 | 上限 | 实际 |
|------|------|-----:|-----:|
| `pages/MainPage.ets` | 入口页：3 Tab 容器 + 隐藏 WebView 宿主 + 启动时序 | 800 | 102 ✅ |
| `pages/ReaderPage.ets` | 阅读页：渲染/手势/组件装配 + 宿主适配 | 800 | 521 ✅ |
| `common/ReaderContentController.ets` | 章节加载/换源编排（ReaderContentHost 注入） | 450 | 300 ✅ |
| `pages/BookshelfView.ets` | 书架页：书架 + 搜索 + 本地导入入口 | 800 | 360 ✅ |
| `pages/SourceView.ets` | 书源页：导入 + 校验 + 启停开关（操作区等宽按钮） | 800 | 278 ✅ |
| `pages/SettingsView.ets` | 设置页：缓存 + 自测 + 测试书 | 800 | 169 ✅ |
| `pages/ChapterListPage.ets` | 目录页：薄查看器（router.back + onPageShow） | 800 | 107 ✅ |
| `pages/BookshelfActions.ets` | 书架动作纯函数（pickLocalFile / doSearch） | 800 | 291 ✅ |
| `pages/SourceActions.ets` | 书源动作纯函数（doNetworkImport / scanQRCode） | 800 | 141 ✅ |
| `pages/components/ReaderControls.ets` | 阅读页控制栏（含字号 A± 内联实现） | 300 | 105 ✅ |
| `pages/components/SwitchSourcePanel.ets` | 换源面板 | 300 | 129 ✅ |
| `pages/components/SearchResultsList.ets` | 搜索结果列表 | 300 | 89 ✅ |
| `pages/components/ChapterListItems.ets` | 章节列表项 | 300 | 80 ✅ |
| `pages/components/ReaderTopBar.ets` | 阅读页顶栏 | 300 | 62 ✅ |
| `pages/components/ReaderStateView.ets` | 阅读页状态视图（空态/错误/加载） | 300 | 64 ✅ |
| `pages/components/ProgressBar.ets` | 顶部 2px 进度细条（脉动动画） | 300 | 22 ✅ |
| `modules/playback-tts/src/main/ets/TTSManager.ets` | TTS 编排 + 三态状态机（IDLE/SPEAKING/STOPPING）+ 引擎回调，看门狗/预读/计时器已拆出 | 600 | 594 ✅ |
| `modules/playback-tts/src/main/ets/TtsRecovery.ets` | 引擎重建/前后台/看门狗恢复编排 | 450 | 163 ✅ |
| `modules/playback-tts/src/main/ets/TtsPcmController.ets` | PCM 播放器生命周期：整段复用一条流 + 有限重试 | 450 | 96 ✅ |
| `modules/playback-tts/src/main/ets/TtsListenerBinder.ets` | 回调装配/进度行/合成错误处理 | 450 | 80 ✅ |
| `modules/playback-tts/src/main/ets/PcmAudioRenderer.ets` | PCM 自渲染（onData→AudioRenderer，段边界不重建，5ms 淡入淡出，underrun 计数） | 450 | 252 ✅ |
| `modules/playback-core/src/main/ets/TtsPcmPlaybackFlow.ets` | PCM 队列与完成判定（纯函数，含跨段 beginChunk、奇数字节 carry） | 250 | 112 ✅ |
| `common/SwitchSourceManager.ets` | 换源：构建选项 / 全量刷新 / 探测 / 生效 | 600 | 566 ✅ |
| `modules/source-core/src/main/ets/SwitchSourceFlow.ets` | 换源：选项构建 / 任务记录变换 / 回放计划 / 面板排序与章节定位（纯函数） | 250 | 243 ✅ |
| `modules/source-core/src/main/ets/SwitchRefreshFlow.ets` | 换源：刷新流水线（分桶调度 / 探测判定 / miss 与进度收束，端口注入） | 250 | 158 ✅ |
| `modules/playback-tts/src/main/ets/AVSessionManager.ets` | 媒体会话 + 锁屏/通知栏 + 保活 focusRenderer(0.001，零样本) | 600 | 556 ✅ |
| `common/LocalBookManager.ets` | TXT 导入调度 + 按章文件存储 + 缓存裁剪 | 600 | 404 ✅ |
| `common/BookSourceManager.ets` | 书源解析 / 导入 / 校验 / 持久化 | 600 | 390 ✅ |
| `common/BookSourceEngine.ets` | WebView 桥 + HTTP + 书源 JS 执行 | 600 | 55 ✅ |
| `modules/shared-infra/src/main/ets/FileLogger.ets` | 落盘日志 + ST/EV 结构化事件流 | 450 | 303 ✅ |
| `common/CrashForensics.ets` | 崩溃取证：心跳、现场快照与恢复日志 | 450 | 89 ✅ |
| `modules/source-core/src/main/ets/TxtParser.ets` | TXT 章节解析（组合正则） | 450 | 260 ✅ |
| `common/BookshelfManager.ets` | 书架 CRUD + 多源映射 + 位置记忆 | 600 | 230 ✅ |
| `common/ContentCache.ets` | LRU 章节/目录缓存 + 防抖落盘 | 450 | 186 ✅ |
| `modules/shared-infra/src/main/ets/Storage.ets` | preferences + 文件 IO 唯一入口 | 450 | 139 ✅ |
| `common/AlertDialogHelper.ets` | 统一弹窗参数构建（纯函数） | 450 | 114 ✅ |
| `common/ReaderPageControls.ets` | 阅读页控制逻辑（持有 SwitchSourceManager，并代理引擎/缓存访问） | 450 | 190 ✅ |
| `common/CacheService.ets` | 页面访问章节缓存的唯一门面（INV-01） | 450 | 47 ✅ |
| `common/SearchService.ets` | 页面发起书源搜索的唯一门面（INV-01） | 450 | 13 ✅ |
| `modules/playback-tts/src/main/ets/AudioInterruptHandler.ets` | 音频焦点中断（DUCK/UNDUCK/STOP）幂等处理 | 450 | 182 ✅ |
| `common/ReaderPageHelper.ets` | 阅读页纯函数（布局 / 分页 / 朗读页 / 前进宽度估算） | 450 | 93 ✅ |
| `modules/source-core/src/main/ets/ContentValidator.ets` | 章节正文有效性校验（纯函数） | 450 | 157 ✅ |
| `common/LogExporter.ets` | 日志导出（纯函数拼接） | 450 | 92 ✅ |
| `modules/playback-core/src/main/ets/TTSStateMachineFlow.ets` | 三态机决策纯函数（dispatchCallback / shouldEnterStopping） | 250 | 181 ✅ |
| `modules/source-core/src/main/ets/TxtStreamFlow.ets` | 流式解码累加器 + 行游标（纯函数） | 250 | 122 ✅ |
| `modules/shared-infra/src/main/ets/MaintenanceFlow.ets` | 存储卫生判定（prefs 死键 / 书架源裁剪 / 日志轮转） | 250 | 75 ✅ |
| `common/CacheTrimFlow.ets` | 缓存上限裁剪判定（保留最近写入） | 250 | 55 ✅ |
| `modules/shared-infra/src/main/ets/MemWatermark.ets` | 内存水位判定（纯函数） | 450 | 82 ✅ |
| `modules/reader-core/src/main/ets/Pagination.ets` | 分页算法（段落跨页拆分 + 缩进 + paraStart + 可选宽度测量） | 450 | 82 ✅ |
| `modules/playback-core/src/main/ets/AudioTunables.ets` | 音频/分块阈值唯一出口（分块、看门狗、淡入淡出、保活音量、单流开关） | 120 | 39 ✅ |
| `modules/playback-core/src/main/ets/TTSChunker.ets` | 分块（长章节短段合并）+ speak 参数构建（playType 注入）+ PCM 时长估算 | 450 | 100 ✅ |
| `modules/source-core/src/main/ets/SearchSort.ets` | 搜索四级排序 + 去重 key + 归一化 | 450 | 119 ✅ |
| `common/SearchResultStore.ets` | 搜索历史与结果缓存（1 天 TTL / ≤5 词） | 450 | 263 ✅ |
| `modules/source-core/src/main/ets/SourceParser.ets` | 书源代码解析（纯函数） | 450 | 64 ✅ |
| `common/ChapterListLoader.ets` | 章节列表加载 + 自动换源回退 | 450 | 122 ✅ |
| `common/ChapterLoader.ets` | 章节加载验证逻辑 | 450 | 44 ✅ |
| `modules/source-core/src/main/ets/ChapterMatch.ets` | 章节按名匹配 | 450 | 18 ✅ |
| `modules/reader-core/src/main/ets/ReadingFlow.ets` | 翻页与睡眠定时决策（纯函数） | 250 | 58 ✅ |
| `modules/playback-core/src/main/ets/AVSessionFlow.ets` | AVSession 决策纯函数 | 250 | 30 ✅ |
| `modules/source-core/src/main/ets/SourceSort.ets` | 书源排序规则 | 450 | 41 ✅ |
| `modules/source-core/src/main/ets/SourceFormatCompat.ets` | 书源格式兼容层 | 450 | 72 ✅ |
| `common/StyleSpec.ets` | UI 常量 token（颜色/字号/间距） | 450 | 160 ✅ |
| `modules/source-core/src/main/ets/BookSourceTypes.ets` | 书源类型定义 | 450 | 35 ✅ |
| `modules/playback-core/src/main/ets/TTSTypes.ets` | TTS 状态与回调类型 | 450 | 12 ✅ |
| `modules/source-core/src/main/ets/IBookSourceEngine.ets` | 书源引擎接口（可替换点） | 600 | 8 ✅ |
| `common/SwitchTaskStore.ets` | 换源当日任务缓存持久化 | 450 | 137 ✅ |
| `modules/playback-tts/src/main/ets/AVSessionBg.ets` | 长时任务申请 / 停止 + 挂起监听 | 450 | 82 ✅ |
| `modules/playback-core/src/main/ets/FlipTtsAction.ets` | 翻页与 TTS 联动动作（纯函数） | 450 | 46 ✅ |
| `modules/playback-tts/src/main/ets/SleepTimerHelper.ets` | 睡眠定时辅助 | 450 | 54 ✅ |
| `common/BookshelfNavHelper.ets` | 书架导航辅助（跳转参数构建） | 450 | 120 ✅ |
| `common/UiVisibility.ets` | UI 可见性判定（纯函数） | 450 | 53 ✅ |
| `modules/source-core/src/main/ets/HtmlSanitizer.ets` | HTML 清洗（纯函数） | 450 | 30 ✅ |
| `modules/source-core/src/main/ets/LocalBookImport.ets` | 本地书导入参数 | 450 | 13 ✅ |
| `common/MockBookSourceEngine.ets` | 设备 UT 的假引擎 | 600 | 116 ✅ |
| `common/BatchEdit.ets` | 批量编辑选择判定（仅 UT 引用） | 450 | 21 ✅ |
| `modules/playback-core/src/main/ets/FlipDebounce.ets` | 翻页去抖判定（仅 UT 引用） | 450 | 12 ✅ |
| `modules/source-core/src/main/ets/QRImport.ets` | 二维码导入解析（未接线） | 450 | 13 ✅ |
| `common/HttpHelper.ets` | HTTP 请求封装 | 450 | 158 ✅ |
| `entryability/EntryAbility.ets` | UIAbility 入口 + 崩溃/冻结取证注册 | 450 | 149 ✅ |
| `abilitystage/MyAbilityStage.ets` | AbilityStage 入口 | 450 | 91 ✅ |
| `common/ArkBookSourceEngine.ets` | 书源四段执行（搜索/书籍信息/目录/正文），ArkTS 实现 | 600 | 592 ✅ |
| `modules/source-core/src/main/ets/ContentRuleSupport.ets` | 正文规则支持性判定（脚本类/空规则/链接型提示） | 450 | 88 ✅ |
| `modules/shared-infra/src/main/ets/MemorySlimmer.ets` | 内存预警处置：清 ContentCache/章节缓存/预读队列 | 450 | 54 ✅ |
| `modules/source-core/src/main/ets/RuleEngineCore.ets` | 规则执行门面：JSONPath/模板/正则链/URL（DOM 与选择器已外提） | 450 | 431 ✅ |
| `modules/playback-core/src/main/ets/TTSProgressFlow.ets` | TTS 进度与预算纯函数（可离线单测） | 250 | 62 ✅ |
| `modules/playback-tts/src/main/ets/TTSListenerFactory.ets` | TTS 回调监听器装配（reqId 闸门 + 分派 + PCM 转发） | 450 | 136 ✅ |
| `modules/source-core/src/main/ets/SwitchPanelFlow.ets` | 换源面板行可见性策略（纯函数） | 250 | 55 ✅ |
| `modules/source-core/src/main/ets/SwitchPanelBatch.ets` | 换源面板逐源回调的攒批缓冲与按 url 写回 | 450 | 56 ✅ |
| `pages/components/SourceHelpDialog.ets` | 书源帮助弹窗 | 300 | 103 ✅ |
| `modules/source-core/src/main/ets/JsExprFlow.ets` | 受限表达式公共门面 + java.ajax 预取缓存 | 250 | 19 ✅ |
| `modules/source-core/src/main/ets/JsExprTypes.ets` | 受限表达式共享类型（AST/Token/上下文） | 450 | 58 ✅ |
| `modules/source-core/src/main/ets/JsExprSyntax.ets` | 受限表达式词法与递归下降语法 | 450 | 401 ✅ |
| `modules/source-core/src/main/ets/JsExprRuntime.ets` | 受限表达式运行时环境与白名单内置函数 | 450 | 187 ✅ |
| `modules/source-core/src/main/ets/JsExprEval.ets` | 受限表达式 AST 求值与语句执行 | 450 | 356 ✅ |
| `modules/source-core/src/main/ets/HtmlDom.ets` | 轻量 HTML 解析与文本/HTML 序列化 | 450 | 258 ✅ |
| `modules/source-core/src/main/ets/CssSelector.ets` | CSS 选择器解析与匹配 | 450 | 275 ✅ |
| `common/LazyArray.ets` | LazyForEach 通用数据源（大列表） | 450 | 49 ✅ |
| `modules/shared-infra/src/main/ets/TimerRegistry.ets` | 按名称管理 setTimeout/setInterval，页面销毁或服务关闭统一 cancelAll | 450 | 47 ✅ |
| `modules/playback-tts/src/main/ets/TTSWatchdog.ets` | startWatchdog + 进度看门狗计时与预算判断，恢复动作由 TTSManager 注入 | 450 | 123 ✅ |
| `modules/playback-tts/src/main/ets/TTSEngineFactory.ets` | 系统 TTS 引擎创建参数与错误日志 | 450 | 25 ✅ |
| `modules/playback-core/src/main/ets/TTSPreloadBuffer.ets` | 下一页预加载缓冲与 token 校验 | 450 | 40 ✅ |
| `modules/shared-infra/Index.ets` | HAR 对外出口（只 re-export） | 450 | 7 ✅ |
| `modules/playback-core/Index.ets` | HAR 对外出口（只 re-export） | 450 | 11 ✅ |
| `modules/source-core/Index.ets` | HAR 对外出口（只 re-export） | 450 | 22 ✅ |
| `modules/playback-tts/Index.ets` | HAR 对外出口（只 re-export） | 450 | 6 ✅ |
| `modules/reader-core/src/main/ets/ReaderLayoutFlow.ets` | 纯函数/阅读域逻辑 | 250 | 81 ✅ |
| `modules/reader-core/Index.ets` | HAR 对外出口（只 re-export） | 450 | 8 ✅ |
<!-- END:LINE-TABLE -->

**合计**：107 个 `.ets` / 15011 行（`find entry/src/main/ets modules -name "*.ets" -exec cat {} + | wc -l`）。

---

## 3. 生成与校验（复制即可跑）

**生成（重写表格区，保留职责列与上限列；说明列只有人工改）**

```bash
cd "$(git rev-parse --show-toplevel)" && python - <<'PY'
import pathlib
p = pathlib.Path('docs/architecture/line-counts.md')
txt = p.read_text(encoding='utf-8')
def wc(path):            # 与 wc -l 及校验器 wc_lines() 同源：只数换行符
    return path.read_text(encoding='utf-8', errors='replace').count('\n')
def cap(rel):
    if rel.startswith('pages/components/'): return 300
    if rel.startswith('pages/'):            return 800
    if rel.rsplit('/', 1)[-1].endswith('Flow.ets'): return 250
    base = rel.rsplit('/', 1)[-1]
    if base.endswith('Manager.ets') or base.endswith('Engine.ets'): return 600
    return 450
out, inside = [], False
for line in txt.splitlines():
    if line.startswith('<!-- BEGIN:LINE-TABLE'): inside = True; out.append(line); continue
    if line.startswith('<!-- END:LINE-TABLE'):   inside = False; out.append(line); continue
    if inside and line.startswith('| `') and '.ets`' in line:
        c = line.split('|')                      # ['', ' `file` ', ' 职责 ', ' 上限 ', ' 实际 ', '']
        rel = c[1].strip().strip('`')
        n = wc(pathlib.Path('entry/src/main/ets') / rel)
        c[3] = f' {cap(rel)} '
        c[4] = f' {n} ' + ('⚠️' if n > cap(rel) else '✅') + ' '
        line = '|'.join(c)
    out.append(line)
with open(p, 'w', encoding='utf-8', newline='\n') as fh:   # 固定 LF（避免 CRLF/LF 混排）
    fh.write('\n'.join(out) + '\n')
PY
```

**校验（门禁就是这么判的）**

```bash
LC_ALL=C.UTF-8 bash scripts/consistency-check.sh     # [1/3] 段：本表 vs 实测行数
# 期望：数据源 docs/architecture/line-counts.md；96 行可对账；0 ✗ / 0 ⚠
```

---

## 4. 存量超限登记（只登记，不属本次文档治理范围）

> 用列表而非表格：校验器会把「首列以 .ets 结尾的表格行」一律当成行数表数据行来对账，登记表混进去会污染解析结果。



> 已移出登记：`common/BookSourceEngine.ets`（L4 后 55 行门面，不再超限）；`BridgeProtocol`（已删除）；
> `common/SwitchSourceManager.ets`（2026-11-26 拆出 `SwitchSourceFlow` / `SwitchRefreshFlow` 后 577 行，落回 600 以内）。






























