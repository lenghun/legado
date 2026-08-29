# TTS播放状态机设计

## 核心原则

**所见即所得：** 高亮哪段就读哪段。UI高亮的段落 = TTS正在播放的段落。

## 问题根因

当前有3个独立回调路径操作currentChunkIndex，互相干扰：
1. onComplete → onChunkComplete → currentChunkIndex++
2. onStop → speakCurrentChunk（不推进index）
3. audioInterrupt PAUSE/RESUME → pause()/resume()

锁屏时onComplete和onStop时序不确定，导致：
- onComplete先到 → index++ → 跨页 → onStop被SKIPPED → 跳段
- onStop先到 → 重播 → onComplete被SKIPPED → 新request回调丢失

## 状态机设计

### 状态字段
- `playingChunkIdx` — 当前正在播放的chunk index（唯一真相来源）
- `wasInterrupted` — 是否被系统中断（锁屏/音频抢占）
- `isUserPaused` — 是否用户主动暂停

### 回调处理规则

| 事件 | 条件 | 行为 |
|------|------|------|
| onStart | - | wasInterrupted=false, isSpeakingLock=true |
| onComplete type=1 | reqId匹配 && !wasInterrupted | playingChunkIdx++, 播下一段 |
| onComplete type=1 | reqId匹配 && wasInterrupted | 忽略（中断期间的complete不可信） |
| onComplete type=1 | reqId不匹配 | 忽略 |
| onStop | isPlaying && !isUserPaused | wasInterrupted=true, 重播当前chunk |
| onStop | isPlaying && isUserPaused | 忽略 |
| onStop | !isPlaying | 忽略 |
| audioInterrupt PAUSE | - | wasInterrupted=true, tts.pause() |
| audioInterrupt RESUME | wasPlayingBeforeInterrupt | 从当前chunk重播（不resume） |
| 用户点暂停 | - | isUserPaused=true, tts.pause() |
| 用户点播放 | - | isUserPaused=false, speakChapterPage()（从第一段） |

### 关键规则
1. **onComplete在中断期间不可信** — wasInterrupted=true时onComplete不推进index
2. **onStop重播时清空lastCompletedReqId** — 避免旧request回调干扰
3. **用户暂停/恢复走speakChapterPage** — 不走resume()，从当前页第一段重新读
4. **audioInterrupt RESUME走speakCurrentChunk** — 从当前chunk重播，不走resume()

## 场景验证

### 场景1：正常播放段落间
onComplete → wasInterrupted=false → playingChunkIdx++ → doSpeak ✅

### 场景2：锁屏中断
onStop → wasInterrupted=true → 重播当前chunk
onComplete来 → wasInterrupted=true → 忽略 ✅

### 场景3：锁屏时跨页
onComplete先到 → wasInterrupted=false → playingChunkIdx++ → 跨页 → speakPreloaded
onStop来 → wasInterrupted=true → 重播新页chunk 0 ✅

### 场景4：用户暂停后恢复
pause → isUserPaused=true
播放 → speakChapterPage → 从第一段重新读 ✅

### 场景5：翻页
speakChapter → speakChapterPage → 从新页第一段读 ✅

### 场景6：退出
aboutToDisappear → tts.pause() + clear() ✅
