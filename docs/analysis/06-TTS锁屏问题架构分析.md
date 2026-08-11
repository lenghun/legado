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
  → elapsed = Date.now() - lastStartTime 包含冻结时间（9.5秒）
  → elapsed > minDur → 通过检查 → onChunkComplete → 推进段落
  → 同时 onStop 中的 setTimeout(恢复重播) 也触发
  → 两个恢复路径叠加 = 重读当前段
```

### 2.2 三个错误叠加

| # | 错误 | 说明 |
|---|------|------|
| 1 | onComplete(type=1) 误推进 | 冻结后引擎发 type=1，elapsed 包含冻结时间所以通过 minDur 检查 |
| 2 | onStop 中 setTimeout 恢复 | 锁屏时 onStop 触发 setTimeout，解冻后 setTimeout 执行重播当前 chunk |
| 3 | onForeground 中 resume | 如果加了前后台标记，onForeground 中 resume 会再播一次 |

**核心矛盾**：无法区分"真正播完"和"冻结后误报完成"的 type=1。

### 2.3 之前修复失败的原因

| 尝试 | 为什么失败 |
|------|-----------|
| elapsed < 100ms 拦截 | 锁屏时间长，elapsed 可能很大 |
| elapsed < minDur 拦截 | 冻结时间长于 minDur 时失效 |
| type=0 标记 lastCompletedReqId | 正常播放也有 type=0，会阻断正常推进 |
| 前后台标记 isBackground | onBackground 时机晚于 onComplete(type=0)，且 onForeground resume 和 setTimeout 恢复叠加 |

## 3. 架构方案

### 3.1 核心原则：不在锁屏期间做任何恢复

锁屏期间应用被冻结，setTimeout 不可靠，回调时序不可预测。唯一可靠的恢复时机是 **onForeground**。

### 3.2 方案：冻结感知 + onForeground 单一恢复点

**TTSManager 改动**：

1. 新增 `isBackground: boolean` 字段
2. `setBackground(true)` — 标记后台，**不设置 setTimeout 恢复**
3. `setBackground(false)` — 标记前台，调用 `resume()` 恢复当前 chunk
4. `onComplete(type=1)` — 如果 `isBackground === true`，直接 return 不推进
5. `onStop` — 如果 `isBackground === true`，不设置 setTimeout，只记录状态
6. `onError` — 如果 `isBackground === true`，不设置 setTimeout，只记录状态

**回调处理策略表**：

| 回调 | 前台 | 后台 |
|------|------|------|
| onComplete(type=0) | 忽略 | 忽略 |
| onComplete(type=1) | 正常推进 | **return，不推进** |
| onStop | 延迟恢复重播 | **只记录，不恢复** |
| onError | 延迟恢复重播 | **只记录，不恢复** |
| onForeground | — | setBackground(false) + resume() |
| onBackground | setBackground(true) | — |

**关键点**：
- 后台期间所有回调都不推进、不恢复
- 唯一恢复路径：onForeground → resume()
- resume() 调用 speakCurrentChunk() → doSpeak() → engine.speak()，重播当前 chunk
- 正常播放完全不受影响（前台时逻辑不变）

### 3.3 为什么这个方案不会引入新 bug

| 场景 | 行为 |
|------|------|
| 正常播放 chunk 完成 | 前台，onComplete(type=1) 正常推进 ✅ |
| 用户暂停 | pause() 设 isPlaying=false，onForeground 不会 resume ✅ |
| 锁屏 | setBackground(true)，所有回调不推进不恢复 ✅ |
| 解锁恢复 | onForeground → resume() → 重播当前 chunk ✅ |
| 锁屏后用户点暂停 | onStop 不恢复（后台），解锁后 isPlaying=false 不 resume ✅ |
| 手动翻页 | clear() 清空状态，不受影响 ✅ |

### 3.4 与之前方案的区别

之前方案在 onStop/onError 中设置 setTimeout 恢复，解冻后 setTimeout 和 onForeground resume 叠加导致重读。

新方案**只在 onForeground 恢复**，后台期间不做任何恢复操作。
