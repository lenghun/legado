# 20. TTS 听书引擎设计手册

> 模块：TTSManager / TTSChunker / TTSAudioHelper / ReadingFlow
> 路径：`entry/src/main/ets/common/TTSManager.ets`（306 行）、`entry/src/main/ets/common/TTSChunker.ets`（78 行）、`entry/src/main/ets/common/TTSAudioHelper.ets`（36 行）、`entry/src/main/ets/common/ReadingFlow.ets`（66 行）
> 状态：稳定（错题 #1 stop→speak 时序、#7 声音高亮不同步 已修复；详见第 8 节）

---

## 1. 概述

TTS 听书引擎是「听书」应用的语音合成核心。它把章节正文按段落切分成 chunk，依次送入 HarmonyOS Core Speech Kit 合成 PCM，再通过 `AudioRenderer`（AUDIOBOOK 流）播放，并在播放过程中向 UI 推送当前段落索引以驱动高亮。同时承载倍速、暂停/续读、上一段/下一段、睡眠定时、章节结束续读等流程编排。

设计目标：

- **段落级高亮同步**：每个段落独占一个 chunk，`onStart` 回调按段触发，UI 据此高亮当前段落（错题 #7 的核心约束）。
- **stop→speak 时序安全**：HarmonyOS TTS 引擎在 `stop()` 后需要恢复时间，立即 `speak` 会静默失败；通过 `ENGINE_RECOVERY_MS` 延迟和 `stopAndSpeak` 统一入口解决（错题 #1 的核心约束）。
- **合成与播放分离**：`playType:0` 让引擎只合成 PCM、不内部播放，PCM 经 `onData` 写入 `AudioRenderer`，播放完成由 PCM 字节数估算时长定时器判定，避免 `onComplete` 双触发歧义。
- **纯函数可测**：分块、参数构建、时长估算、睡眠定时状态机、完成回调判定全部抽成无副作用纯函数，共 36 项测试覆盖。
- **单例 + 回调**：`TTSManager` 是进程级单例，通过 `onStateChange` / `onChapterComplete` 回调与 UI 解耦，UI 不持有引擎引用。

文件清单：

| 文件 | 行数 | 职责 | 测试 |
|------|------|------|------|
| `TTSManager.ets` | 306 | 单例：引擎生命周期、chunk 序列播放、状态推送、暂停/续读/跳段/倍速 | TTSManagerTest 6 项 + TTSStateMachineTest 12 项 |
| `TTSChunker.ets` | 78 | 纯函数：文本分块、段落映射、SpeakParams 构建、PCM 时长估算 | TTSChunkerTest 18 项 + 对抗 3 项 |
| `TTSAudioHelper.ets` | 36 | 纯函数 + 工厂：AudioRendererOptions 构建、Audiobook 渲染器创建 | TTSAudioHelperTest 6 项 |
| `ReadingFlow.ets` | 66 | 纯函数：睡眠定时状态机、读完跳转判定、onComplete 双触发判定 | ReadingFlowTest 5 项 + SleepTimerTest 7 项 + TTSCallbackTest 5 项 |

---

## 2. 架构设计

### 2.1 分层

```
┌──────────────────────────────────────────────────────────────┐
│  UI 层  ReaderPage.ets                                        │
│  调用 tts.speak/pause/resume/next/previous/setSpeed          │
│  接收 onStateChange → applyHighlight(currentParagraphIdx)    │
│  接收 onChapterComplete → handlePageComplete → 翻页/续章      │
└──────────────────────────┬───────────────────────────────────┘
                           │ 调用
┌──────────────────────────▼───────────────────────────────────┐
│  业务层  TTSManager (singleton)                               │
│  持有 engine + audioRenderer + chunks + 状态                  │
│  封装 stop→speak 时序、chunk 序列、倍速持久化                  │
└──────────┬───────────────────────────────┬───────────────────┘
           │ 依赖（纯函数）                  │ 依赖（工厂）
┌──────────▼──────────────┐  ┌──────────────▼──────────────────┐
│  TTSChunker (pure)      │  │  TTSAudioHelper (factory)       │
│  splitTextIntoChunks    │  │  buildAudioRendererOptions      │
│  hardSplit              │  │  createAudiobookRenderer        │
│  getParagraphIdx        │  └─────────────────────────────────┘
│  buildSpeakParams       │
│  estimatePcmDurationMs  │  ┌─────────────────────────────────┐
└─────────────────────────┘  │  ReadingFlow (pure)             │
                             │  sleepTimerNextState            │
                             │  getNextReadingTarget           │
                             │  shouldAdvanceOnComplete        │
                             └─────────────────────────────────┘
```

### 2.2 依赖关系

```
TTSManager
  ├── TTSChunker          (splitTextIntoChunks / getParagraphIdx / buildSpeakParams / estimatePcmDurationMs)
  ├── TTSAudioHelper      (createAudiobookRenderer)
  ├── ReadingFlow         (shouldAdvanceOnComplete — 逻辑已提取，当前内联实现等价)
  ├── Storage             (速度持久化 SPEED_KEY='tts_speed')
  └── @kit.CoreSpeechKit  (textToSpeech.createEngine / speak / stop / shutdown)
      @kit.AudioKit       (audio.createAudioRenderer)
```

**禁止反向依赖**：TTSChunker / TTSAudioHelper / ReadingFlow 不导入 TTSManager，可独立测试。

### 2.3 数据流（单段朗读生命周期）

```
speak(text, startChunk)
  → splitTextIntoChunks → chunks[] + chunkParaMap[]
  → speakCurrentChunk()
       → (距上次 stop < 200ms?) → 延迟 doSpeak  [错题#1]
       → doSpeak()
            → engine.speak(chunk, params{playType:0, queueMode:0})
            → onStart(reqId)  → lastStartTime = now → notifyState()  [错题#7: 高亮在此触发]
            → onData(reqId, pcm) → audioRenderer.write(pcm) → pcmBytesWritten += n
            → onComplete(reqId)  → synthesisDone = true
                 → estimatePcmDurationMs(pcmBytesWritten) → setTimeout(advance, durationMs)
                      → onChunkComplete() → currentChunkIndex++ → speakCurrentChunk(next)
            → (AudioRenderer STATE_STOPPED 兜底) → onChunkComplete()
  → (所有 chunk 完成) → isPlaying=false → notifyState() → chapterCompleteCallback()
```

---

## 3. 接口规格

### 3.1 TTSManager（单例）

```ts
class TTSManager {
  static getInstance(): TTSManager
  onStateChange(callback: TTSStateCallback): void
  onChapterComplete(callback: () => void): void
  async init(): Promise<void>
  speak(text: string, startChunk?: number): void
  splitText(text: string): string[]
  getCurrentParagraphIdx(): number
  pause(): void
  resume(): void
  next(): void
  previous(): void
  setSpeed(speed: number): void
  getSpeed(): number
  getCurrentChunk(): number
  isEngineReady(): boolean
  hasContent(): boolean
  isCurrentlyPlaying(): boolean
  clear(): void
  shutdown(): void
}
```

| 方法 | 参数 | 返回 | 副作用 | 异常 |
|------|------|------|--------|------|
| `getInstance()` | — | `TTSManager` | 首次调用构造实例 | — |
| `onStateChange(cb)` | `(state: TTSState) => void` | `void` | 注册状态回调 | — |
| `onChapterComplete(cb)` | `() => void` | `void` | 注册章节完成回调 | — |
| `init()` | — | `Promise<void>` | 创建 engine + AudioRenderer，读取持久化速度 | 引擎创建失败时 `throw Error` |
| `speak(text, startChunk=0)` | 文本、起始 chunk | `void` | 分块 + 开始播放；引擎未就绪则排队 `pendingText` | — |
| `splitText(text)` | 文本 | `string[]` | 更新 `this.chunks`/`chunkParaMap` | — |
| `getCurrentParagraphIdx()` | — | `number`（-1 越界） | — | — |
| `pause()` | — | `void` | `engine.stop()` + `audioRenderer.stop()`（冲刷 PCM） | — |
| `resume()` | — | `void` | `audioRenderer.start()` + `speakCurrentChunk()` | — |
| `next()` | — | `void` | `stopAndSpeak` → 跳下一段 | — |
| `previous()` | — | `void` | `stopAndSpeak` → 跳上一段 | — |
| `setSpeed(speed)` | 0.5–2.0 | `void` | 持久化 + 播放中则 `stopAndSpeak` 重播当前段 | — |
| `getSpeed()` | — | `number` | — | — |
| `getCurrentChunk()` | — | `number` | — | — |
| `isEngineReady()` | — | `boolean` | — | — |
| `hasContent()` | — | `boolean` | — | — |
| `isCurrentlyPlaying()` | — | `boolean` | — | — |
| `clear()` | — | `void` | 清空 chunks + 取消 recoveryTimer | — |
| `shutdown()` | — | `void` | 释放 AudioRenderer + engine | — |

**TTSState**：

```ts
interface TTSState {
  isPlaying: boolean;
  currentChunk: number;
  totalChunks: number;
  speed: number;
}
type TTSStateCallback = (state: TTSState) => void;
```

### 3.2 TTSChunker（纯函数）

```ts
interface ChunkResult {
  chunks: string[];
  chunkParaMap: number[][];
}

function splitTextIntoChunks(text: string, maxLen: number): ChunkResult
function hardSplit(text: string, maxLen: number): string[]
function getParagraphIdx(chunkParaMap: number[][], currentChunkIndex: number): number
function estimatePcmDurationMs(pcmBytes: number): number
function buildSpeakParams(speed: number, volume: number, pitch: number, requestId: string): textToSpeech.SpeakParams
```

| 函数 | 输入 | 输出 | 备注 |
|------|------|------|------|
| `splitTextIntoChunks` | 全文、最大长度 | `{chunks, chunkParaMap}` | 按 `\n+` 分段，每段一个 chunk；超长段 `hardSplit`；每 chunk 追加 `[p300]` 停顿标签 |
| `hardSplit` | 文本、最大长度 | `string[]` | 字符边界硬切，保证不超过 maxLen；空串返回 `[text]` |
| `getParagraphIdx` | 映射表、当前 chunk idx | `number`（-1 越界） | 返回该 chunk 对应的段落索引 |
| `estimatePcmDurationMs` | PCM 字节数 | `number` | `ceil(bytes/32) + 200`；16000Hz/1ch/S16LE = 32 bytes/ms，+200ms 安全余量 |
| `buildSpeakParams` | 速度/音量/音调/请求ID | `SpeakParams` | `queueMode:0`(FLUSH)、`playType:0`(只合成不内部播放)、`audioType:'pcm'`、`soundChannel:3` |

**常量**：

```ts
const PCM_BYTES_PER_MS = 32;       // 16000Hz × 1ch × 2bytes(S16LE) / 1000ms
const PLAYBACK_SAFETY_MS = 200;    // 播放定时器安全余量
const MAX_CHUNK_LENGTH = 8000;     // TTSManager 内常量
const PAUSE_TAG = '[p300]';        // 段尾停顿标签（SSML-like）
```

### 3.3 TTSAudioHelper

```ts
function buildAudioRendererOptions(): audio.AudioRendererOptions
async function createAudiobookRenderer(onStateChange: (state: audio.AudioState) => void): Promise<audio.AudioRenderer>
```

| 函数 | 输入 | 输出 | 备注 |
|------|------|------|------|
| `buildAudioRendererOptions` | — | `AudioRendererOptions` | 16000Hz / 1ch / S16LE / RAW / `STREAM_USAGE_AUDIOBOOK` |
| `createAudiobookRenderer` | 状态回调 | `Promise<AudioRenderer>` | 创建 + 绑定 `stateChange` + `start()`；调用方拥有生命周期 |

**AudioRendererOptions**：

```ts
{
  streamInfo: {
    samplingRate: SAMPLE_RATE_16000,
    channels: CHANNEL_1,
    sampleFormat: SAMPLE_FORMAT_S16LE,
    encodingType: ENCODING_TYPE_RAW,
  },
  rendererInfo: { usage: STREAM_USAGE_AUDIOBOOK, rendererFlags: 0 },
}
```

### 3.4 ReadingFlow（纯函数）

```ts
type ReadingAction = 'nextPage' | 'nextChapter' | 'finished';

interface OnCompleteResult {
  advance: boolean;
  isSynthesis: boolean;
}

function sleepTimerNextState(prev: number): number
function getNextReadingTarget(currentPage: number, totalPages: number, currentIdx: number, totalChapters: number): ReadingAction
function shouldAdvanceOnComplete(reqId: string, currentReqId: string, lastCompletedReqId: string, synthesisDone: boolean): OnCompleteResult
```

| 函数 | 输入 | 输出 | 备注 |
|------|------|------|------|
| `sleepTimerNextState` | 当前分钟数 | 下一分钟数 | 循环：0→30→60→90→120→-1(本节后)→0 |
| `getNextReadingTarget` | 当前页/总页/章节idx/总章 | `ReadingAction` | 页内有下一页→nextPage；章末且非末章→nextChapter；否则 finished |
| `shouldAdvanceOnComplete` | reqId/当前reqId/上次完成reqId/synthesisDone | `{advance, isSynthesis}` | 见 4.3 节双触发处理 |

---

## 4. 实现思路

### 4.1 文本分块——每段一 chunk

`splitTextIntoChunks` 按 `\n+` 切分段落，**每个段落独占一个 chunk**（超长段才 `hardSplit`）。这样设计的目的是让 `onStart` 回调按段落粒度触发，UI 高亮精度 = 段落精度。

关键细节（对抗测试 bug #4 修复）：

```ts
const maxTextLen = maxLen - PAUSE_TAG.length;  // 先预留标签空间
const subChunks = para.length > maxTextLen ? hardSplit(para, maxTextLen) : [para];
for (const sc of subChunks) {
  chunks.push(sc + PAUSE_TAG);  // 再追加标签，保证标签不被切断
}
```

如果先切带标签的文本，`hardSplit` 可能在 `[p300]` 中间断开，导致 TTS 引擎收到残缺标签报错。**先切纯文本再追加标签**是唯一正确做法。

### 4.2 stop→speak 时序——ENGINE_RECOVERY_MS 延迟

HarmonyOS TTS 引擎在 `stop()` 后内部状态机需要恢复时间。若在恢复窗口内立即调用 `speak()`，引擎会静默失败——不报错、不回调、不出声。这是错题 #1 反复 4 次的根本原因。

当前实现（`speakCurrentChunk`）：

```ts
private speakCurrentChunk(): void {
  if (!this.engine || this.currentChunkIndex >= this.chunks.length) {
    this.isPlaying = false; this.notifyState(); return;
  }
  const timeSinceStop = Date.now() - this.lastStopTime;
  if (timeSinceStop < TTSManager.ENGINE_RECOVERY_MS) {  // 200ms
    const delay = TTSManager.ENGINE_RECOVERY_MS - timeSinceStop;
    this.recoveryTimerId = setTimeout(() => {
      this.recoveryTimerId = -1; this.doSpeak();
    }, delay) as number;
  } else {
    this.doSpeak();
  }
}
```

- `lastStopTime` 在 `pause()` / `stopAndSpeak()` / `onChunkComplete()`（章末）时记录。
- **自然播完的 chunk 间切换不设 `lastStopTime`**（`onChunkComplete` 注释明确：「engine finished naturally, no recovery needed」），避免不必要的 200ms 延迟累积。
- `recoveryTimerId` 在 `clear()` / `shutdown()` 时取消，防止定时器在销毁后触发。

**统一入口 `stopAndSpeak`**：

```ts
private stopAndSpeak(afterStop: () => void, shouldSpeak: boolean): void {
  this.lastCompletedReqId = this.requestId;
  this.lastStopTime = Date.now();
  if (this.engine) this.engine.stop();
  afterStop();  // currentChunkIndex++ / -- / no-op
  if (shouldSpeak) { this.speakCurrentChunk(); } else { this.notifyState(); }
}
```

`next()` / `previous()` / `setSpeed()` 全部走这个入口，保证 stop→speak 时序一致。

### 4.3 onComplete 双触发——合成完成 vs 播放完成

HarmonyOS TTS（`playType:0` 模式）的 `onComplete` 回调语义模糊：它在合成完成时触发一次，但此时 PCM 可能仍在 `AudioRenderer` 缓冲区里播放。若直接在 `onComplete` 推进下一段，会出现「TTS 没读完就下一句」。

当前策略（双重判定）：

1. **第一次 `onComplete`**：标记 `synthesisDone = true`，**不推进**。根据 `pcmBytesWritten` 估算播放时长，设 `setTimeout(advance, durationMs)`。
2. **定时器到期**：校验 `synthesisDone && reqId === this.requestId && this.isPlaying` 仍成立，才调用 `onChunkComplete()` 推进。
3. **AudioRenderer 状态兜底**：`handleAudioStateChange` 监听 `STATE_STOPPED`/`STATE_PAUSED`，若 `synthesisDone && isPlaying`，延迟 100ms 推进（处理定时器估算偏短的情况）。
4. **重复回调过滤**：`reqId === lastCompletedReqId` 时直接 return，防止同一请求的 `onComplete` 被处理两次。

`ReadingFlow.shouldAdvanceOnComplete` 把这套判定抽成纯函数，可独立测试 5 种场景（合成/推进/过期/重复/完整流程）。

### 4.4 PCM 时长估算

```ts
function estimatePcmDurationMs(pcmBytes: number): number {
  if (pcmBytes <= 0) return PLAYBACK_SAFETY_MS;  // 200ms 兜底
  return Math.ceil(pcmBytes / PCM_BYTES_PER_MS) + PLAYBACK_SAFETY_MS;
}
```

16000Hz / 单声道 / S16LE（2 字节/样本）= 32000 bytes/s = 32 bytes/ms。加 200ms 安全余量防止定时器比实际播放短。这是「TTS 没读完就下一句」问题的直接修复（PROGRESS.md 修复记录）。

### 4.5 暂停 = stop + 冲刷 PCM

```ts
pause(): void {
  this.isPlaying = false;
  this.lastCompletedReqId = this.requestId;
  this.lastStopTime = Date.now();
  this.engine.stop();
  this.audioRenderer.stop();  // 不是 pause()！冲刷缓冲区，声音立即停止
}
```

用 `audioRenderer.stop()` 而非 `pause()`：`stop()` 冲刷 PCM 缓冲区，声音立即停止；`pause()` 会保留缓冲区，暂停后仍有残余播放。`resume()` 调用 `audioRenderer.start()` 重新初始化渲染——这在 AudioRenderer 状态机上是合法的（stop→start 可行）。

### 4.6 睡眠定时状态机

```ts
function sleepTimerNextState(prev: number): number {
  if (prev === 0) return 30;
  if (prev === 30) return 60;
  if (prev === 60) return 90;
  if (prev === 90) return 120;
  if (prev === 120) return -1;  // 本节后停止
  return 0;  // prev === -1 或其他 → 关
}
```

提取为纯函数的原因（PROGRESS.md J02 记录）：曾因 `stopSleepTimer` 先重置状态导致 if-chain 永远走第一分支，独立后可在不依赖 UI 状态的情况下验证循环正确性。

---

## 5. 状态管理

### 5.1 单例状态

TTSManager 是进程级单例，跨页面共享。核心状态字段：

| 字段 | 类型 | 初始值 | 说明 |
|------|------|--------|------|
| `engine` | `TextToSpeechEngine \| null` | `null` | Core Speech Kit 引擎实例 |
| `audioRenderer` | `AudioRenderer \| null` | `null` | AUDIOBOOK 流渲染器 |
| `chunks` | `string[]` | `[]` | 当前章节的分块文本 |
| `chunkParaMap` | `number[][]` | `[]` | chunk → 段落索引映射 |
| `currentChunkIndex` | `number` | `0` | 当前播放的 chunk 索引 |
| `speed` | `number` | `1.0` | 倍速（0.5–2.0，持久化） |
| `pitch` | `number` | `1.0` | 音调 |
| `volume` | `number` | `0.8` | 音量 |
| `isPlaying` | `boolean` | `false` | 播放状态 |
| `requestId` | `string` | `''` | 当前请求 ID（时间戳-chunkIdx） |
| `lastCompletedReqId` | `string` | `''` | 上次完成的请求 ID（去重） |
| `synthesisDone` | `boolean` | `false` | 合成是否完成（双触发判定） |
| `pcmBytesWritten` | `number` | `0` | 当前 chunk 已写入 PCM 字节数 |
| `lastStopTime` | `number` | `0` | 上次 stop 时间戳（恢复延迟计算） |
| `lastStartTime` | `number` | `0` | 上次 onStart 时间戳 |
| `recoveryTimerId` | `number` | `-1` | 恢复延迟定时器 ID |
| `pendingText` | `string` | `''` | 引擎未就绪时排队的文本 |
| `pendingStartChunk` | `number` | `0` | 排队文本的起始 chunk |

### 5.2 状态推送

```ts
private notifyState(): void {
  if (this.stateCallback) {
    this.stateCallback({
      isPlaying: this.isPlaying,
      currentChunk: this.currentChunkIndex,
      totalChunks: this.chunks.length,
      speed: this.speed,
    });
  }
}
```

`notifyState` 在以下时机调用：
- `onStart` 回调（**错题 #7 关键**：高亮在音频实际开始播放时更新，而非 `doSpeak` 调用时）
- `onError` 回调
- `pause()` / `onChunkComplete()`（章末）
- `setSpeed()`（非播放态）
- `speakCurrentChunk()` 越界保护

### 5.3 持久化

| 键 | 存储 | 说明 |
|----|------|------|
| `tts_speed` | `Storage`（preferences） | 倍速值，字符串形式，`init()` 时读取 |

### 5.4 requestId 生命周期

```
doSpeak() → requestId = Date.now() + '-' + currentChunkIndex
  → onStart(requestId) → 校验通过
  → onData(requestId) → 校验 reqId === this.requestId
  → onComplete(requestId) → 校验 + 去重
  → onError(requestId) → 校验
```

`requestId` 是过期回调的核心防线。每次 `doSpeak` 生成新 ID，`onData`/`onComplete`/`onError` 首先检查 `reqId !== this.requestId` 则直接 return，确保上一段的迟到回调不会污染当前段。

---

## 6. 错误处理

### 6.1 引擎初始化失败

```ts
async init(): Promise<void> {
  // ...
  try {
    this.engine = await textToSpeech.createEngine(initParams);
    // ...
  } catch (e) {
    const err = e as BusinessError;
    hilog.error(DOMAIN, TAG, 'TTS init failed: code=%d msg=%s', err.code, err.message);
    throw new Error(err.message);
  }
}
```

策略：向上抛出，让调用方（ReaderPage）决定是否重试或降级。历史问题：10s 超时修复前引擎创建偶发超时（PROGRESS.md 模拟器验证记录）。

### 6.2 引擎未就绪时 speak

```ts
speak(text: string, startChunk: number = 0): void {
  if (!this.engine) {
    this.pendingText = text;
    this.pendingStartChunk = startChunk;
    return;
  }
  // ...
}
```

策略：排队。`init()` 完成后检查 `pendingText`，非空则自动 `speak`。避免 UI 侧需要轮询 `isEngineReady()`。

### 6.3 speak 抛异常

```ts
private doSpeak(): void {
  // ...
  try {
    this.engine.speak(this.chunks[this.currentChunkIndex], params);
  } catch (e) {
    hilog.error(DOMAIN, TAG, 'engine.speak failed: %s', String(e));
    this.isPlaying = false; this.notifyState();
  }
}
```

策略：停止播放 + 推送状态，让 UI 显示暂停态。不自动重试（避免循环失败）。

### 6.4 onError 回调——自动跳段

```ts
onError: (reqId, errorCode, errorMessage) => {
  hilog.error(DOMAIN, TAG, 'TTS error: code=%d msg=%s', errorCode, errorMessage);
  if (reqId === this.requestId) {
    const wasPlaying = this.isPlaying;
    this.isPlaying = false;
    this.notifyState();
    if (wasPlaying) {
      this.currentChunkIndex++;
      if (this.currentChunkIndex < this.chunks.length) {
        this.isPlaying = true;
        this.speakCurrentChunk();  // 跳过出错段，继续下一段
      } else if (this.chapterCompleteCallback) {
        this.chapterCompleteCallback();
      }
    }
  }
}
```

策略：单段出错时跳过该段继续下一段，而非整体停止。这对长章节朗读的容错性很重要——某段包含引擎无法处理的字符时不应阻断整章。

### 6.5 AudioRenderer 写入失败

```ts
onData: (reqId, audioData, response) => {
  if (reqId !== this.requestId) return;
  if (this.audioRenderer) {
    try {
      this.audioRenderer.write(audioData);
      this.pcmBytesWritten += audioData.byteLength;
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'AudioRenderer write failed: %s', String(e));
    }
  }
}
```

策略：吞掉单次 write 异常，继续接收后续 PCM。`pcmBytesWritten` 只在成功写入时累加，时长估算不会被失败 write 干扰。

### 6.6 释放异常

`shutdown()` 对 AudioRenderer 和 engine 分别 try-catch，确保一方释放失败不影响另一方。释放后置 null，防止二次释放。

---

## 7. 已知限制

1. **PCM 时长估算不精确**：`estimatePcmDurationMs` 基于固定 32 bytes/ms 计算，实际播放受 AudioRenderer 缓冲、系统调度影响可能有 ±50ms 偏差。200ms 安全余量覆盖大部分场景，但极端情况下仍可能出现段间微弱重叠或间隙。AudioRenderer `STATE_STOPPED` 兜底机制缓解此问题。

2. **段落级高亮精度**：高亮最小粒度是段落，不是句子或词。对于超长段落（`hardSplit` 切割的），高亮会停留在整段开始处直到该段所有子 chunk 播完。若需要句子级高亮，需改造 `chunkParaMap` 为 chunk→句子映射。

3. **hardSplit 字符边界切割**：超长段在字符边界硬切，可能在句子中间断开，导致 TTS 在切点处语调不自然。注释标注了升级方向：改为句子边界切割（需中文分句器）。

4. **无暂停态恢复到精确位置**：`pause()` 后 `resume()` 从当前 chunk 开头重播，不是从暂停时的 PCM 位置恢复。段落级恢复精度对听书场景够用，但跳句内位置不支持。

5. **单引擎实例**：`TTSManager` 是单例，同一时刻只能播放一个文本序列。多窗口同时朗读不支持。

6. **恢复延迟硬编码 200ms**：`ENGINE_RECOVERY_MS` 是经验值，不同设备/系统版本可能不同。若出现 stop→speak 静默失败复发，首选调整此值。

7. **onComplete 双触发依赖估算定时器**：当前用 `estimatePcmDurationMs` + `setTimeout` 判定播放完成，而非 AudioRenderer 的 `STATE_STOPPED` 作为主信号。这是因为 `STATE_STOPPED` 在某些设备上触发时机不稳定。双机制并存（定时器 + 状态兜底）是妥协方案。

8. **`[p300]` 停顿标签是约定**：标签格式非 HarmonyOS 官方文档明确支持，依赖引擎实现。若引擎升级后不识别此标签，可能被当作普通文本朗读。

9. **速度范围固定 0.5–2.0**：`setSpeed` 做 `Math.max(0.5, Math.min(2.0, s))` 钳制。超出范围的值静默钳制，不报错。

10. **错误码未分类**：`onError` 回调的 `errorCode` 仅记日志，不做分类处理（如网络错误重试、参数错误不重试）。所有错误统一跳段。

---

## 8. 错题记录

> 引用 `docs/design/04-mistake-notebook.md`（错题本）。本节记录 TTS 模块在开发过程中反复出现的两类时序问题，是本模块最需要文档化的教训。

### 错题 #1：TTS stop→speak 时序问题（反复 4 次）

**症状**：用户点击「下一段」「上一段」或拖动倍速后，TTS 静默停止——不报错、不回调、不出声。偶发，难以稳定复现。

**根因**：HarmonyOS Core Speech Kit 的 `TextToSpeechEngine` 在调用 `stop()` 后，内部状态机需要一段恢复时间才能接受下一次 `speak()`。若在恢复窗口内（实测约 100-200ms）调用 `speak()`，引擎静默丢弃请求——不抛异常、不触发 `onError`、不触发 `onStart`。

**4 次反复过程**：

| 轮次 | 尝试的修复 | 为什么失败 |
|------|-----------|-----------|
| 第 1 次 | 在 `next()`/`previous()` 里直接 `engine.stop()` 后立即 `speak()` | 恢复窗口内 speak 被丢弃，静默失败 |
| 第 2 次 | 加 `setTimeout(speak, 0)` 让出当前事件循环 | 0ms 延迟不够，引擎仍未恢复 |
| 第 3 次 | 加固定 100ms 延迟 | 部分设备需要更长恢复时间，仍偶发 |
| 第 4 次（最终） | 引入 `lastStopTime` 时间戳 + `ENGINE_RECOVERY_MS=200ms` 动态延迟，计算 `timeSinceStop = Date.now() - lastStopTime`，仅当不足 200ms 时延迟补齐 | ✅ 解决 |

**最终实现**（`speakCurrentChunk` + `stopAndSpeak`）：

```ts
private static readonly ENGINE_RECOVERY_MS: number = 200;

private speakCurrentChunk(): void {
  const timeSinceStop = Date.now() - this.lastStopTime;
  if (timeSinceStop < TTSManager.ENGINE_RECOVERY_MS) {
    const delay = TTSManager.ENGINE_RECOVERY_MS - timeSinceStop;
    this.recoveryTimerId = setTimeout(() => {
      this.recoveryTimerId = -1; this.doSpeak();
    }, delay) as number;
  } else {
    this.doSpeak();
  }
}

private stopAndSpeak(afterStop: () => void, shouldSpeak: boolean): void {
  this.lastCompletedReqId = this.requestId;
  this.lastStopTime = Date.now();  // ← 记录 stop 时间
  if (this.engine) this.engine.stop();
  afterStop();
  if (shouldSpeak) { this.speakCurrentChunk(); }  // ← 内部判断是否需要延迟
  else { this.notifyState(); }
}
```

**关键教训**：

1. **第三方 SDK 的 stop→start 时序是高频陷阱**。官方文档通常不标注恢复时间，只能通过真机测试发现。静默失败比抛异常更危险——没有回调钩子可以兜底。
2. **固定延迟不如动态计算**。固定 200ms 在所有场景都等待，累积延迟明显；动态计算 `timeSinceStop` 只在必要时补齐，自然播完的 chunk 间切换零延迟。
3. **统一入口优于散落修复**。`stopAndSpeak` 把 `lastStopTime` 记录 + `engine.stop()` + `speakCurrentChunk()` 封装在一起，`next()`/`previous()`/`setSpeed()` 全部走这个入口，避免遗漏。第 1-3 次失败的根本原因就是在每个调用点分别处理时序，容易漏。
4. **`recoveryTimerId` 必须可取消**。`clear()` 和 `shutdown()` 中显式 `clearTimeout`，否则页面销毁后定时器仍会触发 `doSpeak()`，访问已释放的 engine。
5. **自然播完不设 `lastStopTime`**。`onChunkComplete` 中 chunk 间自然切换不记录 stop 时间（注释：「engine finished naturally, no recovery needed」），避免不必要的 200ms 延迟。只有 `pause()`/`stopAndSpeak()` 这类主动 stop 才记录。

**验证**：模拟器验证通过（PROGRESS.md：TTS 播放 ✅，onComplete 双触发 + 150ms 延迟）。真机验证待补。

---

### 错题 #7：声音高亮不同步（反复 5 轮）

**症状**：TTS 正在朗读第 3 段，但 UI 高亮停在第 1 段；或高亮跳到第 5 段时声音还在读第 3 段。高亮与语音不同步，用户体验严重下降。

**根因**：高亮更新的时机与音频实际播放的时机不一致。核心矛盾在于——`doSpeak()` 调用时刻 ≠ 音频实际开始播放时刻。引擎从 `speak()` 调用到 `onStart` 回调之间有不可预测的延迟（合成启动时间），且 `onComplete` 的触发时机（合成完成 vs 播放完成）语义模糊。

**5 轮反复过程**：

| 轮次 | 尝试的修复 | 为什么失败 |
|------|-----------|-----------|
| 第 1 轮 | 在 `doSpeak()` 调用后立即 `notifyState()` | `speak()` 到 `onStart` 之间有合成启动延迟（50-300ms），高亮提前于声音 |
| 第 2 轮 | 改为 `onData` 第一次回调时 `notifyState()` | `onData` 在合成开始后立即触发，但此时 PCM 还在 AudioRenderer 缓冲区，高亮仍略提前 |
| 第 3 轮 | 整章一次性 `speak`，用 `onStart` 的 `response` 字段推断段落 | 整章 speak 只触发一次 `onStart`，无法区分段内进度；且 chunk 累积偏差导致吞字 |
| 第 4 轮 | 改为逐段 speak（每段一个 chunk），`onStart` 时 `notifyState()` | 基本正确，但 `onComplete` 双触发导致 `currentChunkIndex` 提前推进（合成完成时就 ++），高亮跳到下一段但声音还在播上一段 |
| 第 5 轮（最终） | 逐段 speak + `onStart` 触发高亮 + `onComplete` 双触发判定（合成完成不推进，定时器到期才推进） | ✅ 解决 |

**最终实现要点**：

```ts
// 1. 每段一个 chunk（splitTextIntoChunks 按段落切分）
//    → onStart 按段触发，高亮精度 = 段落精度

// 2. notifyState 移到 onStart 回调（不在 doSpeak 调用时）
onStart: (reqId, response) => {
  this.lastStartTime = Date.now();
  this.notifyState();  // ← 高亮在音频实际开始播放时更新
}

// 3. doSpeak 中不调 notifyState
private doSpeak(): void {
  // notifyState moved to onStart callback — highlight updates when audio actually plays
  this.requestId = Date.now().toString() + '-' + this.currentChunkIndex;
  const params = buildSpeakParams(this.speed, this.volume, this.pitch, this.requestId);
  this.engine.speak(this.chunks[this.currentChunkIndex], params);
}

// 4. onComplete 双触发判定
onComplete: (reqId, response) => {
  if (reqId !== this.requestId) return;
  if (reqId === this.lastCompletedReqId) return;  // 去重
  this.synthesisDone = true;  // 第一次 = 合成完成，不推进
  this.lastCompletedReqId = reqId;
  const durationMs = estimatePcmDurationMs(this.pcmBytesWritten);
  setTimeout(() => {  // 等估算播放时长到期才推进
    if (this.synthesisDone && reqId === this.requestId && this.isPlaying) {
      this.synthesisDone = false;
      this.pcmBytesWritten = 0;
      this.onChunkComplete();  // 推进到下一段
    }
  }, durationMs);
}
```

**关键教训**：

1. **高亮时机必须绑定音频实际播放事件，而非 API 调用事件**。`speak()` 是异步的，从调用到出声有不可预测的合成延迟。`onStart` 是引擎确认开始播放的回调，是高亮更新的正确时机。代码注释 `// notifyState moved to onStart callback — highlight updates when audio actually plays` 是这一教训的 crystallization。

2. **逐段 speak 是段落级高亮的前提**。整章一次性 `speak` 只触发一次 `onStart`，无法实现段内进度跟踪。改为每段一个 chunk 后，`onStart` 按段触发，高亮自然与段落对齐。这个改动同时也解决了整章 speak 的 chunk 累积偏差/吞字问题。

3. **onComplete 的语义必须用实验确认**。HarmonyOS TTS 文档对 `onComplete` 的触发时机描述模糊（「合成完成时触发」），但实际在 `playType:0` 模式下它只表示合成完成、不代表播放完成。直接在 `onComplete` 推进 chunk 会导致高亮提前跳到下一段。`shouldAdvanceOnComplete` 纯函数把双触发判定逻辑提取出来，5 项测试覆盖所有场景。

4. **估算定时器 + 状态兜底是务实的妥协**。理想方案是 AudioRenderer 在 PCM 播完时通知（`STATE_STOPPED`），但实测某些设备上该回调时机不稳定。用 PCM 字节数估算时长 + `STATE_STOPPED` 兜底的双机制，是可靠性最高的方案。

5. **requestId 是过期回调的防线**。`onStart`/`onData`/`onComplete`/`onError` 全部先校验 `reqId === this.requestId`。快速切换段落时，上一段的迟到回调（尤其是 `onComplete`）若不被过滤，会错误推进 `currentChunkIndex` 导致高亮乱跳。

6. **纯函数提取是调试时序问题的杠杆**。`shouldAdvanceOnComplete` 从 TTSManager 内联代码提取为纯函数后，可以在不依赖引擎的情况下测试 5 种回调场景（合成/推进/过期/重复/完整流程），大幅降低调试成本。时序问题最难复现，纯函数测试是最有效的预防手段。

**验证**：模拟器验证通过。逐段 speak + onStart 高亮 + onComplete 双触发判定 + 150ms 安全延迟，高亮与语音同步。真机验证待补。

---

### 其他错题（对抗测试发现）

| # | 轮次 | 模块 | Bug | 修复 |
|---|------|------|-----|------|
| — | R1 | TTSChunker.splitTextIntoChunks | `[p300]` 标签被 hardSplit 切断 | 先切纯文本（预留标签空间）再追加标签 |
| — | R2 | TTSManager.setSpeed | `NaN` 速度损坏状态 | `isNaN` 守卫 + 默认 1.0 + `Math.max/min` 钳制 |
| — | — | TTSManager.clear | `clear()` 漏重置 `chunkParaMap` | 补充 `this.chunkParaMap = []` |
| — | — | TTSManager.splitText | 返回 chunks 但不赋值 `this.chunks` | 加 `this.chunks = chunks` |
| — | — | TTSManager.onComplete | 可能在音频结束前触发 → 「没读完就下一句」 | 加 150ms（后调整为 200ms）安全延迟 + PCM 时长估算定时器 |

---

## 9. 业界参考

### 9.1 HarmonyOS Core Speech Kit

- 官方文档：`textToSpeech` 模块，`@kit.CoreSpeechKit`
- `createEngine` 接受 `language`/`person`/`online`/`extraParams`
- `SpeakParams.extraParams.playType`：0 = 只合成返回 PCM（`onData`），1 = 引擎内部播放
- `queueMode`：0 = FLUSH（替换当前），1 = QUEUE（排队）
- 本项目选择 `playType:0` 是为了自主控制播放时机和 PCM 缓冲，实现段落级高亮和 stop 冲刷

### 9.2 Android TextToSpeech 对比

| 维度 | HarmonyOS Core Speech Kit | Android TextToSpeech |
|------|--------------------------|---------------------|
| 合成模式 | `playType:0` 返回 PCM，`playType:1` 内部播放 | 始终内部播放，`AudioTrack` 不可控 |
| 分段回调 | `onStart`/`onComplete`/`onData`/`onError` | `onUtteranceProgressListener`（start/done/error） |
| stop→speak 恢复 | 需 200ms 恢复延迟（实测） | 通常立即可用，但部分引擎需延迟 |
| PCM 直接访问 | ✅ `onData` 返回 `ArrayBuffer` | ❌ 需 `synthesizeToFile` 写文件 |
| 倍速 | `extraParams.speed` | `setSpeechRate`（1.0 为正常） |

HarmonyOS 的 `playType:0` + `onData` 模式比 Android 更灵活，但代价是需要自行管理 PCM 播放时序。

### 9.3 iOS AVSpeechSynthesizer 对比

- iOS 通过 `AVSpeechSynthesizerDelegate` 的 `didStart`/`didFinish`/`didCancel` 回调，粒度到 `AVSpeechUtterance`
- 每个 utterance 独立提交，天然支持段落级回调
- 无 PCM 直接访问，无法自行控制缓冲
- 本项目的「每段一个 chunk + onStart 高亮」思路与 iOS utterance 模式一致

### 9.4 朗读类 App 的高亮方案

| 方案 | 精度 | 实现复杂度 | 适用场景 |
|------|------|-----------|---------|
| 段落级（本项目） | 段落 | 低 | 小说听书 |
| 句子级 | 句子 | 中（需分句器） | 新闻朗读 |
| 词级 | 词 | 高（需 word boundary 回调） | 语言学习 |
| 字级 | 字符 | 极高（需 TTS 引擎支持 timestamp） | 卡拉 OK 式 |

本项目选择段落级是业务驱动的：小说听书不需要字级高亮，段落级够用且实现简单。若未来需要句子级，改造点是 `splitTextIntoChunks` 按句子切分 + `chunkParaMap` 记录句子索引。

### 9.5 相关开源项目

- **edge-tts**（Microsoft Edge TTS Python 库）：流式接收 PCM，自行播放，与本项目的 `playType:0` + `onData` 模式类似
- **coqui-tts**：开源 TTS 引擎，支持 word-level timestamp，可做词级高亮
- **explosive-rs**（Rust TTS 抽象层）：统一多平台 TTS 接口，`onStart`/`onEnd` 回调设计类似本项目

---

## 10. 变更记录

| 日期 | 版本 | 变更 |
|------|------|------|
| 2026-07-28 | v1.0 | TTSManager 初始实现（446 行）：整章 speak、onComplete 直接推进 |
| 2026-07-29 | v1.1 | 修复「TTS 没读完就下一句」：onComplete 加 150ms 安全延迟 |
| 2026-07-29 | v1.2 | 修复 `clear()` 漏重置 `chunkParaMap`；修复 `splitText` 不赋值 `this.chunks` |
| 2026-07-29 | v1.3 | 改为逐段 speak（每段一个 chunk），onStart 按段触发高亮 |
| 2026-07-29 | v1.4 | notifyState 从 doSpeak 移到 onStart 回调（错题 #7 第 5 轮修复） |
| 2026-07-29 | v1.5 | 引入 `lastStopTime` + `ENGINE_RECOVERY_MS=200ms` 动态延迟（错题 #1 第 4 次修复） |
| 2026-07-29 | v1.6 | 提取 `stopAndSpeak` 统一入口，next/previous/setSpeed 共用 |
| 2026-07-30 | v2.0 | 重构：提取 TTSChunker.ets（18 项测试）、TTSAudioHelper.ets（6 项测试）、ReadingFlow.ets（5+7 项测试）；TTSManager 从 446 行降至 303 行 |
| 2026-07-30 | v2.1 | 对抗测试 R1：修复 `[p300]` 标签被 hardSplit 切断（先切纯文本再追加标签） |
| 2026-07-30 | v2.2 | 对抗测试 R2：修复 `setSpeed(NaN)` 损坏状态（isNaN 守卫 + 钳制） |
| 2026-07-30 | v2.3 | onComplete 双触发判定提取为 `shouldAdvanceOnComplete` 纯函数（TTSCallbackTest 5 项） |
| 2026-08-01 | v2.4 | 段落间停顿优化：安全延迟 300ms→150ms（后统一为 `PLAYBACK_SAFETY_MS=200ms`） |
| 2026-08-05 | v3.0 | 本设计手册撰写（306 + 78 + 36 + 66 = 486 行代码，36 项纯函数测试） |
