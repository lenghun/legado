# TTS听书播放 Spec（baseline，源自v2.0.5/v2.1.8代码现状）

## Purpose

TTS三状态机朗读：停稳协议、翻页跨章续读、所见即所得高亮（SSOT）、后台播放。


## Requirements

### Requirement: TTS三状态机
系统 SHALL 以IDLE/SPEAKING/STOPPING三状态机驱动朗读，所有停止经requestStopThen统一入口。

#### Scenario: 停稳协议
- **WHEN** 任何stop请求发出
- **THEN** 进入STOPPING并启动300ms停稳守卫，onStop确认后run pendingAction，禁止无等待的异步stop（INV-05）

#### Scenario: 状态回调单槽
- **WHEN** onStateChange注册
- **THEN** 单槽回调，aboutToDisappear时清空；页面多实例压栈不得产生双重回调

### Requirement: 翻页与跨章续读
系统 SHALL 支持上翻回看、下翻续读。

#### Scenario: 上翻跨章停住
- **WHEN** 用户在章首上翻进入上一章
- **THEN** 设userNavPending，读完落点页停住（不自动续读）

#### Scenario: 下翻跨章自动续读
- **WHEN** 用户在章末下翻进入下一章
- **THEN** 不设userNavPending，自动续读新章

#### Scenario: 豁免一次性消费
- **WHEN** handlePageComplete触发且userNavPending已设
- **THEN** 消费标记并跳过本次自动推进，标记仅消费一次

### Requirement: 所见即所得（SSOT）
系统 SHALL 保证高亮段落=TTS正在读段落=targetChunk。

#### Scenario: 高亮跟随朗读
- **WHEN** TTS开始读某个chunk
- **THEN** 高亮定位到该chunk对应段落，内容标识驱动（禁流程控制+标志位）

#### Scenario: 阅读为主
- **WHEN** TTS任何环节失败
- **THEN** 阅读功能不受阻（听书是附加层），失败只报错不自动重试切换

### Requirement: 后台播放
系统 SHALL 在锁屏/后台时连续朗读。

#### Scenario: 退后台防跳段
- **WHEN** app进入后台
- **THEN** stepBack到当前chunk起点防锁屏跳段

#### Scenario: 长时任务双保险（v2.2.5+）
- **WHEN** 后台播放
- **THEN** AVSession + AUDIO_PLAYBACK长时任务 + focusRenderer 0.001音量40Hz真实播放；continuousTaskSuspend挂起回调刷PLAYING+唤醒renderer
- **历史**：v2.2.4及以前静音混音被判"无有效播放"→挂起→取消→杀（OH源码实锤）；v2.2.5双保险修复

### Requirement: 音频焦点中断处理（v2.2.8+）
系统 SHALL 对音频焦点事件分类处理：PAUSE/RESUME/STOP走播放控制，DUCK/UNDUCK只取证不动作。

#### Scenario: DUCK/UNDUCK幂等
- **WHEN** 系统高频发出DUCK/UNDUCK（实测6秒57次）
- **THEN** handler只记取证日志，不调resume/pause（duck只压音量；副作用挂高频事件=灾难，错题#19）

#### Scenario: 真焦点恢复
- **WHEN** INTERRUPT_HINT_RESUME且wasPlayingBeforeInterrupt=true（如电话结束）
- **THEN** tts.resume()从暂停位置继续
