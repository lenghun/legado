# TTS 锁屏问题架构分析

> 2026-08-12 · 锁屏后 TTS 重读当前段问题

---

## 1. 问题现象

听书播放中按电源键锁屏 → 当前段读到一小半 → 解锁后当前段从头重读。

## 2. 根因分析

### 2.1 锁屏时序

```
正常播放中 → 按电源键锁屏
  → 系统发送 Freeze Notification 给应用进程
  → TTS 引擎被冻结（MediaServer: received Freeze Notification）
  → 引擎发送 onComplete(type=0) — 合成中断信号
  → 应用进程被冻结，setTimeout 被暂停

解锁 → 应用解冻
  → TTS 引擎发送 onComplete(type=1) — 误认为播放完成
  → 同时发送 onStop(type=1) — 系统停止信号
  → onComplete 先到 → onChunkComplete → 推进段落（跳段）
```

### 2.2 核心矛盾

无法区分"真正播完"和"冻结后误报完成"的 `onComplete(type=1)`：
- elapsed 检查不可靠（冻结时间不定）
- type=0 到 type=1 间隔不可靠（2.2秒也出现过）
- onBackground 时机晚于 onComplete

### 2.3 尝试过的失败方案

| # | 方案 | 为什么失败 |
|---|------|-----------|
| 1 | elapsed < 100ms 拦截 | 锁屏时间长，elapsed 可能很大 |
| 2 | elapsed < minDur 拦截 | 冻结时间长于 minDur 时失效 |
| 3 | type=0 标记 lastCompletedReqId | 正常播放也有 type=0，阻断正常推进 |
| 4 | 前后台标记 isBackground | onBackground 时机晚于 onComplete |
| 5 | synthGap < 500ms 检测 | 锁屏后间隔不可预测（2.2秒） |

## 3. 最终方案：pendingComplete 延迟推进 + onStop 取消

### 3.1 核心发现

**正常播放完成只有 `onComplete`，没有 `onStop`。锁屏冻结一定有 `onStop`。** 这是区分两者的可靠信号。

### 3.2 机制

```
onComplete(type=1) → 不立即推进，延迟 200ms
  → 200ms 内无 onStop → 正常推进（正常播放）
  → 200ms 内 onStop 来了 → 取消推进，恢复重播当前 chunk（锁屏冻结）
```

### 3.3 回调处理策略表

| 回调 | 正常播放 | 锁屏冻结 |
|------|---------|---------|
| onComplete(type=0) | 记录 synthTime，忽略 | 记录 synthTime，忽略 |
| onComplete(type=1) | 延迟200ms推进 | 延迟200ms，被onStop取消 |
| onStop | 不触发 | 取消pendingComplete + 恢复重播 |
| onStart | 记录startTime | — |

### 3.4 效果

| 场景 | 结果 |
|------|------|
| 正常播放 chunk 完成 | 200ms 延迟后推进 ✅ |
| 锁屏 | onStop 取消推进，恢复重播当前 chunk ✅ |
| 用户暂停 | pause() 设 isPlaying=false，onStop 不恢复 ✅ |
| 手动翻页 | clear() 清空 pendingComplete ✅ |

## 4. AVSessionManager 改进

静音 AudioRenderer 注册 `on('writeData')` 回调，系统需要音频数据时填充全 0 静音 PCM。让系统检测到音频活动，减少 `DOZE_BY_CONTINUOUS_DETECTION_FAILED` 冻结概率。

## 5. 已知限制

`playType:1` 系统播放模式，冻结后只能从 chunk 开头重播。完美断点续读需切 `playType:0` + AudioRenderer 自控 PCM，属架构级重构。

## 6. 变更记录

| 日期 | 版本 | 内容 |
|------|------|------|
| 2026-08-12 | v1 | 初版分析（5个失败方案） |
| 2026-08-12 | v2 | 最终方案：pendingComplete 延迟推进 + onStop 取消 |
