# 错题本机制

> **规则：同一类问题出现第 2 次时，不再直接修复症状，而是：**
> 
> 1. 溯源根因（为什么反复出现）
> 2. 修复一类问题（不是单个实例）
> 3. 建立防护（UT/集成测试/架构约束）
> 4. 记录在此，防止再次遗漏

---

## 错题 #1：TTS engine.stop() → speak() 时序问题

**出现次数**：4 次（setSpeed / togglePlay / next / previous）

| 第几次 | 位置                | 表现                             | 当时修复                 | 为什么不够          |
| --- | ----------------- | ------------------------------ | -------------------- | -------------- |
| 1   | setSpeed()        | 速度切换后无声音                       | 加 200ms 延迟           | 只修了 setSpeed   |
| 2   | pause()           | onComplete 推进 chunk            | 加 lastCompletedReqId | 只修了 pause      |
| 3   | togglePlay()      | loadContent 的 stop 后 speak 被忽略 | 外部加 200ms 延迟         | 只修了 togglePlay |
| 4   | next()/previous() | 跳转 chunk 后无声音                  | stopAndSpeak 集中化     | ✅ 已修复，见最终修复    |

**根因**：`engine.stop()` 后引擎需 ~200ms 恢复，期间 `speak()` 静默失败。每个调用方独立处理延迟，修一个漏一个。

**最终修复**：集中化 — `speakCurrentChunk()` 统一检测 `lastStopTime`，自动延迟。所有调用方经过此处，不再需要手动延迟。

**防护**：

- ohosTest: `TTSManagerTest` — splitText/clamp/hasContent/getCurrentChunk
- 架构约束: `engine.stop()` 只能在 `pause()` 和 `stopAndSpeak()` 中调用
- 03-mistake-prevention.md 第 2 条

**教训**：发现第 1 次时就应该溯源到"所有 stop→speak 路径"，而不是只修当前实例。

---

## 错题 #2：改代码后不运行测试就声称完成

**出现次数**：3 次

| 第几次 | 场景                 | 后果                             |
| --- | ------------------ | ------------------------------ |
| 1   | SelfTest 33→60 项扩展 | 6 个失败（含 1 个生产 BUG makeBookKey） |
| 2   | TTS 暂停修复           | 自称修复，设备上验证发现没声音                |
| 3   | 代码质量扫描             | 编译通过但未运行 SelfTest 验证           |

**根因**：AI 倾向于"编译通过 = 完成"，跳过设备验证。

**最终修复**：docs/01-workflow.md 阶段 5.3 要求"SelfTest 0 failed"才能声明完成。

**防护**：

- 03-mistake-prevention.md 第 1 条
- docs/01-workflow.md 阶段 5.3（设备端自测）
- ohosTest 框架建立后可自动运行

**教训**：编译 ≠ 测试通过。必须运行测试。

---

## 错题 #3：ArkTS ForEach 需要 @State 数据源

**出现次数**：1 次（但影响大 — 整个阅读页空白）

**场景**：用 `this.getPageParas()` 方法返回数组给 ForEach，ArkTS 不追踪变化，页面空白。

**根因**：ForEach 只响应 @State 变量，不响应方法返回值。

**最终修复**：改为 `@State currentPageParas`，在 `buildPages/flipLeft/flipRight` 中显式更新。

**防护**：

- 03-mistake-prevention.md 第 3 条
- ohosTest: `BookshelfManagerTest` 验证状态变更

**教训**：ArkTS 的响应式系统只追踪 @State，不追踪方法调用。

---

## 错题 #4：fileIo API 不兼容 picker URI

**出现次数**：1 次

**场景**：`fileIo.readTextSync(uri)` 用于 picker URI 时失败。

**根因**：`readTextSync` 只接受文件路径，不接受 picker 返回的 URI。

**最终修复**：用 `openSync` + `readSync` (二进制) + `TextDecoder`。

**防护**：

- 03-mistake-prevention.md 第 4 条
- Storage.getFile() 作为标准参考实现
- ohosTest: `StorageTest` — fileWriteReadRoundtrip

**教训**：HarmonyOS 文件 API 有路径/URI/fd 三种模式，不能混用。

---

## 错题 #5：状态栏高度硬编码

**出现次数**：3 次（MainPage / ReaderPage / ChapterListPage 各 1 次）

**根因**：每加一个新页面就硬编码 `padding({ top: 36 })`，不同设备状态栏高度不同。

**最终修复**：`getWindowAvoidArea(TYPE_SYSTEM)` 动态获取。

**防护**：

- 03-mistake-prevention.md 第 5 条
- 02-architecture-constraints.md: 所有页面必须用动态 statusBarInset

**教训**：布局约束必须通用化，不能逐页面硬编码。

---

## 错题 #6：ContentCache 大数据存 preferences

**出现次数**：1 次

**场景**：100 章缓存（300KB+ JSON）存 preferences，`putSync` 阻塞 + 可能超限。

**根因**：preferences 有大小限制，大数据应用文件存储。

**最终修复**：迁移到 `Storage.putFile/getFile` + 防抖写入。

**防护**：

- 03-mistake-prevention.md 第 6 条
- ohosTest: `ContentCacheTest` — cacheFlushPersistsData / cacheLRUEviction

**教训**：preferences 适合小数据（<1KB），文件适合大数据。

---

## 错题 #7：TTS 声音与高亮不同步（反复修改 5 轮）

**出现次数**：5 次

| 轮次  | 错误假设            | 修复                | 为什么又坏                |
| --- | --------------- | ----------------- | -------------------- |
| 1   | chunk进度∝段落进度    | 按比例映射             | chunk按字符数分，不是按段落数    |
| 2   | 三套坐标系可统一        | ttsStartParaIdx偏移 | 坐标转换复杂且错误            |
| 3   | 多段合一个chunk可行    | 每段一个chunk         | notifyState在speak前调用 |
| 4   | onComplete=播放完成 | 直接推进              | 实际是合成完成，音频还在播        |
| 5   | 估算播放时间          | textLen/3.5延迟     | 估算不准，且没有验证手段         |

**根因**：HarmonyOS TTS 引擎的回调语义从未被文档化。不知道 `onComplete` 触发两次（合成+播放），不知道第一次不代表播放完成。

**最终修复（第6轮，根因修复）**：

1. `onComplete` 触发两次：第一次=合成完成（~0.4s），第二次=播放完成（~3-4s）
2. 忽略第一次，处理第二次 → 高亮在播放完成时才推进
3. 兜底：若第二次未触发，3字/秒+3s 超时强制推进
4. 不再估算播放时间

**之前5轮失败的原因**：一直在估算播放时间（textLen/3.5、textLen/4.0），但引擎明明有第二次 onComplete 回调告诉我播放完成了。**有实际回调时不应估算。**

**防护**：

- 02-architecture-constraints.md 第六节：TTS 引擎回调模型文档化（onComplete 触发两次）
- 03-mistake-prevention.md 新增第 11 条：有回调时不估算
- ohosTest TTSStateMachineTest：验证 splitText 每段一 chunk

**教训**：修改平台 API 交互代码前，必须先文档化 API 的回调语义。不能在错误假设上逐层修补。**有实际回调时不应估算——这是第 5 轮估算失败后才意识到的。**

---

## 错题 #8：子组件依赖父组件异步回调加载首屏数据（反复出现）

**出现次数**：2 次

| 第几次 | 场景                                                          | 当时修复                               | 为什么不够                                       |
| --- | ----------------------------------------------------------- | ---------------------------------- | ------------------------------------------- |
| 1   | MainPage 中 `await window.getLastWindow` 阻塞 refreshTrigger++ | 改成 `.then()` 后台执行                  | 只解决了 await 阻塞，没解决子组件依赖 refreshTrigger 的根本架构 |
| 2   | 用户再次反馈"书架加载慢"                                               | BookshelfView 加 aboutToAppear 直接加载 | ✅ 根因修复                                      |

**根因**：BookshelfView/SourceView/SettingsView 三个子组件都通过 `@Prop @Watch('onRefresh') refreshTrigger` 加载首屏数据。但 `refreshTrigger` 在 `MainPage.aboutToAppear` 的 `await Storage.init()` 之后才设置。子组件在 await 期间就 build 了，此时 refreshTrigger 还没变，数据为空。

**最终修复**：三个子组件都新增 `aboutToAppear()` 直接加载 Manager 数据。`refreshTrigger` 仅用于后续更新。

**举一反三**：grep 发现 SourceView 和 SettingsView 有完全相同的 `@Prop @Watch refreshTrigger` 模式，一并修复。

**防护**：

- 02-architecture-constraints.md 新增"四-B、组件数据加载约束"
- 规则：子组件必须在自身 aboutToAppear 中加载数据，不依赖父组件 @Prop @Watch
- 03-mistake-prevention.md 第 10 条

**教训**：修一个组件的问题时，必须 grep 所有同类模式（`@Prop @Watch`），不能只修当前反馈的那个。

---

## 错题 #9：阅读页码返回书架后丢失（反复出现 3 次）

**出现次数**：3 次

| 第几次 | 场景 | 当时修复 | 为什么不够 |
| --- | --- | --- | --- |
| 1 | aboutToDisappear 不保存 currentPage | 加 updatePage 调用 | 只在 !loading 时保存 |
| 2 | loading 状态下退出页码丢失 | 加 if(!loading) 守卫跳过保存 | 守卫本身引入新 bug——loading 时完全不保存 |
| 3 | loadContent 成功后不保存 page | loadContent 加 updatePage | ✅ 根因修复 |

**根因**：两个独立的 bug 叠加：
1. `aboutToDisappear` 的 `if (!this.loading)` 守卫——loading=true 时跳过保存，但 loading 时 currentPage 是上次成功加载的值（不是 0），应该保存
2. `loadContent` 成功后只调 `updatePosition`（章节+chunk），没调 `updatePage`（页码）——位置数据不完整

**最终修复**：
1. 去掉 `if (!this.loading)` 守卫——总是保存 currentPage
2. `loadContent` 成功后也调 `updatePage`——确保位置一致
3. 加 hilog 记录保存的 chapter+page，便于排查

**防护**：
- 此错题记录
- aboutToDisappear hilog: `saved chapter=%d page=%d`
- 对抗测试验证：updatePage 后 getPage 一致

**教训**：修 bug 时加的"防护守卫"可能引入新 bug。`if(!loading)` 看似安全（避免保存 stale 值），但实际 currentPage 在 loading 时不是 stale——它是上次成功加载的值。**加守卫前必须理解变量的实际语义。**

---

## 防护规则（新问题出现时必须执行）

当同一个问题第 2 次出现时：

```
1. 停止修复症状
2. 搜索所有同类调用方: grep -rn "pattern" --include="*.ets"
3. 溯源根因: 为什么这个模式反复出问题？
4. 集中化修复: 能否提取到一个方法/约束中？
5. 建立防护:
   a. ohosTest 集成测试（如果可测）
   b. SelfTest 单元测试（如果纯逻辑）
   c. 02-architecture-constraints.md 新增约束
   d. 03-mistake-prevention.md 新增错题条目
6. 全量验证: 编译 + SelfTest + 设备验证
```
