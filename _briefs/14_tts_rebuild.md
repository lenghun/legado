# 14_tts_rebuild: 引擎哑死自动重建（2026-10-26 事故, 用户拍板"开始"）

## 事故实锤（doc_a0ca45359ca5_app_20261026.log）
```
22:19:15.775 onStart(chunk=3/5) → 死寂14秒: 无onComplete无onError无声音
22:19:26  回前台 → fgHealthCheck(3秒无推进) → forceRefresh → doSpeak(3) → 连onStart都没有
22:19:36~40  用户暂停→播放重试 → doSpeak(0) → 仍无onStart → 引擎对象已哑
22:19:41  用户杀App → 22:19:43 重启 → 新引擎 → 声音恢复
```
根因: 系统TTS引擎长时间后台播放后回调链冻结, 引擎对象报废; doSpeak重试无效, 唯一恢复=销毁重建引擎。
现有forceRefresh防护只重发speak, 不重建引擎 → 不够。

## 现有可复用件（grep实锤）
- TTSManager.recreateEngine() L150-154: shutdown旧引擎→init()新引擎→pendingText续读 — **已存在, 本轮只需接线**
- EntryAbility.onForeground fgHealthCheck L~: 回前台3秒无推进→forceRefresh — 触发点已有
- doSpeak() 请求doSpeak后onStart是"引擎真活"的唯一信号

## 修法（一条链, 不堆标志位）
**"重发speak后N秒无onStart → 重建引擎"守护, 挂在forceRefresh重读之后:**

1. TTSManager加 `armStartWatchdog()`/`disarmStartWatchdog()`: doSpeak()发出后起4秒定时器;
   onStart()到达即撤定时器。
2. 定时器到点(无onStart) → logCritical `[startWatchdog] no onStart in 4s — engine is mute → recreateEngine`
   → 置rebuilding标志(防止重建过程中旧回调干扰) → `await this.recreateEngine()` → 重读targetChunk
   (复用speakTargetChunk; 重建走init()的pendingText通道或重建后直接speakTargetChunk, 二选一, 以简洁为准)
3. 重建期间用户手动暂停/翻页请求必须正常响应: recreateEngine是async, requestStopThen在engine=null时走IDLE_direct分支天然兼容, 不需要额外处理 — 简报里验证这一点。
4. watchdog覆盖所有doSpeak入口(speak/advance重读/forceRefresh/stepBack续读), 不是只覆盖forceRefresh — 用一行在doSpeak尾部arm, onStart头部disarm实现, 自然全覆盖。
5. 重建只试1次/段: 重建后重读又4秒无onStart → 放弃自动恢复, 置isListening=false+logCritical(避免死循环重建); 用户手动点播放再试。

## 边界
- 后台场景: 引擎哑死发生在后台时, watchdog照样跑(定时器后台可触发), 重建后重读在后台继续 — 与既有后台播放在同一通道。
- 不改3状态机(settle协议/requestStopThen), watchdog是独立旁路, 不碰状态转换。
- 4秒取值: 正常doSpeak→onStart <200ms(日志全量佐证), 4秒=30倍余量, 不会误伤。

## UT（tests/node, TDD: 先写用例RED再改码GREEN）
1. doSpeak后4秒无onStart → 触发recreateEngine(用fake engine断言shutdown+重建被调用)
2. onStart到达 → watchdog撤除, 不触发重建
3. 重建后重读又超时 → 只重建1次, isListening=false
4. 重建期间收到pause → 正常停在IDLE, 无崩溃无僵尸定时器
5. speakStuckDetect既有用例全绿(不回退)

## 文档同步
- docs/design/ 新增或更新: TTS引擎健康守护设计(watchdog+recreate链路), 标注2026-10-26事故根因
- 架构文档03/21若提及forceRefresh, 补一句watchdog接力关系

## 验收自检（委托方grep）
1. armStartWatchdog在doSpeak尾部, disarm在onStart头部
2. recreateEngine仅1次/段(有重建计数或等效)
3. node tests全绿
4. 版本号不动(装机前统一+0.01)
