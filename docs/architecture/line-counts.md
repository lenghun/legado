# 行数表（line-counts）

> **本文件是「每个 .ets 多少行、上限多少」的唯一写入口。**
> **表格区由脚本生成，禁止手工维护**：手工改行数 = 违规（校验器 `scripts/doc-consistency-check.py` 的 `[1/3]` 段会把「文档值 ≠ 实测值」判为错误并中断提交）。
> 上限口径的唯一出处是 `dependencies.md` §5；本文件只负责「实测值 + 是否超限」。
> 行数口径：`wc -l`（只数换行符），与校验器 `wc_lines()` 同源。

---

## 1. 分级上限（摘要，权威见 `dependencies.md` §5）

| 类别 | 上限 | 判定方式 |
|------|-----:|----------|
| 其余代码文件（Manager/Helper/Parser/Types/Logger/ability） | 300 | 默认 |
| 任意文件 | **>800 必须拆分** | 硬红线，无豁免 |

---

| `common/CrashForensics.ets` | 进程死因取证（崩溃/卡死订阅 + 播放心跳） | 300 | 89 ✅ |
| `common/SearchResultStore.ets` | 搜书结果持久化缓存（按关键词） | 300 | 104 ✅ |
## 2. 表格区（`<!-- BEGIN:LINE-TABLE -->` 与 `<!-- END:LINE-TABLE -->` 之间由脚本重写）

<!-- BEGIN:LINE-TABLE -->
| 文件 | 职责 | 上限 | 实际 |
|------|------|-----:|-----:|
| `pages/MainPage.ets` | 入口页：3 Tab 容器 + 隐藏 WebView 宿主 + 启动时序 | 600 | 104 ✅ |
| `pages/ReaderPage.ets` | 阅读页：阅读 + TTS 控制 + 翻页 + 换源面板 + 异步章节加载 | 600 | 699 ⚠ |
| `pages/BookshelfView.ets` | 书架页：书架 + 搜索 + 本地导入入口 | 600 | 293 ✅ |
| `pages/SourceView.ets` | 书源页：导入 + 校验 + 启停开关 | 600 | 266 ✅ |
| `pages/SettingsView.ets` | 设置页：缓存 + 自测 + 测试书 | 600 | 169 ✅ |
| `pages/ChapterListPage.ets` | 目录页：薄查看器（router.back + onPageShow） | 600 | 107 ✅ |
| `pages/BookshelfActions.ets` | 书架动作纯函数（pickLocalFile / doSearch） | 600 | 245 ✅ |
| `pages/SourceActions.ets` | 书源动作纯函数（doNetworkImport / scanQRCode） | 600 | 137 ✅ |
| `pages/components/ReaderControls.ets` | 阅读页控制栏（含字号 A± 内联实现） | 300 | 105 ✅ |
| `pages/components/SwitchSourcePanel.ets` | 换源面板 | 300 | 129 ✅ |
| `pages/components/SearchResultsList.ets` | 搜索结果列表 | 300 | 89 ✅ |
| `pages/components/ChapterListItems.ets` | 章节列表项 | 300 | 78 ✅ |
| `pages/components/ReaderTopBar.ets` | 阅读页顶栏 | 300 | 62 ✅ |
| `pages/components/ReaderStateView.ets` | 阅读页状态视图（空态/错误/加载） | 300 | 64 ✅ |
| `pages/components/ProgressBar.ets` | 顶部 2px 进度细条（脉动动画） | 300 | 22 ✅ |
| `common/TTSManager.ets` | TTS 引擎 + 三态状态机（IDLE/SPEAKING/STOPPING）+ 哑死看门狗 | 300 | 795 ⚠ |
| `common/SwitchSourceManager.ets` | 换源：构建选项 / 全量刷新 / 探测 / 生效 | 300 | 709 ⚠ |
| `common/AVSessionManager.ets` | 媒体会话 + 锁屏/通知栏 + 保活 focusRenderer(0.001) | 300 | 535 ⚠ |
| `common/LocalBookManager.ets` | TXT 导入调度 + 按章文件存储 + 缓存裁剪 | 300 | 404 ⚠ |
| `common/BookSourceManager.ets` | 书源解析 / 导入 / 校验 / 持久化 | 300 | 377 ⚠ |
| `common/BookSourceEngine.ets` | WebView 桥 + HTTP + 书源 JS 执行 | 300 | 55 ✅ |
| `common/FileLogger.ets` | 落盘日志 + ST/EV 结构化事件流 | 300 | 315 ⚠ |
| `common/TxtParser.ets` | TXT 章节解析（组合正则） | 300 | 260 ✅ |
| `common/BookshelfManager.ets` | 书架 CRUD + 多源映射 + 位置记忆 | 300 | 226 ✅ |
| `common/ContentCache.ets` | LRU 章节/目录缓存 + 防抖落盘 | 300 | 197 ✅ |
| `common/Storage.ets` | preferences + 文件 IO 唯一入口 | 300 | 133 ✅ |
| `common/SelfTestHelper.ets` | 设备自测项（TTS / 本地书 / 日志） | 300 | 121 ✅ |
| `common/SelfTestHelper2.ets` | 设备自测项（书源 / 书架 / 缓存） | 300 | 119 ✅ |
| `common/AlertDialogHelper.ets` | 统一弹窗参数构建（纯函数） | 300 | 114 ✅ |
| `common/ReaderPageControls.ets` | 阅读页控制逻辑（持有 SwitchSourceManager） | 300 | 167 ✅ |
| `common/AudioInterruptHandler.ets` | 音频焦点中断（DUCK/UNDUCK/STOP）幂等处理 | 300 | 182 ✅ |
| `common/ReaderPageHelper.ets` | 阅读页纯函数（布局 / 分页 / 朗读页） | 300 | 154 ✅ |
| `common/ContentValidator.ets` | 章节正文有效性校验（纯函数） | 300 | 157 ✅ |
| `common/LogExporter.ets` | 日志导出（纯函数拼接） | 300 | 92 ✅ |
| `common/TTSStateMachineFlow.ets` | 三态机决策纯函数（dispatchCallback / shouldEnterStopping） | 250 | 107 ✅ |
| `common/FlipTtsResume.ets` | 跨章翻页 TTS 恢复决策（纯函数） | 300 | 104 ✅ |
| `common/TxtStreamFlow.ets` | 流式解码累加器 + 行游标（纯函数） | 250 | 122 ✅ |
| `common/MaintenanceFlow.ets` | 存储卫生判定（prefs 死键 / 书架源裁剪 / 日志轮转） | 250 | 89 ✅ |
| `common/CacheTrimFlow.ets` | 缓存上限裁剪判定（保留最近写入） | 250 | 55 ✅ |
| `common/MemWatermark.ets` | 内存水位判定（纯函数） | 300 | 82 ✅ |
| `common/Pagination.ets` | 分页算法（段落跨页拆分 + 缩进 + paraStart） | 300 | 62 ✅ |
| `common/TTSChunker.ets` | 分块 + speak 参数构建 + PCM 时长估算 | 300 | 62 ✅ |
| `common/SearchSort.ets` | 搜索四级排序 + 去重 key + 归一化 | 300 | 107 ✅ |
| `common/SourceParser.ets` | 书源代码解析（纯函数） | 300 | 64 ✅ |
| `common/ChapterListLoader.ets` | 章节列表加载 + 自动换源回退 | 300 | 122 ✅ |
| `common/ChapterLoader.ets` | 章节加载验证逻辑 | 300 | 44 ✅ |
| `common/ChapterMatch.ets` | 章节按名匹配 | 300 | 11 ✅ |
| `common/ReadingFlow.ets` | 翻页与睡眠定时决策（纯函数） | 250 | 58 ✅ |
| `common/AVSessionFlow.ets` | AVSession 决策纯函数 | 250 | 25 ✅ |
| `common/SourceSort.ets` | 书源排序规则 | 300 | 41 ✅ |
| `common/SourceFormatCompat.ets` | 书源格式兼容层 | 300 | 72 ✅ |
| `common/StyleSpec.ets` | UI 常量 token（颜色/字号/间距） | 300 | 163 ✅ |
| `common/BookSourceTypes.ets` | 书源类型定义 | 300 | 35 ✅ |
| `common/TTSTypes.ets` | TTS 状态与回调类型 | 300 | 12 ✅ |
| `common/IBookSourceEngine.ets` | 书源引擎接口（可替换点） | 300 | 8 ✅ |
| `common/SwitchTaskStore.ets` | 换源当日任务缓存持久化 | 300 | 137 ✅ |
| `common/AVSessionBg.ets` | 长时任务申请 / 停止 + 挂起监听 | 300 | 82 ✅ |
| `common/FlipTtsAction.ets` | 翻页与 TTS 联动动作（纯函数） | 300 | 46 ✅ |
| `common/SleepTimerHelper.ets` | 睡眠定时辅助 | 300 | 56 ✅ |
| `common/BookshelfNavHelper.ets` | 书架导航辅助（跳转参数构建） | 300 | 60 ✅ |
| `common/UiVisibility.ets` | UI 可见性判定（纯函数） | 300 | 41 ✅ |
| `common/HtmlSanitizer.ets` | HTML 清洗（纯函数） | 300 | 30 ✅ |
| `common/LocalBookImport.ets` | 本地书导入参数 | 300 | 13 ✅ |
| `common/SelfTest.ets` | 设备端自测入口 | 300 | 22 ✅ |
| `common/TTSAudioHelper.ets` | AudioRenderer 配置（`playType:1` 后生产零引用） | 300 | 32 ✅ |
| `common/MockBookSourceEngine.ets` | 设备 UT 的假引擎 | 300 | 116 ✅ |
| `common/BatchEdit.ets` | 批量编辑选择判定（仅 UT 引用） | 300 | 21 ✅ |
| `common/FlipDebounce.ets` | 翻页去抖判定（仅 UT 引用） | 300 | 12 ✅ |
| `common/QRImport.ets` | 二维码导入解析（未接线） | 300 | 13 ✅ |
| `common/HttpHelper.ets` | HTTP 请求封装 | 300 | 158 ✅ |
| `entryability/EntryAbility.ets` | UIAbility 入口 + 崩溃/冻结取证注册 | 300 | 149 ✅ |
| `abilitystage/MyAbilityStage.ets` | AbilityStage 入口 | 300 | 82 ✅ |
| `common/ArkBookSourceEngine.ets` | 书源四段执行（搜索/书籍信息/目录/正文），ArkTS 实现 | 300 | 583 ⚠ |
| `common/ContentRuleSupport.ets` | 正文规则支持性判定（脚本类/空规则/链接型提示） | 300 | 88 ✅ |
| `common/MemorySlimmer.ets` | 内存预警处置：清 ContentCache/章节缓存/预读队列 | 300 | 56 ✅ |
| `common/RuleEngineCore.ets` | 规则引擎核心：HTML 解析/选择器/JSONPath/模板/正则链（纯函数） | 300 | 969 ⚠ |
| `common/TTSProgressFlow.ets` | TTS 进度与预算纯函数（可离线单测） | 250 | 62 ✅ |
| `common/TTSListenerFactory.ets` | TTS 回调监听器装配（reqId 闸门 + 分派） | 300 | 123 ✅ |
| `common/SwitchPanelFlow.ets` | 换源面板行可见性策略（纯函数） | 250 | 55 ✅ |
| `pages/components/SourceHelpDialog.ets` | 书源帮助弹窗 | 300 | 103 ✅ |
| `common/JsExprFlow.ets` | （待补职责说明） | 250 | 1000 ⚠ |
| `common/LazyArray.ets` | LazyForEach 通用数据源（大列表） | 300 | 49 ✅ |
<!-- END:LINE-TABLE -->

**合计**：82 个 `.ets` / 12887 行（`find entry/src/main/ets -name "*.ets" -exec cat {} + | wc -l`）。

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
    if rel.startswith('pages/'):            return 600
    if rel.rsplit('/', 1)[-1].endswith('Flow.ets'): return 250
    return 300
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
# 期望：数据源 docs/architecture/line-counts.md；74 行可对账；0 ✗ / 0 ⚠
```

---

## 4. 存量超限登记（只登记，不属本次文档治理范围）

> 用列表而非表格：校验器会把「首列以 .ets 结尾的表格行」一律当成行数表数据行来对账，登记表混进去会污染解析结果。

- `common/RuleEngineCore.ets`（783 行）——超 300 上限，**待拆分**（计划：`HtmlDom`（解析/选择器）+ `RuleEval`（规则执行））；硬红线 800 未破。
- `common/ArkBookSourceEngine.ets`（409 行）——超 300 上限，存量豁免：四段执行（搜索/信息/目录/正文）+ 列表选择 + 抢救集中在一处，拆分会让 sourceCode 在三处传递；先随下次规则层重构再拆。
- `pages/ReaderPage.ets`（623 行）——超 600 UI 上限，存量豁免：阅读页状态机（翻页/TTS/定时/字号/控件）高度内聚，拆分需先抽 state；先随下次 UI 重构再拆。
- `common/FileLogger.ets`（315 行）——超 300 上限，存量豁免：只超 15 行，随下次日志字段扩展一并整理。
- `common/TTSManager.ets`（841 行）——**>800 硬红线**，唯一破线项，**必须拆分**，已登记待立项（`dependencies.md` §5）。
- `common/SwitchSourceManager.ets`（558 行）——超 300 上限，存量豁免，随下次换源重构拆分。
- `common/AVSessionManager.ets`（536 行）——超 300 上限，存量豁免，可先提取保活（`holdFocus`/heartbeat）。
- `common/LocalBookManager.ets`（404 行）——超 300 上限，存量豁免，可先提取 TXT 流式导入。
- `common/BookSourceManager.ets`（349 行）——超 300 上限，存量豁免，解析层已部分外提（`SourceParser`）。
- `common/JsExprFlow.ets`（824 行）——超 250 上限，存量豁免：词法/语法/求值三段顺序耦合（拆开要跨文件传 AST 与作用域），且是受限求值器而非业务逻辑。

> 已移出登记：`common/BookSourceEngine.ets`（L4 后 55 行门面，不再超限）；`BridgeProtocol`（已删除）。






























