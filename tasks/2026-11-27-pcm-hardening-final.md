# PCM 自渲染打磨 · 最终报告（2026-11-27）

## 当前架构（唯一，不再有第二套）

`textToSpeech(playType:0)` 只负责把文本合成成 PCM；`onData` 交给 `PcmAudioRenderer` 播放。
**播放完成由 App 自己判定**：`onComplete(type=0)` 只表示合成给完，`type=1` 永不推进；
一段结束 = 合成完成 + PCM 队列耗尽 + renderer `drain()` 完成。
不存在系统播放回退，也没有 `PCM_SELF_PLAYBACK` 开关。

## 本轮打磨项

| 项 | 为什么 | 实现与证据 |
|---|---|---|
| 真实采样率 | 不能假设永远是 16kHz：以 `onStart.sampleRate` 启动 renderer | `TTSManager.startPcmRenderer(sampleRate)`；`pcm_renderer_startUsesActualSampleRate` |
| 尾音不重叠 | 旧段还没 drain 完就推进，会和新段首音重叠 | `drainThenFinish()` 在 drain/stop/release 后才 `onFinished()`；`pcm_renderer_finishWaitsForDrain` |
| 中断 attach/detach | 自渲染也必须响应系统音频中断，但不能形成依赖环 | `PcmInterruptPort` 由 `AVSessionManager` 注入 `AVPcmInterruptPort`（它已持有 `AudioInterruptHandler`）；`pcm_renderer_attachDetachOnStartAndStop` |
| 启动失败不死循环 | renderer 起不来不能无限重试，也不能静默切到另一套播放架构 | 只重试一次，失败即停并走 abortCallback；`PcmAudioRenderer.start` 失败 release |
| 依赖无环 | renderer 直接 import AudioInterruptHandler 会形成 TTSManager↔handler↔renderer 环 | 端口注入：AVSessionManager→AudioInterruptHandler、TTSManager→PcmAudioRenderer；depcruise 96/251/0 violations |

## 验证（离线）

- node UT：**769 PASS / 0 FAIL**（新增采样率、drain 等待、attach/detach、start/stop 竞态等 7 条 renderer 用例）
- `build.ps1 -Mode hap`：签名通过；`bash scripts/ci.sh`：**ALL GREEN**
- depcruise：**96 modules / 251 dependencies / 0 violations（无环）**
- lint / slop / arkui / doc-blackbox / consistency 全过；行数对账：96 文件 / 14499 行

## 文档与验证的边界（按这次统一）

- **代码结构/命名**：说明「做什么」——`PcmPlaybackBuffer` 管队列，`PcmAudioRenderer` 管播放。
- **UT**：证明「行为对不对」——完成判定、采样率、drain 顺序、attach/detach、失败释放。
- **注释**：只写「为什么」——为什么不能信 onComplete、为什么 drain 后才推进、为什么用端口注入避免环。
- **文档**：只保留跨模块边界与取舍——本报告、BB-01、constraints/overview/dependencies 的现状口径；不把测试过程推演写成设计。

## 未验证（不冒充已完成）

- 真机连续听不跳段、退后台/锁屏恢复、段间尾音与首音的实际听感（当前手机离线）。
- `onData` 在设备上的真实背压与尾音表现；当前只验证了逻辑与生命周期。
- 中文关键词搜索（`uitest` 注入中文无效）、人眼视觉/听感验收。

## 回滚

- 代码回滚：`git revert <本提交>`（不涉及第二套播放架构，回滚就是回到系统播放旧实现）。
- 本轮没有保留任何运行时回退开关；若要回退，只能按提交回滚，不要再新增「可选架构」分支。
