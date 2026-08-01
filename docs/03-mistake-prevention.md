# 犯错预防清单 — 基于实际踩过的坑

> 每次 AI Agent 修改代码前必读。这些是我们在项目中真实犯过的错误。

## 1. 改代码后必须运行 SelfTest

**犯错经过**：写了 27 个新 SelfTest 用例，只编译通过就声称完成。设备运行后发现 6 个失败，其中 1 个是生产 BUG（makeBookKey 不 trim 单个字段）。

**规则**：

- 编译通过 ≠ 测试通过
- 每次修改后必须在设备上运行 SelfTest（61 项全通过）
- 不能只编译不运行

## 2. TTS engine.stop() 会触发 onComplete

**犯错经过**：修了 setSpeed 的 onComplete 问题，但没同步修 pause()。用户报告暂停不生效。

**规则**：

- 所有调用 `engine.stop()` 的地方（pause/setSpeed/next/previous）都必须设 `lastCompletedReqId = this.requestId`
- onComplete 和 onStop 都可能触发，两个都要处理

## 3. ArkTS ForEach 需要 @State 数据源

**犯错经过**：用 `this.getPageParas()` 方法返回数组给 ForEach，ArkTS 不追踪变化，页面空白。

**规则**：

- ForEach 的数据源必须是 `@State` 变量
- 方法返回值不触发 UI 更新
- 改变数据后要显式赋值给 @State 变量

## 4. fileIo API 兼容性

**犯错经过**：`fileIo.readTextSync(uri)` 用于 picker URI 时失败。`fileIo.readTextSync(filePath)` 只接受文件路径。

**规则**：

- picker URI → 用 `openSync` + `readSync` (二进制) + `TextDecoder`
- `readTextSync` 只用于 app 内部文件路径
- 参考 Storage.getFile() 的实现

## 5. 全屏布局状态栏处理

**犯错经过**：`setWindowLayoutFullScreen(true)` 后内容从 y=0 开始，与状态栏重叠。硬编码 `padding({ top: 36 })` 不通用。

**规则**：

- 用 `window.getWindowAvoidArea(TYPE_SYSTEM)` 动态获取状态栏高度
- `await window.getLastWindow()` 不要阻塞 UI — 用 `.then()` 后台执行
- 每个页面（MainPage/ReaderPage/ChapterListPage）都需要 statusBarInset

## 6. ContentCache 大数据存储

**犯错经过**：用 preferences 存 100 章缓存（300KB+ JSON），`putSync` 阻塞主线程，可能超限。

**规则**：

- 大数据用文件存储（`Storage.putFile/getFile`），不用 preferences
- 频繁写入用防抖（`scheduleSave` 500ms）
- App 退出时 `flush()` 确保数据不丢

## 7. 修改后检查兄弟路径

**犯错经过**：修了 BookshelfView 的搜索结果，但忘了改 `onBackPress` 里的 `this.results` 引用（已改名为 `searchResults`），导致编译失败。

**规则**：

- 改名/重构后 grep 所有引用
- 修改一个方法时检查所有调用方
- 不要只测修改的路径，兄弟路径也要验证

## 8. ArkTS 严格模式约束

**犯错经过**：多个测试用例违反 ArkTS 严格模式（对象字面量缺字段、访问 private 成员、变量重名、解构声明）。

**规则**：

- 对象字面量必须包含 interface 所有字段（包括 lastCheckTime）
- 不能访问 private 成员（改为 public 或加 getter）
- 同一作用域内变量不能重名
- 禁止 `const { a, b } = obj` 解构

## 9. 平台 API 回调语义必须先文档化

**犯错经过**：TTS 声音与高亮不同步反复修改 5 轮，每轮基于错误假设修补。根因是不知道 `onComplete` 触发两次（合成完成+播放完成），第一次不代表播放完成。

**规则**：

- 修改任何平台 API 回调逻辑前，必须先在 02-architecture-constraints.md 文档化回调语义
- 文档必须包含：每个回调的触发时机、触发次数、用途
- 如果 API 文档不明确，通过设备日志实测确认
- 在错误假设上修补 = 下一轮 bug

**验证**：

- 修改 TTS 回调后，必须在设备上验证"音频播放段N时高亮在段N"
- 不能只看 `onStart` 日志是否存在，要看时序是否正确
- 必须验证：`onStart` → 高亮移动 → 等待播放完成 → `onComplete` → 下一段 `onStart`

## 10. 子组件数据加载不能依赖父组件异步回调

**犯错经过**：书架加载慢反复出现 2 次。BookshelfView 依赖 `@Prop @Watch refreshTrigger` 加载首屏数据，但 `refreshTrigger++` 在 `await Storage.init()` 之后才执行。子组件在 await 期间就 build 了，数据为空。

**规则**：

- 子组件必须在自身 `aboutToAppear()` 中直接调 Manager 加载数据
- `@Prop @Watch refreshTrigger` 仅用于后续刷新（书源检测完成、Tab 切换）
- 新增子组件时，检查是否依赖父组件异步回调加载首屏数据

**验证**：

- 新增/修改子组件后，冷启动 App 检查首屏数据是否立即显示
- grep `@Prop @Watch` 确认所有子组件都有 `aboutToAppear` 直接加载

## 11. 有实际回调时不估算

**犯错经过**：TTS 声音与高亮不同步反复修改 6 轮。前 5 轮都在估算播放时间（textLen/3.5、textLen/4.0），但引擎 `onComplete` 明明触发两次——第二次就是播放完成。第 6 轮才用实际回调，零误差。

**规则**：

- 平台 API 有回调通知完成时，**必须用回调**，不要估算
- 估算只在回调不可靠或不存在时作为兜底
- 估算值需要标注"兜底"用途，不能作为主逻辑

**验证**：

- 修改异步等待逻辑时，先查 API 是否有完成回调
- 如果有回调但之前没用，必须说明为什么不用（不能"没注意到"）
- 设备日志确认回调触发次数和时机
