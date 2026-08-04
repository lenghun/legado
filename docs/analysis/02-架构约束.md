# 代码架构约束

> AI Agent 修改代码前必读。违反任何约束 = 代码不合格。

---

## 一、分层架构

```
UI 层 (pages/)              → 薄组件，只调 Manager，不直接操作 Storage/fileIo
  ↓ 调用
业务层 (common/*Manager.ets)  → 单例模式，封装所有业务逻辑
  ↓ 依赖
纯函数层 (common/*Flow.ets)   → 无副作用，可独立测试
  ↓ 依赖
基础设施层 (common/Storage, bridge.html) → preferences 封装、WebView JS 引擎
```

**禁止反向依赖**：Manager 不导入 page，Storage 不导入 Manager，纯函数不导入 Manager。

### 文件职责与行数上限

| 文件                      | 职责                         | 上限  | 当前    |
| ----------------------- | -------------------------- | --- | ----- |
| **pages/**              |                            |     |       |
| MainPage.ets            | Tab 导航 + WebView 初始化       | 120 | 94 ✅ |
| BookshelfView.ets       | 书架 UI + 搜索 + 本地导入          | 380 | 352 ✅ |
| pages/components/SearchResultsList.ets | 搜索结果列表子组件（从 BookshelfView 提取） | 100 | 76 ✅ |
| pages/components/ChapterListItems.ets | 章节列表子组件（从 ChapterListPage 提取） | 60 | 32 ✅ |
| SourceView.ets          | 书源管理 UI + 导入 + 校验          | 380 | 324 ✅ |
| ReaderPage.ets          | 阅读 + TTS + 翻页 + 换源面板 + 异步章节加载 | 800 | 796 ✅ |
| ChapterListPage.ets     | 章节目录（薄查看器，UX重构后不做加载）       | 200 | 96 ✅  |
| SettingsView.ets        | 设置 + 缓存 + 自测 + 测试书         | 200 | 69 ✅ |
| pages/components/ProgressBar.ets | 顶部 2px 进度细条（不确定进度，脉动动画） | 50 | 30 ✅ |
| **common/ Managers**    |                            |     |       |
| BookSourceManager.ets   | 书源解析 + 导入 + 校验             | 250 | 232 ✅ |
| BookSourceEngine.ets    | WebView bridge + HTTP + 执行 | 350 | 345 ✅ |
| TTSManager.ets          | TTS 引擎 + 分块 + 状态机          | 360 | 306 ✅ |
| BookshelfManager.ets    | 书架 CRUD + 多源 + 位置          | 200 | 173 ✅ |
| ContentCache.ets        | LRU 缓存 + 防抖 + 命中率统计          | 140 | 139 ✅ |
| LocalBookManager.ets    | TXT 解析 + 文件存储              | 200 | 131 ✅ |
| AVSessionManager.ets    | 锁屏 + 后台 + 通知栏              | 200 | 200 ✅ |
| SwitchSourceManager.ets | 换源逻辑                       | 120 | 103 ✅ |
| Storage.ets             | preferences + 文件           | 110 | 104 ✅ |
| SelfTest.ets            | 设备端自测                      | 不限  | 525   |
| **common/ 纯函数 + 辅助**        |                            |     |       |
| AlertDialogHelper.ets   | AlertDialog.show 统一封装（从 3 个 UI 文件提取） | 60 | 34 ✅ |
| Pagination.ets          | paginate() 分页              | 80  | 78 ✅ |
| ReadingFlow.ets         | TTS决策 + 翻页决策 + 睡眠定时状态机      | 80  | 66 ✅ |
| AVSessionFlow.ets       | AVSession决策                | 60  | 25 ✅ |
| SearchSort.ets          | 搜索四级排序 + makeSearchKey 去重   | 80  | 77 ✅ |
| TxtParser.ets           | TXT 章节解析（组合正则）              | 100 | 84 ✅ |
| ChapterMatch.ets        | 章节按名匹配（从 SwitchSourceManager 提取） | 60  | 18 ✅ |
| TTSChunker.ets          | TTS 分块 + 参数构建 + PCM 时长（纯函数，从 TTSManager 提取） | 100 | 78 ✅ |
| TTSAudioHelper.ets      | AudioRenderer 创建（从 TTSManager 提取） | 60 | 36 ✅ |
| BridgeProtocol.ets      | bridge:// URL 路由 + 查询解析（纯函数，从 BookSourceEngine 提取） | 60 | 38 ✅ |
| SourceParser.ets        | 书源代码解析（纯函数，从 BookSourceManager 提取） | 60 | 42 ✅ |
| ChapterLoader.ets       | 章节加载验证逻辑（从 ChapterListPage 提取） | 60  | 49 ✅ |
| ChapterListLoader.ets   | 章节列表加载（含自动换源回退 + 预加载，从 ChapterListPage/ReaderPage 提取） | 150 | 138 ✅ |

> **拆分原则**：纯逻辑文件 >250 行必须拆分。UI 文件允许到 800（ReaderPage 例外）。高度内聚的文件（BookSourceEngine/TTSManager）不超过 360。
>
> 2026-08-02 第三轮拆分：所有超标文件已降至上限以内。TTSManager 446→303（提取 TTSChunker + TTSAudioHelper），BookSourceEngine 371→346（提取 BridgeProtocol），BookSourceManager 262→232（提取 SourceParser + 修复重复 BookSource 接口），ChapterListPage 250→179（提取 ChapterLoader + ChapterListItems 子组件），MainPage 128→94（简化 onUrlLoadIntercept + 压缩 aboutToAppear）。ContentCache 修复 tocs 无淘汰内存泄漏（+MAX_TOCS=50 LRU）。
>
> 2026-08-03 第四轮质量加固：AlertDialogHelper.ets 提取（SourceView 377→324, BookshelfView 379→346, SettingsView 81→69）。行数表全量刷新。ContentCache 142→139（saveTimerId 移入字段块 + 注释压缩）。ChapterLoader 提取 validateChapterResult 纯函数（44→49）。TTSAudioHelper 提取 buildAudioRendererOptions 纯函数（31→36）。
>
> 2026-08-03 UX 架构重构：ReaderPage 改为入口页面（异步加载章节列表），BookshelfView 直接路由到 ReaderPage（不经 ChapterListPage），ChapterListPage 简化为薄查看器（router.back + onPageShow）。新增 ChapterListLoader.ets（loadChapterListWithFallback + fetchChapterListForSource + preloadAdjacentChapters）+ ProgressBar.ets（2px 脉动进度条）。ReaderPage 加 isAlive 取消机制 + onPageShow 章节跳转 + 错误覆盖层（重试+换源）。ChapterListPage 230→96，ReaderPage 799→795。

---

## 二、ArkTS 严格模式约束

| 约束                       | 说明                                                                   | 正确写法                               |
| ------------------------ | -------------------------------------------------------------------- | ---------------------------------- |
| 禁止 `any`                 | 用具体 interface 或 `Record<string, Object>`                             | `Record<string, Object>`           |
| 禁止 `unknown`             | 同上                                                                   | 同上                                 |
| 禁止 `delete`              | 用 filter/reassign                                                    | `arr = arr.filter(x => x !== val)` |
| 禁止 `Set`                 | 用数组 + includes/push（项目约定，优先可序列化的数组）                                  | `arr.includes(x)`                  |
| `Map` 允许                 | ArkTS 严格模式支持 Map，已用于 BookSourceEngine/LocalBookManager/BookshelfView | `Map<K, V>`                        |
| 对象字面量必须有 interface       | `{ name: 'x' }` 需 `interface { name: string }`                       | 先定义 interface                      |
| 禁止解构声明                   | `const { a, b } = obj`                                               | `const r = obj; const a = r.a`     |
| 禁止 `as any`/`@ts-ignore` | 永远不允许                                                                | 用正确类型                              |
| 空 catch 禁止               | `catch {}`                                                           | `catch (e) { hilog.error(...) }`   |
| 数组字面量需类型推断               | `[{}]` 需 `[{} as Record<string, Object>]`                            | 用 `as Type[]` 或显式 interface        |

---

## 三、单例模式与初始化顺序

所有 Manager 用 `getInstance()` 单例：

```typescript
export class XxxManager {
  private static instance: XxxManager | null = null;
  private constructor() {}
  static getInstance(): XxxManager {
    if (!XxxManager.instance) { XxxManager.instance = new XxxManager(); }
    return XxxManager.instance;
  }
}
```

**初始化顺序**（MainPage.aboutToAppear）：

**同步步骤（顺序不可变，前一步完成后才进下一步）：**

1. `Storage.init(ctx)` — 必须最先，其他 Manager 依赖它
2. `LocalBookManager.init(ctx)` — 需要 filesDir
3. `BookSourceManager.load()` — 从文件加载书源
4. `BookshelfManager.load()` — 从 preferences 加载书架
5. `ContentCache.load()` — 从文件加载缓存

**异步步骤（fire-and-forget，不阻塞 UI，相对顺序按代码书写顺序）：**

6. `window.getLastWindow` — 获取状态栏高度（非阻塞）
7. `AVSessionManager.init(ctx)` — 创建 AVSession + 注册回调
8. `BookSourceManager.checkAllSources()` — 仅当已有书源时触发，完成后 refreshTrigger++
9. `TTSManager.init()` — TTS 引擎初始化

---

## 四、颜色约束

```
背景        #000000  (纯黑 OLED)
卡片/列表项  #121212
按钮        #1E1E1E
底栏        #0A0A0A
边框/分隔线  #1A1A1A
文字主色    #e0e0e0
文字次色    #888888
文字弱色    #666666
强调蓝      #64b5f6
删除红      #ef5350
```

**禁止引入新颜色。** 如需新色值，先在此文档登记。

---

## 五、组件数据加载约束

| 约束                                      | 说明                              |
| --------------------------------------- | ------------------------------- |
| 子组件在自身 `aboutToAppear` 中加载数据            | 不能依赖父组件 `@Prop @Watch` 作为首次加载时机 |
| `@Prop @Watch refreshTrigger` 仅用于后续刷新   | 如书源检测完成、Tab 切换后                 |
| 父组件 `aboutToAppear` 中的 `await` 不阻塞子组件首屏 | 子组件在 await 期间就创建了               |

**违反症状**：App 启动后书架/书源/设置页空白，等数秒后数据才出现。

---

## 六、WebView Bridge 约束

| 约束                       | 说明                                   |
| ------------------------ | ------------------------------------ |
| WebView 1x1 像素           | 隐藏，仅作 JS 执行环境                        |
| URL 拦截通信                 | `bridge://` 协议，`javaScriptProxy` 不可用 |
| bridge.html 在 `rawfile/` | 不可移到其他位置                             |
| HTTP 头过滤                 | Origin/Referer/Host 必须过滤             |
| 请求 ID                    | bridge 返回结果必须带请求 ID 匹配               |
| Engine init 超时 10s       | bridge 加载需要 ~2-3s，3s 超时会误判失败         |

---

## 七、TTS 回调约束（实测确认，不可违反）

### 回调模型（playType:0 = 仅合成，PCM 经 onData 交给 AudioRenderer 播放）

| 回调               | 触发时机              | 次数       | 处理                          |
| ---------------- | ----------------- | -------- | --------------------------- |
| `onStart`        | 音频开始播放            | 1次/chunk | 更新高亮（`lastStartTime=now` + `notifyState`） |
| `onData`         | PCM 数据就绪          | N次/chunk | `audioRenderer.write` + `pcmBytesWritten += byteLength` |
| `onComplete`     | **合成完成**（PCM 全部交付） | **1次**   | `synthesisDone=true` + 估算播放时长 + `setTimeout(durationMs)` 推进 |
| `onStop`         | `engine.stop()` 后 | 1次       | 仅 informational，不修改状态       |
| `onError`        | 合成/播放出错           | 1次       | 跳过当前 chunk                  |

> **完整语义详见 `docs/design/06-tts-design.md`**。下表为关键规则摘要。

### 关键规则

1. `playType: 0`（仅合成）— `onComplete` **仅触发一次** = 合成完成（非播放完成）
2. **估算播放时长** — `estimatePcmDurationMs(pcmBytesWritten)` = `ceil(bytes/32) + 200ms`（16000Hz/1ch/S16LE = 32 bytes/ms）
3. **估算 + 兜底双保险** — 主定时器 `setTimeout(durationMs)` + `handleAudioStateChange(STATE_STOPPED)` 100ms 兜底
4. `onComplete` 去重：`lastCompletedReqId` + `reqId !== this.requestId` 双守卫防重复处理
5. 引擎 `stop()` 后需 ~200ms 恢复（`ENGINE_RECOVERY_MS`，集中化在 `speakCurrentChunk`）
6. `queueMode: 0`（FLUSH）— 每次 speak 替换当前
7. `pause()` 用 `audioRenderer.stop()` 不用 `pause()` — 清空 PCM 缓冲，立即静音

### 高亮同步

- 高亮**只在 `onStart` 回调中更新**（音频实际开始时）
- **不能在 `doSpeak()` 中调 `notifyState()`**
- 每段单独一个 chunk → `onStart` 按段触发 → 高亮逐段移动
- `splitText` 必须保持每段一个 chunk

### 决策逻辑已提取为纯函数

- `ReadingFlow.ets` → `shouldAdvanceOnComplete()` — 判断是否推进
- `ReadingFlow.ets` → `getNextReadingTarget()` — 判断翻页/切章/读完

---

## 八、AVSession 约束

### 通知栏控制映射

| 通知栏按钮  | AVSession 事件   | App 行为                              |
| ------ | -------------- | ----------------------------------- |
| ▶️ 播放  | `play`         | `tts.resume()` + `setPlaying(true)` |
| ⏸️ 暂停  | `pause`        | `tts.pause()` + `setPlaying(false)` |
| ⏭️ 下一首 | `playNext`     | 下一**章节**（不是下一段落）                    |
| ⏮️ 上一首 | `playPrevious` | 上一**章节**                            |
| ⏹️ 停止  | `stop`         | 切换暂停/继续 + `setPlaying(同步)`          |

### 关键规则

1. `setAVPlaybackState` 必须包含 `position{elapsedTime,updateTime}` + `speed` + `bufferedTime` + `loopMode`
2. `setAVMetadata` 必须包含 `duration`（TTS 用 -1 = 未知时长）
3. metadata + playbackState 必须在 `activate()` **之前**设置
4. 暂停时**不调** `stopBackground()` — 通知栏常驻
5. 章节切换后必须调 `updateAVSession()` 更新通知栏显示的章节名
6. `stop` 回调必须同步 `setPlaying()` 状态

### 决策逻辑已提取为纯函数

- `AVSessionFlow.ets` → `shouldStopBackground()` / `shouldRollbackToPause()` / `stopButtonAction()` / `shouldUpdateMetadata()`

---

## 九、数据持久化约束

| 数据     | 存储方式                          | Key/路径                              |
| ------ | ----------------------------- | ----------------------------------- |
| 书源     | 文件 (Storage.putFile)          | `sources.json`                      |
| 书架     | 文件 (Storage.putFile)          | `bookshelf.json`                    |
| 缓存章节   | 文件 (Storage.putFile)          | `cache_chapters.json`               |
| 缓存目录   | 文件 (Storage.putFile)          | `cache_tocs.json`                   |
| TTS 速度 | preferences (Storage.put/get) | `tts_speed`                         |
| 本地书    | 文件 (fileIo)                   | `${filesDir}/local_${bookKey}.json` |

**preferences 限制**：单条 value 不宜超 100KB。大文件用 `putFile/getFile`。

**openSync 后必须 try/finally closeSync**（防 fd 泄漏）。

---

## 十、搜索约束

- 搜索用 batch 10 并发（不是全量 Promise.all）
- 每批完成后 `this.searchResults = [...]` 重新赋值触发 ArkUI 重渲染
- 单源超时 5s
- 搜索按钮点击后应收键盘（ArkUI `@State` 在 async 闭包中不触发重渲染，用 batch 重新赋值替代流式）

---

## 十一、书源导入约束

- 合集 URL 返回 `{"sources":[{name,url,downloadUrl}]}` 格式
- 每个 item 的 `downloadUrl` 指向真正的 JS 书源代码
- `importFromUrl` 检测 `downloadUrl` → `fetchUrl` 下载 JS 代码 → `parseSourceCode` 解析
- `parseSourceCode` 支持 3 种格式：`bookSourceName`/`bookSourceUrl`（Legado）、`name`/`url`（合集元数据）、`@name`/`@url`（Tauri JS）
- `checkSource` guard：JSON 元数据（无 `@name`/`function`）不当代码执行
- 导入进度通过 `onImportProgress` 回调通知 UI

---

## 十二、纯函数提取规则

**规则：private 逻辑要测 → 提取为纯函数 → 测试调用纯函数**

| 已提取的纯函数                              | 来源                            | 文件                      |
| ------------------------------------ | ----------------------------- | ----------------------- |
| `paginate()`                         | ReaderPage.buildPages         | Pagination.ets          |
| `shouldAdvanceOnComplete()`          | TTSManager.onComplete         | ReadingFlow.ets         |
| `getNextReadingTarget()`             | ReaderPage.handlePageComplete | ReadingFlow.ets         |
| `stopButtonAction()`                 | AVSessionManager.stop         | AVSessionFlow.ets       |
| `shouldUpdateMetadata()`             | ReaderPage.loadContent        | AVSessionFlow.ets       |
| `shouldStopBackground()`             | AVSessionManager.setPlaying   | AVSessionFlow.ets       |
| `shouldRollbackToPause()`            | AVSessionManager.setPlaying   | AVSessionFlow.ets       |
| `SwitchSourceManager.buildOptions()` | ReaderPage.openSwitchPanel    | SwitchSourceManager.ets |
| `splitTextIntoChunks()`              | TTSManager.splitText          | TTSChunker.ets          |
| `hardSplit()`                        | TTSManager.hardSplit          | TTSChunker.ets          |
| `getParagraphIdx()`                  | TTSManager.getCurrentParagraphIdx | TTSChunker.ets       |
| `buildSpeakParams()`                 | TTSManager.doSpeak            | TTSChunker.ets          |
| `estimatePcmDurationMs()`            | TTSManager.onComplete         | TTSChunker.ets          |
| `classifyBridgeUrl()`                | BookSourceEngine.handleUrl    | BridgeProtocol.ets      |
| `parseBridgeId()`                    | BookSourceEngine.parseBridgeId | BridgeProtocol.ets     |
| `parseBridgeData()`                  | BookSourceEngine.parseBridgeData | BridgeProtocol.ets   |
| `parseSourceCode()`                  | BookSourceManager.parseSourceCode | SourceParser.ets    |
| `createAudiobookRenderer()`          | TTSManager.init               | TTSAudioHelper.ets      |
| `buildAudioRendererOptions()`         | TTSAudioHelper.createAudiobookRenderer | TTSAudioHelper.ets |
| `verifyAndLoadChapters()`            | ChapterListPage.tryLoadFromSource | ChapterLoader.ets   |
| `validateChapterResult()`             | ChapterLoader.verifyAndLoadChapters | ChapterLoader.ets |
| `loadChapterListWithFallback()`      | ChapterListPage.loadChapters + ReaderPage.loadChapterList | ChapterListLoader.ets |
| `fetchChapterListForSource()`        | ReaderPage.switchSource         | ChapterListLoader.ets |
| `preloadAdjacentChapters()`          | ReaderPage.preloadAdjacent      | ChapterListLoader.ets |

---

## 十三、AI 可读性约束

| 约束               | 说明                                 |
| ---------------- | ---------------------------------- |
| 每个 Manager 有顶部注释 | 说明职责和用法                            |
| 每个 public 方法有注释  | 说明参数、返回值、副作用                       |
| 复杂逻辑有行内注释        | 解释 why，不是 what                     |
| 常量用 const 声明     | 大写命名：`MAX_CHUNK_LENGTH`            |
| 接口名以行为命名         | `BookshelfItem` 非 `IBookshelfItem` |
| 日志标签统一           | A09901-A09905 对应各模块                |
| 避免超过 3 层嵌套       | 提取子方法                              |
| `ponytail:` 注释   | 标记有意简化，解释 ceiling 和升级路径            |
