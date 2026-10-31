# 26 - TTS引擎哑死自动重建设计（startWatchdog）

> 2026-10-26 事故驱动设计。依据：`_briefs/14_tts_rebuild.md`、`doc_a0ca45359ca5_app_20261026.log`。

## 1. 事故根因（2026-10-26）

- 现象：`onStart(chunk=3/5)` 之后死寂 14 秒，无任何回调、无声音。
- 回前台后 `fgHealthCheck`（3 秒无推进）→ `forceRefresh` → `doSpeak(3)` **连 onStart 都没有**。
- 用户暂停/播放重试仍然无 onStart → 引擎对象已哑。
- 唯一恢复手段：杀 App 重启。

**根因结论**：系统 TTS 引擎长时间后台播放后**回调链冻结**（对象仍存活，speak 调用不抛错，但任何回调都不再来）。此时重发 speak 无效，唯一恢复 = **销毁重建引擎**。

## 2. 方案：startWatchdog（独立旁路）

**onStart 是"引擎真活"的唯一信号。** doSpeak 发出后 4 秒（正常 <200ms，30 倍余量）无 onStart → 判定引擎哑死 → `recreateEngine` 销毁重建 → 重读 `targetChunk`。

### 2.1 链路

```
doSpeak() 尾部 armStartWatchdog(4s定时器)
  ├─ onStart 到达 → disarmStartWatchdog（引擎真活，撤防）
  └─ 4秒到点 onStartWatchdogFired():
       ├─ 守卫: !isListening 或 state≠SPEAKING → ignore（用户已停/状态已变）
       ├─ rebuildCount≥1 → 放弃自动恢复: isListening=false + IDLE + logCritical（防死循环重建）
       ├─ rebuildCount++ + rebuilding=true（隔离旧引擎余波回调）
       ├─ await recreateEngine()（shutdown旧 → init()新）
       │    └─ 异常 → 放弃: isListening=false + IDLE
       ├─ !isListening → IDLE（重建期间用户暂停，无幻影SPEAKING）
       ├─ requestId 变化 → 跳过重读（重建窗口内新speak已被init的pendingText通道开读，防读两遍）
       └─ isWatchdogReread=true → speakTargetChunk()（重读targetChunk，重新arm）
```

### 2.2 覆盖所有 doSpeak 入口

arm 在 `doSpeak()` 尾部、disarm 在 `onStart()` 头部——speak/advance（onComplete 续读）/forceRefresh/stepBack 续读/换源重读全部自然覆盖，无需逐入口接线。

### 2.3 每段只重建 1 次

`rebuildCount` 预算：非重读的 doSpeak 重置为 0（新朗读请求重新计数）；watchdog 重读（`isWatchdogReread` 标记）不重置。重建后重读又超时 → `rebuildCount≥1` → 放弃自动恢复（引擎保留不销毁，用户手动点播放再试，此时 doSpeak 是新请求 → 预算重置 → 可再重建）。

## 3. 重建窗口的并发处理（rebuilding 标志）

`recreateEngine` 是 await 异步窗口，期间：

| 事件 | 处理 |
|------|------|
| 旧引擎余波 onComplete/onStop/onError | listener 头部 `rebuilding` 守卫忽略（旧引擎回调不可信） |
| 旧引擎 onStart | 不守卫（真活信号撤防总是安全，此时 timerId=-1 无害） |
| 用户 pause | `isListening=false` + disarm → handler 完成后归位 IDLE，不重读 |
| 用户翻页/换源（speakTargetChunk 族） | engine=null → **defer 暂存**（不误杀 isListening、不丢请求），重建完成后重读当前 targetChunk（已是新页内容） |
| 新 speak 请求 | engine=null → `pendingText` 暂存 → init() 引擎就绪后开读；requestId 护栏使 watchdog 跳过重读（防读两遍） |

**不改 3 状态机**：settle 协议/requestStopThen 全部原样；watchdog 是旁路，`requestStopThen` 在 engine=null 时走 `SPEAKING_noEngine_direct` 分支天然兼容。

## 4. 边界

- **后台场景**：定时器后台可触发，watchdog 照跑，重建后重读在后台继续（符合"后台连续听书"定位）。
- **doSpeak 抛异常路径**：isListening=false + IDLE → watchdog 到点被守卫忽略，无僵尸。
- **pause/clear/shutdown**：均 disarm，无僵尸定时器。

## 5. UT（tests/node/blocks/ttsmanager.ets → TTSStartWatchdogTest）

行为级测试：覆写 `startWatchdogMs=40` 缩短定时器、覆写 `recreateEngine` 注入可控新引擎（设备层无法注入，仅 Node 层覆盖，transpile 后 private 可直达）。

1. `watchdog_noOnStart_triggersRecreateEngine_andRereads` — 无onStart→重建+重读targetChunk
2. `watchdog_onStartArrives_disarm_noRebuild` — onStart到达→撤防不重建
3. `watchdog_rebuildRereadStillMute_givesUp_onlyOnce_isListeningFalse` — 重建后仍哑→只1次+放弃
4. `watchdog_pauseDuringRebuild_stopsAtIdle_noZombieTimer` — 重建期间暂停→IDLE无僵尸
5. `watchdog_flipDuringRebuild_deferred_newPageReadOnceAfterRebuild` — 重建期间翻页→defer→读新页
6. `watchdog_speakDuringRebuild_pendingTextChannel_noDoubleRead` — pendingText通道开读→reqId护栏防读两遍

## 6. 与既有恢复机制的关系

- `fgHealthCheck`（EntryAbility.onForeground，2026-10-23）：**触发重读**（forceRefresh）——不管引擎死活。
- `startWatchdog`（TTSManager，2026-10-26）：**引擎级恢复**（重读后仍无 onStart 才动引擎）——接力兜底。

时序：fgHealthCheck 先触发 forceRefresh → doSpeak → arm watchdog → 若引擎哑，4 秒后 watchdog 重建引擎。两层各管一段，互不重复。
