# 行数表（line-counts）

> **本文件是「每个 .ets 多少行、上限多少」的唯一写入口。**
> **表格区由脚本生成，禁止手工维护**：手工改行数 = 违规（校验器 `scripts/doc-consistency-check.py` 的 `[1/3]` 段会把「文档值 ≠ 实测值」判为错误并中断提交）。
> 上限口径的唯一出处是 `dependencies.md` §5；本文件只负责「实测值 + 是否超限」。
> 行数口径：`wc -l`（只数换行符），与校验器 `wc_lines()` 同源。

---

## 1. 分级上限（摘要，权威见 `dependencies.md` §5）

| 类别 | 上限 | 判定方式 |
|------|-----:|----------|
| 编排层（`common/*Manager.ets`、`*Engine.ets`） | 1000 | 异步状态/回调集中处 |
| 其余代码文件（Helper/Parser/Types/Logger/ability） | 1000 | 默认 |
| 纯函数 Flow（`common/*Flow.ets`） | 1000 | 纯函数 |
| UI 页面（`pages/*.ets`） | 1000 | 页面 |
| UI 子组件（`pages/components/*.ets`） | 1000 | 子组件 |
| 任意文件 | **>1000 必须拆分** | 硬红线，无豁免 |

---

## 2. 表格区（`<!-- BEGIN:LINE-TABLE -->` 与 `<!-- END:LINE-TABLE -->` 之间由脚本重写）

<!-- BEGIN:LINE-TABLE -->
| 文件 | 职责 | 上限 | 实际 |
|------|------|-----:|-----:|
| `pages/MainPage.ets` | 入口页：3 Tab 容器 + 启动页时序 | 1000 | 132 ✅ |
| `pages/ReaderPage.ets` | 阅读页：渲染/手势/组件装配 + 宿主适配 + 正文选中建净化规则 + 在线语音面板接线 | 1000 | 721 ✅ |
| `common/reader/ReaderContentController.ets` | 章节加载/换源编排（ReaderContentHost 注入）+ 正文净化接线 | 1000 | 319 ✅ |
| `common/reader/TextPurifySetting.ets` | 正文净化开关 / 自定义规则 / 内置词禁用表（Storage）+ 阅读/预热共用的净化入口 | 1000 | 102 ✅ |
| `pages/BookshelfView.ets` | 书架页：书架 + 搜索 + 本地导入入口 | 1000 | 358 ✅ |
| `pages/SourceView.ets` | 书源页：导入 + 校验 + 启停开关（操作区等宽按钮） | 1000 | 278 ✅ |
| `pages/SettingsView.ets` | 设置页（缓存/在线语音入口/正文净化开关与规则/日志导出与清空/关于入口） | 1000 | 247 ✅ |
| `pages/PurifyRulePage.ets` | 净化规则编辑页（内置规则列默认项可关停 + 手输新增 / 两种模式 / 删除） | 1000 | 218 ✅ |
| `pages/ChapterListPage.ets` | 目录页：薄查看器（router.back + onPageShow） | 1000 | 113 ✅ |
| `common/bookshelf/LocalBookImportController.ets` | 本地 TXT 选择、分块读取与导入编排 | 1000 | 123 ✅ |
| `pages/SourceActions.ets` | 书源动作纯函数（doNetworkImport / scanQRCode） | 1000 | 141 ✅ |
| `pages/components/ReaderControls.ets` | 阅读页控制栏（字号/定时滑杆 + ± 步进；在线语音摘要行 / 系统引擎语速行） | 1000 | 171 ✅ |
| `pages/components/OnlineVoicePanel.ets` | 阅读页在线语音参数弹层（音色/风格/语速/音调/音量/预取，草稿保存；主备地址与各自密码/超时原样透传） | 1000 | 175 ✅ |
| `pages/components/SliderStepRow.ets` | 设置页调节行（标题 + −/滑杆/+ + 行尾数值，@Prop 单向下行） | 1000 | 73 ✅ |
| `pages/components/SwitchSourcePanel.ets` | 换源面板 | 1000 | 130 ✅ |
| `pages/components/SearchResultsList.ets` | 搜索结果列表 | 1000 | 95 ✅ |
| `pages/components/ChapterListItems.ets` | 章节列表项 | 1000 | 83 ✅ |
| `pages/components/ReaderTopBar.ets` | 阅读页顶栏 | 1000 | 65 ✅ |
| `pages/components/ReaderStateView.ets` | 阅读页状态视图（空态/错误/加载） | 1000 | 68 ✅ |
| `pages/components/ProgressBar.ets` | 顶部 2px 进度细条（脉动动画） | 1000 | 28 ✅ |
| `modules/playback-adapter/src/main/ets/TTSManager.ets` | TTS 编排：停稳协议 + 状态机 + 看门狗 + 系统/在线通道接入 + 改参数后重排预取 + 暂停后全量重置 + 中断恢复接线 + 切网等网续读 + 续读保留合成音频 | 800 | 800 ✅ |
| `modules/playback-adapter/src/main/ets/TtsInterruptResume.ets` | 系统中断自动恢复编排：STOP 后探测焦点、退避重试、拿到焦点全量重置续读 | 1000 | 85 ✅ |
| `modules/playback-adapter/src/main/ets/TtsNetworkWait.ets` | 切网/断网等网续读：网络类错误不判死、退避重发同一段、网络回来立刻重发 | 1000 | 129 ✅ |
| `modules/playback-adapter/src/main/ets/NetworkMonitor.ets` | 默认网络可用性监听（netAvailable/netLost → 回调） | 1000 | 66 ✅ |
| `modules/playback-adapter/src/main/ets/AudioFocusProbe.ets` | 临时静音 AUDIOBOOK 流探测音频焦点是否可用 | 1000 | 72 ✅ |
| `modules/playback-adapter/src/main/ets/TtsRecovery.ets` | 引擎重建/前后台/看门狗恢复编排 + 恢复前全量重置 | 1000 | 178 ✅ |
| `modules/playback-adapter/src/main/ets/TtsPcmController.ets` | PCM 播放器生命周期：整段复用一条流 + 有限重试 | 1000 | 96 ✅ |
| `modules/playback-adapter/src/main/ets/TtsListenerBinder.ets` | 回调装配/进度行/合成错误处理 | 1000 | 80 ✅ |
| `modules/playback-adapter/src/main/ets/PcmAudioRenderer.ets` | PCM 自渲染（onData→AudioRenderer，段边界不重建，5ms 淡入淡出，underrun 计数） | 1000 | 253 ✅ |
| `modules/playback-core/src/main/ets/TtsPcmPlaybackFlow.ets` | PCM 队列与完成判定（纯函数，含跨段 beginChunk、奇数字节 carry） | 1000 | 112 ✅ |
| `common/source/SwitchSourceManager.ets` | 换源：构建选项 / 全量刷新 / 探测 / 生效 | 1000 | 566 ✅ |
| `modules/source-core/src/main/ets/SwitchSourceFlow.ets` | 换源：选项构建 / 任务记录变换 / 回放计划 / 面板排序与章节定位（纯函数） | 1000 | 243 ✅ |
| `modules/source-core/src/main/ets/SwitchRefreshFlow.ets` | 换源：刷新流水线（分桶调度 / 探测判定 / miss 与进度收束，端口注入） | 1000 | 158 ✅ |
| `modules/playback-adapter/src/main/ets/AVSessionManager.ets` | 媒体会话 + 锁屏/通知栏 + 保活 focusRenderer(0.001，零样本) + 中断播放态同步 | 1000 | 573 ✅ |
| `common/bookshelf/LocalBookManager.ets` | TXT 导入调度 + 按章文件存储 + 缓存裁剪 | 1000 | 404 ✅ |
| `common/source/BookSourceManager.ets` | 书源解析 / 导入 / 校验 / 持久化 | 1000 | 390 ✅ |
| `common/source/BookSourceEngine.ets` | WebView 桥 + HTTP + 书源 JS 执行 | 1000 | 55 ✅ |
| `modules/shared-infra/src/main/ets/FileLogger.ets` | 文件日志（分天轮转 + 批量落盘 + 目录查询 + 占用统计与清空） | 1000 | 369 ✅ |
| `common/platform/CrashForensics.ets` | 崩溃取证：心跳、现场快照与恢复日志 | 1000 | 89 ✅ |
| `modules/source-core/src/main/ets/TxtParser.ets` | TXT 章节解析（组合正则；标题识别支持空格/全角/大写/纯数字编号） | 1000 | 264 ✅ |
| `common/bookshelf/BookshelfManager.ets` | 书架 CRUD + 多源映射 + 位置记忆 | 1000 | 230 ✅ |
| `common/reader/ContentCache.ets` | LRU 章节/目录缓存 + 防抖落盘 | 1000 | 186 ✅ |
| `modules/shared-infra/src/main/ets/Storage.ets` | preferences + 文件 IO 唯一入口 | 1000 | 170 ✅ |
| `common/ui/AlertDialogHelper.ets` | 统一弹窗参数构建（纯函数） | 1000 | 120 ✅ |
| `common/reader/ReaderPageControls.ets` | 阅读页控制逻辑（持有 SwitchSourceManager，并代理引擎/缓存访问） | 1000 | 184 ✅ |
| `common/reader/CacheService.ets` | 页面访问章节缓存的唯一门面（INV-01） | 1000 | 47 ✅ |
| `common/search/SearchService.ets` | 搜索会话编排、缓存与排序诊断日志（INV-01） | 1000 | 194 ✅ |
| `modules/playback-adapter/src/main/ets/AudioInterruptHandler.ets` | 音频焦点中断（DUCK/UNDUCK/STOP）转发与幂等处理 | 1000 | 195 ✅ |
| `modules/playback-core/src/main/ets/AudioInterruptFlow.ets` | 中断后自动恢复决策（PAUSE/STOP/RESUME + 退避重试 + 放弃，纯函数） | 1000 | 109 ✅ |
| `common/reader/ReaderPageHelper.ets` | 阅读页纯函数（布局 / 分页 / 段落单元朗读 / 空页跳过 / 下一页与下一章音频预热 / 前进宽度估算） | 1000 | 166 ✅ |
| `modules/source-core/src/main/ets/ContentValidator.ets` | 章节正文有效性校验（远端打分 + 本地只看空/乱码，纯函数） | 1000 | 184 ✅ |
| `modules/source-core/src/main/ets/ContentPurifier.ets` | 正文广告净化（网址行/站点推广语/采集重复段 + 用户规则 + 内置词禁用表，纯函数） | 1000 | 177 ✅ |
| `modules/source-core/src/main/ets/PurifyRules.ets` | 净化规则（归一化/校验/宽容解析/增删/整段与片段命中/内置词禁用表与列表视图，纯函数） | 1000 | 277 ✅ |
| `common/platform/LogExporter.ets` | 日志导出与清空（纯函数拼接 + 占用摘要） | 1000 | 144 ✅ |
| `common/platform/PrivacyText.ets` | 隐私政策正文（分节单一来源 + 关键声明清单 + 纯文本版） | 1000 | 138 ✅ |
| `common/platform/FeedbackInfo.ets` | 问题反馈诊断信息（机型/版本/通道/日志，地址只报是否配置） | 1000 | 84 ✅ |
| `modules/playback-core/src/main/ets/TTSStateMachineFlow.ets` | 三态机决策纯函数（dispatchCallback / shouldEnterStopping） | 1000 | 181 ✅ |
| `modules/source-core/src/main/ets/TxtStreamFlow.ets` | 流式解码累加器 + 行游标（纯函数） | 1000 | 122 ✅ |
| `modules/shared-infra/src/main/ets/MaintenanceFlow.ets` | 存储与日志卫生判定（prefs 死键 / 日志轮转 / 日志文件名与体积格式） | 1000 | 56 ✅ |
| `common/platform/CacheTrimFlow.ets` | 缓存上限裁剪判定（保留最近写入） | 1000 | 55 ✅ |
| `modules/shared-infra/src/main/ets/MemWatermark.ets` | 内存水位判定（纯函数） | 1000 | 82 ✅ |
| `modules/reader-core/src/main/ets/Pagination.ets` | 分页算法（段落跨页拆分 + 缩进 + paraStart + 可选宽度测量） | 1000 | 82 ✅ |
| `modules/playback-core/src/main/ets/AudioTunables.ets` | 音频/分块阈值唯一出口（分块、看门狗、淡入淡出、保活音量、单流开关） | 1000 | 39 ✅ |
| `modules/playback-core/src/main/ets/SleepTimerFlow.ets` | 睡眠定时档位循环（纯函数，滑杆 UI 已改走 ReaderAdjustFlow） | 1000 | 9 ✅ |
| `modules/playback-core/src/main/ets/ReaderAdjustFlow.ets` | 语速/定时/通用步进纯逻辑（0.1 步进 / 1 分钟步进 / 任意 step 归格点 / 两端夹取） | 1000 | 86 ✅ |
| `modules/playback-core/src/main/ets/TTSChunker.ets` | 分块（长章节短段合并）+ speak 参数构建（playType 注入）+ PCM 时长估算 | 1000 | 109 ✅ |
| `modules/source-core/src/main/ets/SearchSort.ets` | 搜索排序 + 去重 key + 归一化（纯函数） | 1000 | 97 ✅ |
| `common/search/SearchResultStore.ets` | 搜索历史与结果缓存（1 天 TTL / ≤5 词） | 1000 | 263 ✅ |
| `modules/source-core/src/main/ets/SourceParser.ets` | 书源代码解析（纯函数） | 1000 | 64 ✅ |
| `common/reader/ChapterListLoader.ets` | 章节列表加载 + 自动换源回退 | 1000 | 122 ✅ |
| `common/reader/ChapterLoader.ets` | 章节加载验证逻辑 | 1000 | 44 ✅ |
| `modules/source-core/src/main/ets/ChapterMatch.ets` | 章节按名匹配 | 1000 | 18 ✅ |
| `modules/reader-core/src/main/ets/ReadingFlow.ets` | 翻页与空章决策（纯函数） | 1000 | 49 ✅ |
| `modules/playback-core/src/main/ets/AVSessionFlow.ets` | AVSession 与后台释放决策（纯函数） | 1000 | 39 ✅ |
| `modules/source-core/src/main/ets/SourceSort.ets` | 书源排序规则 | 1000 | 41 ✅ |
| `modules/source-core/src/main/ets/SourceFormatCompat.ets` | 书源格式兼容层 | 1000 | 72 ✅ |
| `common/ui/StyleSpec.ets` | UI 常量 token（颜色/字号/间距/版本号与版本码） | 1000 | 163 ✅ |
| `modules/source-core/src/main/ets/BookshelfSourceFlow.ets` | 书架源映射裁剪（纯函数） | 1000 | 22 ✅ |
| `modules/source-core/src/main/ets/BookSourceTypes.ets` | 书源与搜索命中类型定义 | 1000 | 41 ✅ |
| `modules/playback-core/src/main/ets/TTSTypes.ets` | TTS 状态与回调类型 | 1000 | 12 ✅ |
| `modules/source-core/src/main/ets/IBookSourceEngine.ets` | 书源引擎接口（可替换点） | 1000 | 8 ✅ |
| `common/source/SwitchTaskStore.ets` | 换源当日任务缓存持久化 | 1000 | 137 ✅ |
| `modules/playback-adapter/src/main/ets/AVSessionBg.ets` | 长时任务申请 / 停止（失败也清本地标志）+ 挂起监听 | 1000 | 87 ✅ |
| `modules/playback-core/src/main/ets/FlipTtsAction.ets` | 翻页与 TTS 联动动作（纯函数） | 1000 | 46 ✅ |
| `modules/playback-adapter/src/main/ets/SleepTimerHelper.ets` | 睡眠定时辅助（setMinutes 直落任意分钟 + 档位循环兼容） | 1000 | 62 ✅ |
| `common/bookshelf/BookshelfNavHelper.ets` | 书架导航辅助（跳转参数构建） | 1000 | 115 ✅ |
| `common/ui/UiVisibility.ets` | UI 可见性判定（纯函数） | 1000 | 53 ✅ |
| `modules/source-core/src/main/ets/HtmlSanitizer.ets` | HTML 清洗（纯函数） | 1000 | 30 ✅ |
| `modules/source-core/src/main/ets/LocalBookImport.ets` | 本地书导入参数 | 1000 | 13 ✅ |
| `common/source/MockBookSourceEngine.ets` | 设备 UT 的假引擎 | 1000 | 116 ✅ |
| `common/bookshelf/BatchEdit.ets` | 批量编辑选择判定（仅 UT 引用） | 1000 | 21 ✅ |
| `modules/playback-core/src/main/ets/FlipDebounce.ets` | 翻页去抖判定（仅 UT 引用） | 1000 | 12 ✅ |
| `modules/source-core/src/main/ets/QRImport.ets` | 二维码导入解析（未接线） | 1000 | 13 ✅ |
| `common/platform/HttpHelper.ets` | HTTP 请求封装 | 1000 | 158 ✅ |
| `entryability/EntryAbility.ets` | UIAbility 入口 + 崩溃/冻结取证注册 | 1000 | 146 ✅ |
| `abilitystage/MyAbilityStage.ets` | AbilityStage 入口 | 1000 | 91 ✅ |
| `common/source/ArkBookSourceEngine.ets` | 书源四段执行（搜索/书籍信息/目录/正文），ArkTS 实现 | 1000 | 592 ✅ |
| `modules/source-core/src/main/ets/ContentRuleSupport.ets` | 正文规则支持性判定（脚本类/空规则/链接型提示） | 1000 | 88 ✅ |
| `modules/shared-infra/src/main/ets/MemorySlimmer.ets` | 内存预警处置：清 ContentCache/章节缓存/预读队列 | 1000 | 54 ✅ |
| `modules/source-core/src/main/ets/RuleEngineCore.ets` | 规则执行门面：JSONPath/模板/正则链/URL（DOM 与选择器已外提） | 1000 | 431 ✅ |
| `modules/playback-core/src/main/ets/TTSProgressFlow.ets` | TTS 进度与预算纯函数（可离线单测） | 1000 | 62 ✅ |
| `modules/playback-adapter/src/main/ets/TTSListenerFactory.ets` | TTS 回调监听器装配（reqId 闸门 + 分派 + PCM 转发） | 1000 | 136 ✅ |
| `modules/source-core/src/main/ets/SwitchPanelFlow.ets` | 换源面板行可见性策略（纯函数） | 1000 | 55 ✅ |
| `modules/source-core/src/main/ets/SwitchPanelBatch.ets` | 换源面板逐源回调的攒批缓冲与按 url 写回 | 1000 | 56 ✅ |
| `pages/components/SourceHelpDialog.ets` | 书源帮助弹窗 | 1000 | 107 ✅ |
| `modules/source-core/src/main/ets/JsExprFlow.ets` | 受限表达式公共门面 + java.ajax 预取缓存 | 1000 | 19 ✅ |
| `modules/source-core/src/main/ets/JsExprTypes.ets` | 受限表达式共享类型（AST/Token/上下文） | 1000 | 58 ✅ |
| `modules/source-core/src/main/ets/JsExprSyntax.ets` | 受限表达式词法与递归下降语法 | 1000 | 401 ✅ |
| `modules/source-core/src/main/ets/JsExprRuntime.ets` | 受限表达式运行时环境与白名单内置函数 | 1000 | 187 ✅ |
| `modules/source-core/src/main/ets/JsExprEval.ets` | 受限表达式 AST 求值与语句执行 | 1000 | 356 ✅ |
| `modules/source-core/src/main/ets/HtmlDom.ets` | 轻量 HTML 解析与文本/HTML 序列化 | 1000 | 258 ✅ |
| `modules/source-core/src/main/ets/CssSelector.ets` | CSS 选择器解析与匹配 | 1000 | 275 ✅ |
| `common/ui/LazyArray.ets` | LazyForEach 通用数据源（大列表） | 1000 | 49 ✅ |
| `modules/shared-infra/src/main/ets/TimerRegistry.ets` | 按名称管理 setTimeout/setInterval，页面销毁或服务关闭统一 cancelAll | 1000 | 47 ✅ |
| `modules/playback-adapter/src/main/ets/TTSWatchdog.ets` | startWatchdog（后台冻结不武装）+ 进度看门狗计时与预算判断，恢复动作由 TTSManager 注入 + 合成在途/等网期间顺延哑死判定 | 1000 | 148 ✅ |
| `modules/playback-adapter/src/main/ets/TTSEngineFactory.ets` | 系统 TTS 引擎创建参数与错误日志 | 1000 | 25 ✅ |
| `modules/playback-core/src/main/ets/SpeechUnits.ets` | 段落单元还原（取消切段：整段一请求，跨页残段合并、末段归属结束页；纯符号与单字母不进队列） | 1000 | 195 ✅ |
| `modules/playback-core/src/main/ets/TTSPreloadBuffer.ets` | 下一页预加载缓冲与 token 校验 | 1000 | 68 ✅ |
| `modules/shared-infra/Index.ets` | HAR 对外出口（只 re-export） | 1000 | 15 ✅ |
| `modules/playback-core/Index.ets` | HAR 对外出口（只 re-export） | 1000 | 19 ✅ |
| `modules/source-core/Index.ets` | HAR 对外出口（只 re-export） | 1000 | 28 ✅ |
| `modules/playback-adapter/Index.ets` | HAR 对外出口（只 re-export） | 1000 | 7 ✅ |
| `modules/reader-core/src/main/ets/ReaderLayoutFlow.ets` | 纯函数/阅读域逻辑 | 1000 | 81 ✅ |
| `modules/reader-core/Index.ets` | HAR 对外出口（只 re-export） | 1000 | 8 ✅ |
| `modules/playback-core/src/main/ets/OnlineTtsFlow.ets` | 在线语音纯逻辑：配置（主/备地址 + 各自访问密码 + 请求超时）/URL 归一化/请求体/按端点取 Bearer 头/音色风格表/参数夹取/超时夹取/摘要文本/错误码/mp3 头判定 + 网络类错误与等网退避 + 端点故障切换状态机（含立即 flip） | 1000 | 576 ✅ |
| `modules/playback-core/src/main/ets/OnlineRequestTrace.ets` | 在线请求记录：序号/时刻/端点/字数/耗时/结果环形缓冲 + 设置页文案 | 1000 | 108 ✅ |
| `modules/playback-adapter/src/main/ets/OnlineTtsEngine.ets` | 在线语音引擎：POST 整段 mp3 + 只读 fd fdSrc 播放 + 预取缓存 + 下一段预备播放器 + 配置代次 + 并发调度/失败重试 + 切网掐断作废在途请求 + 当前段优先占槽 + 通路失败直交等网 + 主备端点切换 + 请求级记录 + 按端点取 Bearer 密码（401/403 不原地重试但 flip 换端）+ 可设置请求超时 + 等网重发主备交替 | 1000 | 903 ✅ |
| `modules/playback-adapter/src/main/ets/TtsOnlineBridge.ets` | 在线通道装配：读配置（含备用地址与密码/超时）/建引擎/回调转发/系统与在线模式切换 + 合成在途顺延 + 续读复用引擎 + 等网重发换端 | 1000 | 232 ✅ |
| `pages/OnlineTtsSettingPage.ets` | 在线语音设置页（音色/风格/语速/音调/音量/预取 + 试听 + 主备服务地址 + 主备各自访问密码 + 请求超时 + 接口请求记录） | 1000 | 355 ✅ |
| `pages/ThemeSettingPage.ets` | 主题设置页（四套预设 + 自定义背景/字色 + 实时预览） | 1000 | 178 ✅ |
| `common/ui/ThemeSetting.ets` | 主题配置读写（Storage 持久化 + AppStorage 发布 + 系统色模式） | 1000 | 69 ✅ |
| `modules/shared-infra/src/main/ets/ThemeSpec.ets` | 主题色板纯逻辑（预设/自定义派生/配置归一化） | 1000 | 220 ✅ |
| `modules/shared-infra/src/main/ets/ConfigBackup.ets` | 配置备份纯逻辑（键过滤/文件命名/滚动保留/严格校验/书架与在线语音摘要） | 450 | 143 ✅ |
| `common/platform/ConfigBackupIO.ets` | 配置备份 IO：自动备份/导出/导入/恢复 + 刷主题/书源/书架/在线语音 | 450 | 233 ✅ |
| `pages/BackupSettingPage.ets` | 备份设置页：自动开关、本地列表、立即备份、导入导出 | 800 | 199 ✅ |
| `pages/AboutPage.ets` | 关于页：应用身份 + 隐私政策/问题反馈/仓库/许可入口 + 来源声明 | 800 | 140 ✅ |
| `pages/PrivacyPage.ets` | 隐私政策页（单 Text 渲染分节正文 + 生效日期） | 800 | 49 ✅ |
| `pages/FeedbackPage.ets` | 问题反馈页：脱敏诊断卡 + 复制/导出日志/跳转 Issues | 800 | 192 ✅ |
<!-- END:LINE-TABLE -->

**合计**：138 个 `.ets` / 21625 行（`find entry/src/main/ets modules -name "*.ets" -not -name "BuildProfile.ets" -exec cat {} + | wc -l`）。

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
# 期望：数据源 docs/architecture/line-counts.md；109 行可对账；0 ✗ / 0 ⚠
```

---

## 4. 存量超限登记（只登记，不属本次文档治理范围）

> 用列表而非表格：校验器会把「首列以 .ets 结尾的表格行」一律当成行数表数据行来对账，登记表混进去会污染解析结果。


> 已移出登记：`common/source/BookSourceEngine.ets`（L4 后 55 行门面，不再超限）；`BridgeProtocol`（已删除）；
> `common/source/SwitchSourceManager.ets`（2026-11-26 拆出 `SwitchSourceFlow` / `SwitchRefreshFlow` 后 577 行，落回 600 以内）。




















