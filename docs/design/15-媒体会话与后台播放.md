# 24 — AVSession 与后台播放（AVSessionManager / AVSessionFlow）

> 源码：`entry/src/main/ets/common/AVSessionManager.ets`、`entry/src/main/ets/common/AVSessionFlow.ets`
> 关联模块：`TTSManager`（§2.2）、`ReaderPage`（§2.3）、`MainPage`（§2.4）

## 1. 概述

### 1.1 模块定位

`AVSessionManager` 是一个单例，封装 HarmonyOS 的 `AVSession` 与 `backgroundTaskManager`，为「开源听书」提供三类能力：

1. **锁屏 / 通知栏媒体控制卡**：在锁屏和系统通知中心渲染一张播放卡，展示书名 + 章节名，并提供 播放 / 暂停 / 上一章 / 下一章 / 停止 按钮。
2. **后台播放保活**：应用退到后台或锁屏后继续 TTS 朗读，不被系统挂起。
3. **外设按钮**：蓝牙耳机按键、有线耳机线控等系统级媒体按键事件。

`AVSessionFlow` 是从 `AVSessionManager` 中抽取出的纯函数集合，用于把「是否停止后台」「是否回滚到暂停」「停止按钮行为」「是否更新元数据」等可测试的决策逻辑从异步副作用中剥离出来。

### 1.2 为什么需要

TTS 朗读是长时序任务：一章几分钟到十几分钟，用户在通勤、家务、入睡等场景下频繁锁屏或切到其他应用。没有 AVSession + 后台任务时，应用一旦进入后台就会被系统冻结，TTS 立即中断，体验严重退化。

### 1.3 关键约束

- HarmonyOS 要求 `setAVMetadata` 和 `setAVPlaybackState` 在 `activate()` **之前**调用，否则卡片可能不渲染。
- `AVMetadata.duration` 必须为**正数**；`-1` 会导致系统无法计算进度从而跳过卡片渲染。TTS 没有固定时长，本模块用 `999999` 占位。
- 后台任务类型必须为 `BackgroundMode.AUDIO_PLAYBACK`，且必须在 `module.json5` 的 `backgroundModes` 中声明。
- `backgroundTaskManager.startBackgroundRunning` 需要一个 `wantAgent`，用于在用户点击后台通知时拉起应用主界面。

---

## 2. 架构设计

### 2.1 组件关系

```
┌─────────────────────────────────────────────────────────────┐
│                        HarmonyOS 系统                          │
│  ┌───────────────┐   ┌──────────────────┐                     │
│  │ AVSession 服务 │   │ backgroundTaskMgr │                     │
│  │  (锁屏卡片)    │   │  (后台保活)        │                     │
│  └──────┬────────┘   └────────▲─────────┘                     │
└─────────┼──────────────────────┼──────────────────────────────┘
          │ on('play'/'pause'/...)│ start/stop
          │  setAVMetadata        │
          │  setAVPlaybackState   │
          ▼                       │
┌──────────────────────────────────────────┐
│          AVSessionManager (singleton)      │
│  - session: avSession.AVSession            │
│  - isBgRunning: boolean                    │
│  - playStartTime: number                   │
│  - chapterNext/PrevCallback                │
│                                            │
│  init() ── createAVSession + activate     │
│  setMetadata(book, chapter)                │
│  setPlaying(bool) ── 同步后台保活          │
│  onChapterNavigate(next, prev)             │
│  deactivate()                              │
└──────────┬─────────────────────┬──────────┘
           │ 调用                  │ 决策（可选）
           ▼                      ▼
┌─────────────────────┐   ┌───────────────────────────┐
│   TTSManager (单例)    │   │ AVSessionFlow (纯函数)      │
│  resume/pause/speak   │   │  shouldStopBackground      │
│  getSpeed/hasContent  │   │  shouldRollbackToPause     │
│  isCurrentlyPlaying   │   │  stopButtonAction          │
└─────────────────────┘   │  shouldUpdateMetadata      │
                          └───────────────────────────┘
```

### 2.2 与 TTSManager 的关系

AVSession 本身不发声，它是 TTS 的「遥控器」与「保活壳」：

| AVSession 事件 | 转发到 TTSManager |
|---|---|
| `play` | `tts.resume()` |
| `pause` | `tts.pause()` |
| `playNext` | `chapterNextCallback()`（由 ReaderPage 注入 `nextChapter`） |
| `playPrevious` | `chapterPrevCallback()`（由 ReaderPage 注入 `prevChapter`） |
| `stop` | 根据 `tts.isCurrentlyPlaying()` 切换 暂停 ↔ 恢复（见 §4.3） |

### 2.3 与 ReaderPage 的关系

`ReaderPage` 是 AVSession 的主要消费方，负责三件事：

1. **生命周期**：`aboutToDisappear` 调用 `setPlaying(false)`；`MainPage` 的 `onWindowStageCreate` 调 `init`，`onWindowStageDestroy` 调 `deactivate`。
2. **状态同步**：`togglePlay`、`handlePageComplete`、`loadContent` 等播放状态变化点都调用 `setPlaying(true/false)`。
3. **元数据更新**：`updateAVSession()` 在每次切章 / 切页 / 播放时调用 `setMetadata(bookName, chapterName)`。

### 2.4 与 MainPage 的关系

`MainPage` 负责单例的初始化与销毁：

```ts
// MainPage.onWindowStageCreate
AVSessionManager.getInstance().init(ctx);
// MainPage.onWindowStageDestroy
AVSessionManager.getInstance().deactivate();
```

### 2.5 AVSessionFlow 的定位

纯函数层，不含任何异步副作用与 SDK 调用。当前 `AVSessionManager` 内联实现了等价逻辑（见 §4 的逐函数映射），`AVSessionFlow` 作为可单测的决策层保留，便于后续把 Manager 内联逻辑替换为对 Flow 的调用。

---

## 3. 接口规格

### 3.1 AVSessionManager 公开接口

```ts
class AVSessionManager {
  static getInstance(): AVSessionManager;

  async init(context: common.UIAbilityContext): Promise<void>;
  // 创建 AVSession，注册 5 个事件回调，设置初始元数据 + 播放状态，activate。
  // 幂等：session 已存在时直接 return。

  async setMetadata(bookName: string, chapterName: string): Promise<void>;
  // 更新锁屏卡片的 title(chapterName) / artist(bookName)。
  // session 为 null 时静默跳过。

  async setPlaying(isPlaying: boolean): Promise<void>;
  // 同步 AVPlaybackState(play/pause) + 后台任务起停。
  // isPlaying=true 时若 startBackground 失败，回滚到 PAUSE。

  onChapterNavigate(nextCb: () => void, prevCb: () => void): void;
  // 注入「下一章 / 上一章」回调，供 playNext / playPrevious 事件调用。

  async deactivate(): Promise<void>;
  // 置 PAUSE → stopBackground → session.deactivate。
}
```

### 3.2 内部状态

| 字段 | 类型 | 说明 |
|---|---|---|
| `instance` | `AVSessionManager \| null` | 单例指针 |
| `session` | `avSession.AVSession \| null` | 会话句柄，`init` 后非空 |
| `tts` | `TTSManager` | 构造时 `getInstance()`，事件转发目标 |
| `context` | `common.UIAbilityContext \| null` | `init` 时保存，`startBackground` 需要 |
| `isBgRunning` | `boolean` | 后台任务是否运行，防止重复 start / stop |
| `playStartTime` | `number` | 本次播放开始的 `Date.getTime()`，用于计算暂停时的 `elapsedTime` |
| `chapterNextCallback` / `chapterPrevCallback` | `(() => void) \| null` | ReaderPage 注入的章节导航回调 |

### 3.3 AVSessionFlow 纯函数

```ts
function shouldStopBackground(isPlaying: boolean): boolean;
// 当前固定返回 false —— 后台任务的生命周期与播放状态强绑定（play 起 / pause 不停）。

function shouldRollbackToPause(isPlaying: boolean, bgStartSucceeded: boolean): boolean;
// isPlaying && !bgStartSucceeded → true。后台启动失败必须回滚，避免「显示播放中但实际无保活」。

function stopButtonAction(isPlaying: boolean): 'pause' | 'resume';
// 正在播放 → 'pause'；已暂停 → 'resume'。stop 事件被复用为「切换播放/暂停」。

function shouldUpdateMetadata(autoContinue: boolean): boolean;
// 固定 true —— 无论是否自动续播，通知卡都应展示当前章节。
```

### 3.4 AVMetadata 结构

```ts
interface AVMetadata {
  assetId: string;        // 初始 '0'，正式 '1'（当前未真正用作唯一标识）
  title: string;          // 章节名
  artist: string;         // 书名
  album: string;          // 固定 '开源听书'
  duration: number;       // 固定 999999（见 §1.3 约束）
}
```

### 3.5 AVPlaybackState 结构

```ts
interface AVPlaybackState {
  state: PlaybackState;            // PLAY / PAUSE
  position: { elapsedTime: number; updateTime: number };
  speed: number;                   // 取自 tts.getSpeed()
  bufferedTime: number;            // 固定 0
  loopMode: LoopMode;              // LOOP_MODE_SINGLE
}
```

---

## 4. 实现思路

### 4.1 init：先设状态再 activate

```ts
this.session = await avSession.createAVSession(context, '开源听书', 'audio');
// 1. 注册 5 个事件回调
// 2. setAVMetadata(initialMetadata)   ← 必须在 activate 前
// 3. setAVPlaybackState(initialState) ← 必须在 activate 前
// 4. session.activate()
```

顺序不能颠倒。文档明确要求初始元数据与播放状态在 `activate` 前就绪，否则系统可能在卡片渲染时拿到空数据而跳过。

### 4.2 setPlaying：状态同步 + 后台保活联动

`setPlaying(true)` 的关键路径：

1. 计算当前时间 `now`，构造 `PLAY` 状态（`elapsedTime = 0`，因为刚开始播放）。
2. `setAVPlaybackState(PLAY)`。
3. 记录 `playStartTime = now`。
4. `await startBackground()`。
5. 若 `isBgRunning` 仍为 `false`（后台启动失败），构造 `PAUSE` 回滚状态并再次 `setAVPlaybackState`。

`setPlaying(false)` 相对简单：`elapsedTime = now - playStartTime`（记录已播放时长），设 `PAUSE` 状态。**注意：暂停时并不停止后台任务**——后台任务在 `deactivate` 时统一 `stopBackground`，避免频繁 start/stop 抖动。

### 4.3 stop 事件：复用为切换播放/暂停

系统 `stop` 按钮语义是「停止」，但 TTS 场景下「停止」等于「丢失播放位置」，体验差。本模块把 stop 复用为 toggle：

```ts
// 对应 AVSessionFlow.stopButtonAction
if (tts.hasContent() && tts.isCurrentlyPlaying()) {
  tts.pause();
  setPlaying(false);
} else {
  tts.resume();
  setPlaying(true);
}
```

这与 `AVSessionFlow.stopButtonAction(isPlaying)` 的 `'pause' | 'resume'` 返回值语义一致。

### 4.4 startBackground：wantAgent + AUDIO_PLAYBACK

```ts
const wantAgentInfo: wantAgent.WantAgentInfo = {
  wants: [{ bundleName: 'com.legadoTeam.app', abilityName: 'EntryAbility' }],
  operationType: wantAgent.OperationType.START_ABILITY,
  requestCode: 0,
  wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
};
const agent = await wantAgent.getWantAgent(wantAgentInfo);
await backgroundTaskManager.startBackgroundRunning(
  this.context, backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, agent
);
this.isBgRunning = true;
```

`wantAgent` 的作用：系统在后台播放期间会展示一条常驻通知，用户点击该通知时通过 `wantAgent` 拉起 `EntryAbility` 回到应用。`UPDATE_PRESENT_FLAG` 确保每次更新而非新建通知。

### 4.5 AVSessionFlow ↔ AVSessionManager 逻辑映射

| AVSessionFlow 函数 | AVSessionManager 内联等价 | 说明 |
|---|---|---|
| `shouldStopBackground` | `setPlaying(false)` 不调 `stopBackground` | 当前行为：固定 false，暂停时保留后台任务 |
| `shouldRollbackToPause` | `setPlaying` 中 `if (!isBgRunning)` 分支 | 逻辑完全一致 |
| `stopButtonAction` | `stop` 事件中 `isCurrentlyPlaying()` 判断 | 逻辑完全一致 |
| `shouldUpdateMetadata` | `updateAVSession` 无条件调用 | 逻辑完全一致（autoContinue 参数当前不影响结果） |

Flow 是 Manager 决策逻辑的「可单测投影」；Manager 是 Flow + 副作用的「执行体」。

---

## 5. 状态管理

### 5.1 会话状态机

```
                   init()
                     │
                     ▼
              ┌─────────────┐
              │  CREATED     │  session 非空，已 activate，PAUSE
              │  (PAUSE)     │
              └──────┬───────┘
                     │ setPlaying(true)
                     ▼
              ┌─────────────┐  startBackground 失败
              │  PLAYING     │ ──────────────► 回滚到 CREATED(PAUSE)
              │  (PLAY)      │
              └──────┬───────┘
                     │ setPlaying(false)
                     ▼
              ┌─────────────┐
              │  PAUSED      │  状态=PAUSE，后台任务仍运行
              └──────┬───────┘
                     │ deactivate()
                     ▼
              ┌─────────────┐
              │  DEACTIVATED │  session.deactivate + stopBackground
              └─────────────┘
```

### 5.2 后台任务状态

| 状态 | isBgRunning | 触发 |
|---|---|---|
| 未启动 | `false` | `init` 后、`deactivate` 后 |
| 运行中 | `true` | `startBackground` 成功 |
| 已停止 | `false` | `stopBackground` 成功 / `deactivate` |

`isBgRunning` 是 `startBackground` / `stopBackground` 的幂等守护——重复调用不会重复 start/stop。

### 5.3 playStartTime 的用途

仅用于 `setPlaying(false)` 时计算 `elapsedTime`：

- `PLAY` 时 `elapsedTime = 0`（重置进度条起点）。
- `PAUSE` 时 `elapsedTime = now - playStartTime`（系统据此显示「已播放 N 秒」）。

由于 `duration = 999999`，进度条实际不会前进到尽头，`elapsedTime` 主要影响锁屏卡的「已播放时间」展示。

### 5.4 生命周期钩子

| 时机 | 调用 | 位置 |
|---|---|---|
| 应用启动 | `init(ctx)` | `MainPage.onWindowStageCreate` |
| 应用退出 | `deactivate()` | `MainPage.onWindowStageDestroy` |
| 阅读页离开 | `setPlaying(false)` | `ReaderPage.aboutToDisappear` |
| 播放/暂停切换 | `setPlaying(bool)` | `ReaderPage.togglePlay` 等 |
| 章节切换 | `setMetadata(...)` | `ReaderPage.updateAVSession` |

---

## 6. 错误处理

### 6.1 init 失败

```ts
catch (e) {
  hilog.error(DOMAIN, TAG, 'AVSession init failed: %s', String(e));
}
```

`session` 保持 `null`，后续所有方法因 `if (!this.session) return` 静默跳过。**应用仍可正常使用，只是没有锁屏卡和后台保活**——TTS 在前台仍可朗读。这是 graceful degradation。

### 6.2 setPlaying 后台启动失败

`startBackground` 失败时 `isBgRunning` 不被置 `true`，`setPlaying` 检测到后回滚到 `PAUSE`：

```ts
if (!this.isBgRunning) {
  hilog.error(..., 'startBackground failed — rolling back to PAUSE');
  // 构造 PAUSE 状态再次 setAVPlaybackState
}
```

这避免了「锁屏卡显示播放中，但应用已无后台保活、即将被冻结」的假象。对应 `AVSessionFlow.shouldRollbackToPause(isPlaying, !isBgRunning) === true`。

### 6.3 事件回调异常隔离

每个 `session.on(...)` 回调体都包了 `try/catch`：

```ts
this.session.on('play', () => {
  try { this.tts.resume(); }
  catch (e) { hilog.error(..., 'AVSession play callback: %s', String(e)); }
});
```

确保单个回调抛错不会导致 AVSession 服务侧断链或应用崩溃。

### 6.4 setMetadata / setPlaying / deactivate 通用兜底

所有公开异步方法均 `try/catch`，错误经 `hilog.error` 记录后吞掉。理由：AVSession 是「锦上添花」功能，任何失败都不应阻断 TTS 主流程。

### 6.5 startBackground / stopBackground 内部兜底

两个 `private` 方法各自 `try/catch`，失败时仅记日志，不抛出。`isBgRunning` 状态仅在成功路径上更新，保证幂等守护准确。

---

## 7. 已知限制

### 7.1 duration 固定 999999

TTS 无固定时长，无法提供真实 `duration`。用 `999999` 占位使系统渲染卡片，但进度条无实际语义——用户无法通过拖动进度条跳转。这是 TTS 类应用的固有局限。

### 7.2 assetId 未真正用作唯一标识

初始 `'0'`、正式 `'1'`，但系统未依赖它做去重或缓存。当前无实际副作用，但不符合 AVSession 规范的「每条媒体唯一」预期。

### 7.3 暂停时不停后台任务

`setPlaying(false)` 仅改播放状态，不调 `stopBackground`。设计意图是避免频繁 start/stop 抖动，但代价是：暂停后应用仍占用后台 AUDIO_PLAYBACK 配额，直到 `deactivate`。若用户长期暂停不退出，可能被系统判定为「后台资源占用过多」。

### 7.4 shouldStopBackground 固定返回 false

`AVSessionFlow.shouldStopBackground` 当前是占位实现，始终 `return false`。若未来需要「暂停 N 秒后自动停止后台任务以省电」，需修改此函数并接入定时器。

### 7.5 shouldUpdateMetadata 参数 autoContinue 未生效

函数签名接收 `autoContinue`，但实现固定 `return true`，参数不影响结果。保留参数是为未来「非自动续播时不更新元数据」的差异化策略预留，当前未启用。

### 7.6 无 seek / fastForward / rewind 事件处理

未注册 `seek`、`fastForward`、`rewind` 事件。TTS 朗读不支持任意位置跳转，这些事件即使注册也无法语义化处理。

### 7.7 章节导航回调无防抖

`chapterNextCallback` / `chapterPrevCallback` 直接转发到 ReaderPage 的 `nextChapter` / `prevChapter`，无防抖。用户快速连点「下一章」可能触发多次章节加载。ReaderPage 侧的 `loading` 状态可部分兜底，但 AVSession 层未额外防护。

### 7.8 AVSessionFlow 尚未被 Manager 实际调用

`AVSessionFlow` 是独立的纯函数模块，`AVSessionManager` 当前内联实现了等价逻辑，尚未替换为对 Flow 函数的调用。Flow 的价值目前是「可单测的决策文档」，集成待后续重构。

---

## 8. 错题记录

### 错题 #N：duration 设为 -1 导致锁屏卡不渲染

**出现次数**：1 次（开发期）

**场景**：初始版本将 `AVMetadata.duration` 设为 `-1`（表示「未知时长」），结果锁屏 / 通知中心的媒体卡完全不渲染。

**根因**：HarmonyOS AVSession 服务在渲染播放卡前会尝试计算进度条比例 `elapsedTime / duration`。`duration = -1` 导致除法异常或被判定为无效，系统直接跳过卡片渲染，用户看不到任何媒体控制。

**最终修复**：将 `duration` 改为正数占位 `999999`。代码注释（`AVSessionManager.ets` 第 75、103 行）明确记录了这一 ponytail：

```ts
duration: 999999, // ponytail: TTS has no fixed duration; positive placeholder so
                  // system renders notification card. -1 causes system to skip
                  // rendering (cannot calculate progress).
```

**防护**：

- 代码注释永久保留，防止后续开发者「清理」为 `-1`。
- 本设计手册 §1.3、§7.1 记录约束与限制。

**教训**：

- HarmonyOS AVSession 对 `duration` 的处理与 Android MediaSession（允许 `MEDIA_DURATION_UNKNOWN`）不同，必须给正数。
- 对于无固定时长的流式 / TTS 媒体，占位值是业界常见做法（见 §9.2）。

**当前代码状态**：已修复。`init` 初始元数据与 `setMetadata` 正式元数据均使用 `999999`。

---

## 9. 业界参考

### 9.1 HarmonyOS AVSession

- **官方文档**：`@kit.AVSessionKit`，`avSession.createAVSession` / `setAVMetadata` / `setAVPlaybackState` / `activate`。
- **关键约束**：元数据与状态须在 `activate` 前设置；`duration` 须为正数；后台播放须配合 `backgroundTaskManager` + `BackgroundMode.AUDIO_PLAYBACK`。
- **事件类型**：`play` / `pause` / `playNext` / `playPrevious` / `stop` / `seek` / `fastForward` / `rewind` / `setSpeed` 等。本模块仅注册前五个。

### 9.2 Android MediaSession

- **`MediaMetadataCompat`**：`METADATA_KEY_DURATION` 允许 `MEDIA_DURATION_UNKNOWN`（-1），系统会渲染但不显示进度条。HarmonyOS 更严格，必须正数——这是两平台的差异点。
- **`PlaybackStateCompat`**：状态机与本模块一致（PLAYING / PAUSED），但 Android 的 `stop` 语义是真正停止，本模块复用为 toggle（见 §4.3），这是 TTS 场景的本地化决策。
- **后台播放**：Android 用前台服务（`startForeground`）+ `MediaSession`，HarmonyOS 用 `backgroundTaskManager.startBackgroundRunning`，二者概念对应。

### 9.3 iOS MPNowPlayingInfoCenter

- **`MPNowPlayingInfoInfoDictionary`**：`MPMediaItemPropertyPlaybackDuration` 同样需要正数，未知时长时传 `0` 会导致锁屏不显示进度。与 HarmonyOS 行为接近。
- **远程控制**：`MPRemoteCommandCenter` 的 `playCommand` / `pauseCommand` / `nextTrackCommand` 与本模块的 5 个事件一一对应。

### 9.4 后台保活策略对比

| 平台 | API | 保活方式 | 限制 |
|---|---|---|---|
| HarmonyOS | `backgroundTaskManager.startBackgroundRunning` | AUDIO_PLAYBACK 模式常驻通知 | 需 `module.json5` 声明 `backgroundModes` |
| Android | `startForegroundService` | 前台服务 + 常驻通知 | 需通知渠道 + `FOREGROUND_SERVICE` 权限 |
| iOS | `AVAudioSession` + 后台模式 | `UIBackgroundModes: audio` | 需在 Capabilities 启用 Background Modes |

三者思路一致：声明音频后台模式 + 常驻通知 + 系统托管保活。本模块的实现是 HarmonyOS 的标准范式。

### 9.5 纯函数抽取（AVSessionFlow）

- **Redux selector 模式**：把派生决策抽成纯函数，便于单测。`shouldRollbackToPause` 即典型 selector。
- **Elm architecture**：`update(state, msg) -> state` 的纯函数思想，`stopButtonAction` 是其简化形态——输入状态，输出动作，无副作用。
- 本模块的 Flow 层尚未与 Manager 集成（见 §7.8），但保留了这种分层结构以便后续重构。

---

## 10. 变更记录

| 日期 | 版本 | 变更 | 关联 |
|---|---|---|---|
| 2025-08-xx | v1.0 | 初版 AVSessionManager：5 事件 + 后台保活 + 元数据同步 | - |
| 2025-08-xx | v1.1 | duration 从 -1 改为 999999（修复锁屏卡不渲染） | 错题 #N |
| 2025-08-xx | v1.2 | 抽取 AVSessionFlow 纯函数（尚未集成到 Manager） | §7.8 |
| 2025-08-xx | v1.3 | stop 事件复用为 toggle 播放/暂停 | §4.3 |
| 2025-08-05 | v1.4 | 编写本设计手册 | 本文档 |
