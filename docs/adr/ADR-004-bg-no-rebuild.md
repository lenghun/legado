# ADR-004：退后台不再销毁重建 TTS 引擎

- **Status**：accepted（2026-11-07）
- **Context**：自 2026-10-28（17 号简报）起，退后台会 `shutdown + createSystemEngine + settle 200ms + 重读当前段`。
  用户反馈"切换后台重读的时间有点长"：引擎创建 1~3s，期间完全静默。
  当时的动机是根治三病（锁屏提前报完成 / 迟到余波 / 引擎哑死），但这些失效现在都有独立守护：
  `reqId` 闸门（旧回调一律丢弃）、`startWatchdog`（4s 无 onStart → 重建）、推进看门狗（5s 无推进 → 分级恢复）。
- **Decision**：
  1. 默认 `BG_PROACTIVE_REBUILD = false`：退后台**不动引擎**，只置 `bgSuspended`，让系统 TTS 继续播。
  2. 回前台调 `onAppForeground()`：不重建；仅当"该播但没在播"时补一次 `rereadCurrentChunk()`（走停稳协议）。
  3. 保留 legacy 路径（开关 = true）与 3 条对应 UT，便于回退与对照。
- **Consequences**：
  - 切后台不再有 1~3s 静默空档；代价是引擎真哑时靠看门狗兜底（最坏 4~5s 才恢复，但那是异常路径）
  - `[bgTiming]` 计时日志只在 legacy 路径输出；新路径靠 `[onAppBackground] keep engine` 与 `[onAppForeground]` 观测
- **Agent constraint**：
  - MUST NOT 重新引入"退后台主动重建"作为默认行为；需要时用开关并在本 ADR 记录理由
  - MUST 保持 `onAppForeground` 幂等：`SPEAKING` 状态一律不打断
  - 改动后 MUST 跑 `tests/node/blocks/ttsmanager.ets`（含 bgKeep/fgResume 三条）
