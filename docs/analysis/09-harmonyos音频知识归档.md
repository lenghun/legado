# HarmonyOS音频知识归档

> 来源：harmonyos-audio-focus仓库 + 官方样例验证
> 日期：2026-08-30

## 一、后台保活（对我们最重要）

### 现有方案
- `backgroundTaskManager.startBackgroundRunning(context, AUDIO_PLAYBACK, wantAgent)` ✅已实现
- AVSession + activate ✅已实现
- 心跳15秒 ✅已实现(v1.4.2)
- 静音AudioRenderer持焦点 ✅已实现

### 待验证改进点
1. **`setLaunchAbility(wantAgentObj)`** — AVSession创建后调用，从控制中心恢复App
2. **`BackgroundPlayMode.ENABLE_BACKGROUND_PLAY`** — API 24+，长时任务的补充
3. **`setWindowKeepScreenOn(true)`** — 播放时true，暂停时false，防CPU降频
4. **长时任务在play()启动、pause()/stop()时停止** — 跟播放状态绑定，不是全局

## 二、音频焦点策略

### 关键规则
- MUSIC/MOVIE/AUDIOBOOK之间默认策略为**STOP**（永久失焦点，不发送RESUME）
- ALARM/RINGTONE/VOICE_COMMUNICATION对MUSIC触发**PAUSE**→结束后**RESUME**
- NAVIGATION对MUSIC触发**DUCK**→结束后**UNDUCK**
- **INTERRUPT_HINT_RESUME的forceType一定是SHARE** — 系统不强制恢复，应用必须主动调play()/start()


### 实测补充（2026-10-18, v2.2.8装机日志）

DUCK/UNDUCK 不只来自导航类应用抢焦点——正常播音时系统自身也会高频交替发出（实测6秒DUCK×57/UNDUCK×28，最短10ms）。推测来源：系统对TTS流（16kHz合成流）周期性省电评估或与focusRenderer低音量保活流的焦点互动（[推断]，待进一步取证）。**结论：DUCK/UNDUCK事件频率不可假设为低频，handler必须幂等无副作用。**

### 我们应该用STREAM_USAGE_AUDIOBOOK
- 自动启用低功耗模式
- 配合`setAudioEffectMode(EFFECT_NONE)`进一步降功耗
- 当前可能用的是STREAM_USAGE_MUSIC，应该改为AUDIOBOOK

## 三、AudioRenderer静音并发

### 三种静音模式接口
- AVPlayer: `setMediaMuted`
- AudioRenderer(ArkTS): `setSilentModeAndMixWithOthers`
- OHAudio(C): `OH_AudioRenderer_SetSilentModeAndMixWithOthers`

### 关键pitfall
- 静音模式是renderer级别的，renderer重建后必须重新设置
- `on('audioInterrupt')`是正确事件名（不是`on('interrupt')`）
- AudioSession必须在renderer start之前activate

## 四、AVSession最佳实践

### 我们可能遗漏的
- `setLaunchAbility(wantAgentObj)` — 控制中心恢复App
- `setAVQueueItems` — 播放队列（章节列表）
- `setAVMetadata` — 设置标题/作者/封面

### 已有的
- `createAVSession(context, sessionId, 'audio')` ✅
- `activate()` ✅
- `setAVPlaybackState` ✅
- controller events: play/pause/playNext/playPrevious ✅

## 五、低功耗最佳实践

- `STREAM_USAGE_AUDIOBOOK` + `setAudioEffectMode(EFFECT_NONE)` — 听书专用低功耗
- `setWindowKeepScreenOn(true)` 播放时，`false` 暂停时
- PCM缓冲区要填满 — 静音间隙浪费功耗
- UIAbility生命周期: onForeground→create renderer; onBackground→pause

## 六、对当前App的改进建议（按优先级）

1. **检查STREAM_USAGE是否用AUDIOBOOK** — 如果用的MUSIC改为AUDIOBOOK
2. **加setLaunchAbility** — AVSession创建后调用，控制中心可恢复App
3. **加setWindowKeepScreenOn** — 播放时true防CPU降频
4. **RESUME事件主动恢复** — audioInterrupt RESUME时主动调play()
5. **AudioRenderer重建后重新设setSilentModeAndMixWithOthers** — 防止静音焦点丢失
