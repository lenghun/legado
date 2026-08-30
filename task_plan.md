# v2.0.0 状态机驱动架构重构

## Goal
全盘审查App状态管理，把所有"逻辑动作控制"改为"状态机控制"，生成v2.0.0。

## Phases

### Phase 1: TTS播放状态机重构 ✅
- isListening（初始false）+ targetChunk（初始0）
- 删除: wasInterrupted, isSpeakingLock, lastStopTime, lastStartTime, lastSynthTime, lastCompleteTime, lastCompletedReqId, pendingText, pendingStartChunk, isPlaying
- onComplete: if isListening → targetChunk++ → 读targetChunk
- onStop: if isListening → 读targetChunk（不推进）
- pause(): isListening=false + engine.stop()
- speak(text): isListening=true + 主动调engine.speak
- clear(): 重置targetChunk=0 + isListening=false + 清空chunks

### Phase 2: 状态机纯函数更新
- shouldSkipOnComplete → isListening驱动
- shouldReplayOnStop → isListening驱动
- getFlipTtsAction → isListening驱动
- getTogglePlayAction → isListening驱动

### Phase 3: 其他模块适配
- ReaderPage: isPlaying → isListening, readingParaIdx跟随targetChunk
- ReaderPageControls: togglePlay用isListening
- ReaderPageHelper: speakChapterPage用isListening
- AudioInterruptHandler: wasPlayingBeforeInterrupt → isListening关联
- AVSessionManager: isListening替代isPlaying, 删除时间防抖
- EntryAbility: 删除markInterrupted调用
- FlipTtsAction: isPlaying → isListening

### Phase 4: 测试适配
- 更新Ability.test.ets中所有状态机测试
- 参数从isPlaying改为isListening

### Phase 5: 版本号 + 编译 + 测试 + 安装
- app.json5: 1.6.0 → 2.0.0
- StyleSpec: APP_VERSION 1.6.0 → 2.0.0
- run-all-tests.ps1
- build.ps1 -Mode hap
- install.ps1 -Device phone
- git commit + push

## Next Step
Phase 1: 重写TTSManager.ets
