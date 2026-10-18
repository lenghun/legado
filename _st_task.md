# 任务: 播放状态机事件溯源日志落地(v2.2.9)

先读设计文档: docs/design/播放状态机与事件溯源日志设计.md —— 严格按设计实现,不改设计。

## 改动1: FileLogger.ets 新增结构化事件API
- 新增 `logEvent(type: string, from: string, to: string, src: string, cause: string, ctx: string): void`
  - ST行: `[ST] <time> | FROM→TO | src=SRC cause=CAUSE | ctx` (type=='ST'时)
  - EV行: `[EV] <time> | <事件名> | ctx` (type=='EV'时,from/to忽略)
  - 双通道: FileLogger.log + hilog (沿用现有写法)
- 新增 `snapshotCtx(chunk: number, total: number, fg: boolean, bgTask: string, focus: string, rssMB: number): string`
  - 返回 `chunk=n/total fg=0|1 bgTask=xxx focus=xxx rss=n`
- 现有 log/logCritical 保留不动

## 改动2: TTSManager.ets 接线
- 用户toggle播放/暂停: logEvent('ST','PLAYING','PAUSED_USER','USER','user_toggle',ctx)
- onForeground恢复: PAUSED_*→PLAYING src=LIFECYCLE cause=onForeground_resume
- onComplete推进: logEvent('EV','advance',...) 或在chunk推进时记EV
- 挂起态进入/恢复处已有recoverFromSuspend: 补ST行 SUSPENDED→PLAYING src=SYSTEM cause=taskSuspend_recover

## 改动3: AudioInterruptHandler.ets 接线
- DUCK: logEvent('EV','interruptHint_DUCK','',...) + ST PLAYING→DUCKED src=SYSTEM cause=interrupt_Duck (wasPlaying时)
- UNDUCK: EV行 + ST DUCKED→PLAYING cause=interrupt_UnDuck
- PAUSE: ST PLAYING→PAUSED_SYSTEM src=SYSTEM cause=interrupt_Pause
- RESUME: ST PAUSED_SYSTEM→PLAYING src=SYSTEM cause=interrupt_Resume
- 保留现有全部取证日志,新增是增量

## 改动4: AVSessionBg.ets 接线
- 挂起监听回调: ST 任意→SUSPENDED src=SYSTEM cause=taskSuspend_reason<N>
- recoverFromSuspend已有逻辑处: 保留,补ST行(若与改动2重复则只在AVSessionBg记,勿重复)

## 改动5: AVSessionManager.ets 接线
- 播控中心play/pause命令: ST PLAYING↔PAUSED_USER src=USER cause=avcmd_play/avcmd_pause

## 约束
- 只加事件日志,不改任何业务逻辑/状态机判定/播放流程
- 来源参数强制: 涉及ST行的调用必须明确src,不允许空
- 不要动tests/以外的测试,UT另见下方

## UT: tests/node/blocks/stateful.ets 追加 describe 块 'PlayerStateEventLogTest'
1. logEvent ST格式: 断言输出含 `[ST]`,`FROM→TO`,`src=`,`cause=`
2. logEvent EV格式: 断言 `[EV]`+事件名
3. snapshotCtx格式: `chunk=3/10 fg=0 bgTask=OK focus=duck rss=300`
4. dispatchCallback不回归: 现有TtsState三态行为不变(抽样IDLE ignore/STOPPING settle)
- 参考文件内现有describe块的写法(块自import,run.mjs拼接)
- FileLogger若依赖filesDir,测试中直接测纯拼接函数(把拼接逻辑导出为可测纯函数,如formatStLine/formatEvLine)

完成后运行 node tests/node/run.mjs 确保全绿再结束。
