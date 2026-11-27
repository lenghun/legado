# PCM 自渲染：播放完成由自己判定（2026-11-27）

## 问题

`onComplete(type=1)` 只表示「播报结束」，而 `stop()`/被打断也会提前返回它（官方顺序：先 onComplete 后 onStop）。
旧实现据此 `targetChunk++`，导致「没读完的段被吞」。`reqId` 是最新的也挡不住，因为回调确实属于当前段。

## 方案

> **默认状态（自检后修正）**：`PCM_SELF_PLAYBACK = false`，即默认仍是系统播放；PCM 自渲染仅作可选实验路径。
> 原因：它尚未拿到真机连续播放/打断恢复证据，且仓库历史文档记载 v1 自播曾因断续被 v2 系统播放替代。

- `buildSpeakParams` 支持 `playType` 参数：`0=只合成返回 PCM`、`1=系统播放`（默认）。
- `PcmPlaybackBuffer`（`TtsPcmPlaybackFlow.ets`）记录 PCM 队列：只有 **合成完成 + 队列被 renderer 取空**
  才算这段真正播完（`checkFinished()`）。 playedMs 按真实交给 renderer 的字节数算。
- `PcmAudioRenderer` 用 `AudioRenderer` 播放 `onData` 的 PCM；收尾用 `drain()` 避免削尾音。
- `TTSListenerFactory`：PCM 模式下 `onComplete(type=1)` **不再推进**；`type=0` 只标记「合成给完」；
  所有 type 分支先过陈旧 reqId 闸门（含旧段 type=0 不得误标新段）。
- `TTSManager`：每段一个 `PcmAudioRenderer`，完成回调要求 reqId 仍是当前段才 `onChunkComplete()`；
  打断/换段/clear/shutdown 同时停 renderer；renderer 起不来时显式 `requestStopThen` 重读，回退系统播放。
- `PcmAudioRenderer` 生命周期（自检复审后补）：`writeData` 回调内只写数据，完成通知/drain/下一段 speak
  延后到回调外；create 期间被 stop 会 release 不 start；start 失败 release；stop 后 writer 补零。
  由 `tests/node/pcmrenderer.test.mjs` 用可注入 fake renderer 覆盖。

## 离线证据

- `tests/node/pcmplayback.test.mjs`：
  - `pcm_queueTakeSplitsAcrossChunks` / `pcm_notFinishedUntilSynthesisDoneAndQueueEmpty` /
    `pcm_emptyDataDoesNotAdvanceOrFinish` / `pcm_playedMsUsesRealBytesNotTextLength` / `pcm_resetDropsUnplayedData`
  - `pcm_onCompleteType1DoesNotAdvance`（stop 语义不再推进）
  - `pcm_onCompleteType0MarksSynthesisComplete` / `pcm_onDataForwardedOnlyForCurrentRequest` /
    `pcm_legacyModeStillAdvancesOnComplete`（回退路径不受影响）
- 全套 node UT：**766 PASS / 0 FAIL**
- `build.ps1 -Mode hap`：编译签名通过（含 typeCheck）
- `bash scripts/ci.sh`：ALL GREEN；depcruise 96 modules / 250 deps / 0 违例

## 未验证

- 真机连续听不跳段、退后台/锁屏恢复（当前手机离线，未拿到截图与日志）
- `AudioRenderer` 真机背压与尾音（`drain`）表现
- `onData` 实际返回的采样率/格式是否与 16kHz 单声道 S16LE 完全一致（实现按现有常量创建 renderer）

## 远端确认

- 提交 `9de1701` 已推送 `origin/master`（force-with-lease：先移除了误入的调试文件并修正 UT 计数）。
- `workflow_dispatch`（reason=`pcm-self-playback`）→ run `dc64437b`：**12 个 step 全部 COMPLETED**。

## 回退

`PCM_SELF_PLAYBACK = false`（`TTSManager.ets`）可切回旧系统播放；renderer 启动失败自动回退。
