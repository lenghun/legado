# Oracle 第一轮代码检视报告

> **检视时间**: 2026-07-08  
> **检视范围**: 听书 App 关键路径（书源导入 → 搜索 → bookInfo → chapterList → chapterContent → TTS 朗读）  
> **检视文件**: BookSourceEngine.ets, TTSManager.ets, BookshelfManager.ets, Storage.ets, SearchPage.ets, ChapterListPage.ets, ReaderPage.ets, bridge.html  
> **检视目的**: 发现 bug、逻辑错误、边界缺失。不修复，只报告。

---

## CRITICAL Issues (6)

### [CRITICAL-1] 并发请求 ID 错位 — 并行搜索结果送错 caller

**位置**: `BookSourceEngine.ets:214-230` + `bridge.html:89-91,310`

**问题**: bridge 返回结果通过 `bridge://result?<encoded_result>` 不带 request ID。`onExecuteResult`/`onExecuteError` 查找 `this.pendingRequests.get(this.requestId)` — 全局计数器，而非按结果查找。`doSearch`（`SearchPage.ets:228`）通过 `Promise.all` 并行搜索所有源。3 个源同时飞行（id 1,2,3; `this.requestId=3`），source-1 的结果会 resolve pendingRequest[3]（错误的 caller），而 source-1 自己的 promise 挂起直到 30s 超时。**多源搜索从根本上坏了。**

**修复**: 在 `bridge://result?id=<id>&data=<encoded>` URL 中包含 id。在 `onExecuteResult`/`onExecuteError` 中解析 id，查找 `pendingRequests.get(id)` 而非 `pendingRequests.get(this.requestId)`。

---

### [CRITICAL-2] onStop 无条件清 isPlaying — TTS 在 next/prev/speed 切换后静默死亡

**位置**: `TTSManager.ets:91-95`

**问题**: `onStop` 设置 `this.isPlaying = false` 不检查 reqId。当 `next()`/`previous()`/`setSpeed()` 调用 `engine.stop()` 然后立即开始新块（新 `requestId`），旧请求的 `onStop` **异步**触发并设置 `isPlaying = false`，而新块正在播放。结果：TTS 在播放但状态显示停止 — UI 显示错误按钮，`onChunkComplete` 不推进（line 182 检查 `this.isPlaying`），自动续播中断。

**修复**: 在 `onStop` 中，用 `if (reqId === this.requestId)` 守卫后再设置 `isPlaying = false`。

---

### [CRITICAL-3] BookshelfManager.load() 从未被调用 — 书架持久化失效

**位置**: `SearchPage.ets:33-54`

**问题**: `aboutToAppear` 调用 `Storage.init()`, `engine.loadSources()`, `refreshBookshelf()` — 但 `refreshBookshelf()` 调用 `getBookshelf()` 返回 `this.items`（仍为字段初始化的 `[]`）。`BookshelfManager.load()` 存在（line 38）但**从未在任何地方调用**。会话 A 保存的书在会话 B 消失。

**修复**: 在 `aboutToAppear` 中 `Storage.init()` 之后添加 `BookshelfManager.getInstance().load();`。

---

### [CRITICAL-4] openBook 传错源码给 ChapterListPage

**位置**: `SearchPage.ets:293`

**问题**: 方法正确从 `resultSourceMap` 解析 `sourceCode`（line 270-273）并保存到书架（line 279）。但 line 293 的路由参数硬编码 `this.sources[0].code` 而非使用解析的 `sourceCode` 变量。如果书由 source #2 找到，ChapterListPage 收到 source #1 的代码 — `bookInfo`/`chapterList`/`chapterContent` 全部针对错误源执行 — 失败或错误数据。

**修复**: 将 line 293 改为 `'sourceCode': sourceCode`。

---

### [CRITICAL-5] autoTest 每次启动都跑 — 生产环境影响

**位置**: `SearchPage.ets:53,56-79`

**问题**: `autoTest()` 从 `aboutToAppear` 无条件调用。4s 后搜索「斗破苍穹」，调用 `bookInfo`, `chapterList` — **每次启动**。浪费流量/电量，污染日志，且其 `execute()` 调用与用户搜索竞争损坏的 request-ID bridge（CRITICAL-1），用户在头 ~34s 内搜索很可能互相干扰。

**修复**: 用 debug 标志门控（如 `if (DEBUG) this.autoTest()`）或完全移除。

---

### [CRITICAL-6] onUrlLoadIntercept 读 e.data — 字段名错误，整个 bridge 失效

**位置**: `SearchPage.ets:98`

**问题**: 标准 HarmonyOS ArkWeb `WebResourceRequest` 接口暴露 URL 为 `requestUrl`，不是 `data`。如果 `e.data` 是 `undefined`，`${e.data}` 产生字符串 `"undefined"`，不以 `bridge://` 开头 — `handleUrl` 从不被调用 — **没有 bridge 消息被拦截** — 所有搜索 30s 超时。（autoTest 的 error catch 会将其掩盖为静默超时。）

**修复**: 确认 SDK 版本的正确字段名。标准 API: `const url: string = e.requestUrl;`。

---

## MODERATE Issues (14)

### [MODERATE-1] resolveInWebView 手动转义脆弱

**位置**: `BookSourceEngine.ets:200-205`

**问题**: 只转义 `\`, `'`, `\n`, `\r`。不转义 null 字节、U+2028/U+2029（JS 行分隔符）或其他控制字符。嵌入在单引号 JS 字符串字面量中的网页 HTML 可能静默破坏 `runJavaScript` 调用。

**修复**: 使用 `JSON.stringify(result)` 产生正确转义的双引号字符串。

---

### [MODERATE-2] httpBatchGet 无 .catch() — 异常时 JS 请求永久挂起

**位置**: `BookSourceEngine.ets:169-174,180-182`

**问题**: 如果 `JSON.parse(args[0])` 抛出（line 170），外层 `try/catch`（line 180）记录错误但从不调用 `resolveInWebView(id, '')`。JS `_pending[id]` promise 永不 resolve。switch 中 resolve 调用前的任何异常同样。

**修复**: 给 httpBatchGet promise 链加 `.catch`，外层 catch 中尝试 `this.resolveInWebView(id, '')` 作为兜底。

---

### [MODERATE-3] splitText 不处理超长段落

**位置**: `TTSManager.ets:132-148`

**问题**: 如果单个段落超过 8000 字，它成为自己的块且可能 8000+ 字 — 可能超过 10000 字 `speak()` 限制，导致 TTS 失败。

**修复**: 加硬切分兜底：如果 `segment.length > MAX_CHUNK_LENGTH`，按句子或字符边界分割。

---

### [MODERATE-4] TTS onError 静默停播 — 无恢复无推进

**位置**: `TTSManager.ets:99-103`

**问题**: 出错时 `isPlaying = false` 并通知状态，但 `chapterCompleteCallback` 从不调用。自动续播永久停滞。用户看到播放按钮但无错误提示。

**修复**: 重试当前块、跳到下一块、或调用 `chapterCompleteCallback` 让 UI 决定。

---

### [MODERATE-5] resume() 从头重播当前块

**位置**: `TTSManager.ets`

**问题**: `resume()` 重新调用 `speak()` 传入当前块文本，从头开始播放而非从暂停位置续播。

**修复**: 如果需要断点续播，需跟踪播放偏移。当前行为可接受但体验不佳。

---

### [MODERATE-6] Storage save() 不 await flush() — 快速退出可能丢数据

**位置**: `Storage.ets` / `BookshelfManager.ets`

**问题**: `put()` await `flush()`（磁盘持久化），但 `save()`/`saveSources()` 是同步 `void` 方法不 await。如果 App 在 `addBook()` 或 `updatePosition()` 后快速退出，flush 可能未完成 — 跨会话丢数据。

**修复**: 使 `save()`/`saveSources()` 异步并 await `put()`，或调用 `flushSync()`。

---

### [MODERATE-7] resultSourceMap 从不清空 — 跨搜索的过期源映射

**位置**: `SearchPage.ets:31`

**问题**: 每次搜索添加条目但无删除。如果同一 `bookUrl` 在后续搜索中来自不同源，`openBook` 使用第一次搜索的过期映射。

**修复**: 在 `doSearch()` 开头清空 `this.resultSourceMap`。

---

### [MODERATE-8] ChapterListPage 参数为 null 时显示无限 spinner

**位置**: `ChapterListPage.ets:23-29`

**问题**: 如果 `router.getParams()` 返回 null，`this.params` 保持空且 `loadChapters()` 从不调用。`loading` 默认 `true` 且永不设 `false` — 永久 spinner，无错误提示。

**修复**: 在 `else` 分支设置 `this.loading = false` 和 `this.errorMsg = '参数错误'`。

---

### [MODERATE-9] 章节内容为空时自动续播停滞

**位置**: `ReaderPage.ets:78-80`

**问题**: `handleChapterComplete` 设置 `autoContinue = true` 并调用 `loadContent()`。如果抓取内容为空字符串，`this.content` 为 falsy — `tts.speak()` 从不调用 — `onChapterComplete` 从不触发 — 自动续播卡住。用户看到空白页和播放按钮。

**修复**: 如果内容为空且 `autoContinue` 为 true，自动推进到下一章或显示错误。

---

### [MODERATE-10] TTS 回调在页面销毁时未注销 — handleChapterComplete 可能在已销毁页面触发

**位置**: `ReaderPage.ets:45-50,53-62`

**问题**: `aboutToDisappear` 调用 `tts.pause()` 但不清除 `onChapterComplete` 回调。如果 `onComplete` 在 pause 时已排队，`onChunkComplete` → `chapterCompleteCallback` → `handleChapterComplete` → `loadContent()` 在已销毁页面触发，在不可见页面启动网络请求和 TTS 播放。

**修复**: 在 `aboutToDisappear` 中调用 `this.tts.onChapterComplete(() => {})` 和 `this.tts.onStateChange(() => {})` 清除回调后再 pause。

---

### [MODERATE-11] bridge://result URL 可能超长度限制

**位置**: `BookSourceEngine.ets:310`; `bridge.html:89`

**问题**: 章节内容（10KB+ 文本）或大章节列表被 JSON.stringify 并 encodeURIComponent 进单个 URL。WebView URL 拦截可能施加长度限制（平台相关）。如果超限，iframe 导航静默失败 — 请求 30s 超时。

**修复**: 大结果分块传输，或用替代通道（多次 `runJavaScript` 写入 JS 变量，再用短 URL 信号完成）。

---

### [MODERATE-12] ArkTS 严格模式: JSON.parse 返回值缺少类型 cast

**位置**: `BookSourceEngine.ets:170`

**问题**: `const urls: string[] = JSON.parse(args[0] as string);` — `JSON.parse` 在 ArkTS 中返回 `Object`。赋值给 `string[]` 不显式 cast 可能编译错误。

**修复**: `const urls: string[] = JSON.parse(args[0] as string) as string[];`

---

### [MODERATE-13] fetchUrl 出错返回 '' 而非抛异常 — 错误被静默吞掉

**位置**: `BookSourceEngine.ets:270-272`

**问题**: 网络失败、超时、HTTP 错误都返回空字符串。书源函数收到 `''` 而非错误，调试极困难。`httpGet`/`httpPost` bridge 处理器也 catch 错误并 resolve `''`（line 159,166），JS 侧无法区分「空响应」和「请求失败」。

**修复**: 至少记录区分。考虑 resolve JSON 错误对象 `{"error": true, "message": "..."}`。

---

### [MODERATE-14] init() 3s fallback 即使 bridge 未加载也设 ready=true

**位置**: `BookSourceEngine.ets:98-105`

**问题**: 如果 WebView 加载 `bridge.html` 失败，fallback 强制 `ready=true`。后续 `execute()` 调用继续，`runJavaScript` 在空/未加载页面运行，`_executeSource` 不存在 — JS 抛异常 — `execute` reject 出令人困惑的错误（不是「bridge 未加载」）。

**修复**: 不在 fallback 中强制 `ready=true`。而是 reject `readyPromise` 并给出清晰错误，让 `execute()` 快速失败。

---

## MINOR Issues (7)

### [MINOR-1] doSearch 超时 promise 泄漏 — 10s 定时器不清除

**位置**: `SearchPage.ets:230-234`

每个源的 `setTimeout(() => resolve([]), 10000)` 即使 `engine.search` 先完成也会触发。每次搜索每源泄漏一个 10s 定时器。

**修复**: 存储 timer ID，`engine.search` resolve 时 `clearTimeout`。

---

### [MINOR-2] execute 超时不清理 JS 端 promise

**位置**: `BookSourceEngine.ets:285-289`

30s 超时时，ArkTS pending request 被删除，但 JS `_executeSource` promise 仍在运行。最终 resolve 时结果 iframe 触发 `onExecuteResult` 找不到 pending request — 结果静默丢弃。

**修复**: 可接受。可发 `bridge://cancel?id=<id>` 信号让 JS reject promise，但 YAGNI 除非造成可测量浪费。

---

### [MINOR-3] _executeSource 用 eval 全局作用域 — 书源间函数名冲突

**位置**: `bridge.html:83`

`(0, eval)(sourceCode)` 全局定义函数。两个源定义 `function search()` 则后者覆盖前者。实践中每次 `_executeSource` 同步 eval 并捕获函数引用，异步冲突不大可能。但源代码的顶层副作用可能冲突。

**修复**: 用 IIFE 或 `new Function(sourceCode + '; return ' + functionName)` 隔离作用域。低优先级。

---

### [MINOR-4] JSON.stringify(undefined) 产生 "undefined" 字符串

**位置**: `bridge.html:91`

如果源函数返回 `undefined`，`JSON.stringify(undefined)` 返回 `undefined`（非字符串），`encodeURIComponent(undefined)` 产生 `"undefined"`，ArkTS `JSON.parse("undefined")` 抛异常 — `execute` resolve 为字符串 `"undefined"`。`search` 检查 `Array.isArray` 返回 `[]`，不崩溃但错误被掩盖。

**修复**: 在 `_executeSource` 中处理: `resolve(JSON.stringify(result === undefined ? null : result));`

---

### [MINOR-5] BridgeObject 类疑似死代码

**位置**: `BookSourceEngine.ets:40-64`

`BridgeObject` 被导出并实例化（line 77）但从未作为 `javaScriptProxy` 注册。由于上下文说 `javaScriptProxy` 不可靠，此类可能未使用。

**修复**: 确认未使用则删除，或文档化其用途。

---

### [MINOR-6] onUrlLoadIntercept 回调参数 e 无类型注解

**位置**: `SearchPage.ets:96`

`(e) => {` 无类型标注。ArkTS 严格模式可能要求显式类型为 `WebResourceRequest`。

**修复**: `.onUrlLoadIntercept((e: WebResourceRequest) => { ... })`

---

### [MINOR-7] Header 过滤只覆盖 origin/referer/host — 其他受限头可能导致失败

**位置**: `BookSourceEngine.ets:248`

HarmonyOS HTTP 模块可能也拒绝 `Content-Length`, `Connection`, `Accept-Encoding` 等。如果书源设置这些，请求静默失败（返回 `''`）。

**修复**: 如观察到特定头导致问题，扩展过滤列表。低优先级。

---

## Summary by Review Criterion

| 准则 | 结论 |
|------|------|
| 1. 完整流程能否无错完成？ | **否** — CRITICAL-1 (并行搜索), CRITICAL-4 (错误源), CRITICAL-6 (bridge 字段) 中断路径 |
| 2. 有无竞态/异步问题？ | **有** — CRITICAL-1 (请求 ID), CRITICAL-2 (TTS onStop), MODERATE-10 (已销毁页面回调) |
| 3. ArkTS 严格模式违规？ | MODERATE-12 (缺 cast), MINOR-6 (无类型参数) |
| 4. URL 拦截 bridge 可靠？ | **否** — CRITICAL-1 (无 ID), CRITICAL-6 (错误字段), MODERATE-11 (URL 长度), MODERATE-1 (转义) |
| 5. TTS 自动续播正常？ | **否** — CRITICAL-2 (onStop 竞态), MODERATE-4 (错误停滞), MODERATE-9 (空内容停滞) |
| 6. Null/undefined 访问风险？ | MODERATE-8 (无限 spinner), MODERATE-9 (空内容), MINOR-4 (undefined 返回) |
| 7. Header 过滤正确？ | **是**，对 3 个指定头。MINOR-7 提示其他头可能也需过滤 |
| 8. 书架持久化正常？ | **否** — CRITICAL-3 (load 未调用), MODERATE-6 (flush 未 await) |
| 9. autoTest 影响生产？ | **是** — CRITICAL-5 (每次启动运行，干扰 bridge) |

**#1 优先修复**: CRITICAL-1 + CRITICAL-6 — 没有带请求 ID 的可用 bridge，其他都无意义。修这两个，然后 CRITICAL-2 (TTS 竞态)，再 CRITICAL-3/4/5。
