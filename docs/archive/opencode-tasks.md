# OpenCode 修复任务清单

## 项目信息
- 路径: E:\workspace\read-listen
- ArkTS 严格模式，禁止 any/unknown/delete/Set/解构赋值
- 编译: JAVA_HOME="/e/soft/DevEco Studio/jbr" PATH="/e/soft/DevEco Studio/jbr/bin:$PATH" DEVECO_SDK_HOME="E:/soft/DevEco Studio/sdk" "/e/soft/DevEco Studio/tools/hvigor/bin/hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
- 测试: 同上但 -p module=entry@ohosTest，然后 hdc install + aa test

## 任务1: BookSourceEngine超限拆分（308行→≤250行）
- HttpHelper.ets 已创建，httpFetch 函数已提取
- BookSourceEngine.ets 已 import httpFetch，fetchUrl 已改为调用 httpFetch
- 还需进一步拆分：把 httpBatchGet 提取到 HttpHelper.ets
- 或者把 BridgeObject 类提取到独立文件
- 目标：BookSourceEngine.ets ≤250行

## 任务2: Bug2修复验证 — 翻页打断听书不重读
- TTSManager.ets 的 onStop 回调条件已从 `reqId === this.requestId` 改为 `reqId !== this.lastCompletedReqId`
- speak() 方法已加 isEngineBusy 判断和日志
- stopAndSpeak 已加注释说明 lastCompletedReqId 失效机制
- 需要验证编译通过

## 任务3: Bug1修复验证 — 翻页手势
- ReaderPage.ets 的 parallelGesture 已改为 gesture
- SwipeGesture 加了 speed: 0.1 降低触发门槛
- 加了 swipe 和 onClick 日志
- 需要验证编译通过

## 任务4: TTSManager超限（338行→≤250行）
- 提取 listVoices/setPerson/getPerson 到 VoiceSelector.ets
- 或提取 speak/stopAndSpeak/doSpeak/speakCurrentChunk/onChunkComplete 到 TTSPlaybackFlow.ets

## 任务5: 颜色硬编码替换
- color.json 已定义 11 个颜色资源（bg_main/bg_card/bg_button/text_primary/text_secondary/text_hint/accent_blue/accent_blue_bg/danger_red/divider）
- 需要逐文件替换硬编码颜色为 $color:xxx
- 注意：ArkTS 中 $color:xxx 只能在 build() 内部使用，不能在变量赋值中使用
- 文件列表（按硬编码数量排序）：
  - ReaderPage.ets: 33处
  - SourceView.ets: 26处
  - SettingsView.ets: 17处
  - BookshelfView.ets: 16处
  - ChapterListItems.ets: 7处
  - ChapterListPage.ets: 4处
  - MainPage.ets: 3处
  - SearchResultsList.ets: 9处
  - ProgressBar.ets: 2处
- 颜色映射: #000000→bg_main, #121212→bg_card, #1E1E1E→bg_button, #e0e0e0→text_primary, #888/#888888→text_secondary, #666/#666666→text_hint, #64b5f6→accent_blue, #0D2840→accent_blue_bg, #ef5350→danger_red, #1A1A1A→divider

## 约束
- 编译必须通过
- 550项测试必须全绿
- 改代码前先 codegraph explore 查 blast radius
- 改代码后 codegraph index 更新索引
- 文件行数限制: common<250, ReaderPage<800, 其他UI<380, components<200, MainPage<120
