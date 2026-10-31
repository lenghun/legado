# 11_stepback: 后台切换听书断链修复（用户拍板 2026-10-25）

## 用户拍板（原话）
退出后台时，听书突然间就断掉了，再进去的时候必须要重新点开了。
→ stepBack 完成切到上一章末段后，要直接继续朗读，不能断。

## 根因（日志实锤 doc_b88233381e2c_app_20261025.log L473-490）
```
03:37:27.2  正常朗读 ch=458 chunk=0/4
03:37:31.6  onBackground → stepBack: 当前chunk=0是本章第一段 → 需回退上一章末段
             → 加载457章末页 → targetChunk=3/4 (只重定位, 未续读)
03:37:32.4  该段0.7秒读完 → onComplete→advance → 本章末段无下一段
             → isListening=false 播放链终止 ❌
03:37:40  回前台 isListening=false 必须手动重开
```
stepBack 只重定位不续读 → 扔在上一章末段上读完即停。

## 修法（对齐用户既有拍板"重读上一段可接受"）
stepBackToPrevChapter / stepBack 完成重定位后：若切之前的快照 isListening=true → 立即续读该 chunk（走既有 stop→settle→speak 通道，requestStopThen('speak@chunk') 或等效 API）。
- 无需改 advance/onComplete 主链——只在 stepBack 收尾补"继续朗读"动作
- 若 stepBack 时 isListening=false（本来就没在听）→ 保持现状不播
- 用户此前拍板沿用：锁屏容错=重读上一段可接受，跳段不可接受；stepBack 重读上一章末段正是该语义

## 文件
- entry/src/main/ets/common/TTSManager.ets（stepBack/stepBackToPrevChapter 收尾）
- entry/src/main/ets/pages/EntryAbility.ets 或调用 stepBack 的地方（快照 isListening 传递，若未传需补）
- UT：Ability.test.ets 对应区段补用例（后台切换 chunk=0 → stepBack → 断言续读被触发）

## 验收自检（grep）
1. stepBack 收尾有续读调用（speak/requestStopThen）
2. isListening=false 时不触发续读
3. node tests 全绿
4. 版本号不动（装机前统一+0.01）
