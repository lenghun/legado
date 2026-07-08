# Todo 清单

> 来源: 会话 `ses_0e40fce4dffeHDZ3LAVucrsftk`  
> 最后更新: 2026-07-08

## 总览

| # | 优先级 | 状态 | 内容 |
|---|--------|------|------|
| 0 | high | ✅ 完成 | Round 1 Oracle 检视 — 发现 6 CRITICAL + 14 MODERATE + 7 MINOR |
| 1 | high | 🔄 进行中 | 修复 6 个 CRITICAL bug |
| 2 | high | ⏳ 待办 | 修复 MODERATE bug |
| 3 | high | ⏳ 待办 | Round 2 Oracle 检视（验证修复无新 bug） |
| 4 | high | ⏳ 待办 | TDD 测试先行，覆盖关键路径 |
| 5 | high | ⏳ 待办 | 编译通过 + 安装 + 自动测试验证 |
| 6 | high | ⏳ 待办 | 通知用户实机测试 |

---

## Todo #1: 修复 6 个 CRITICAL bug（进行中）

| Bug | 文件 | 修复 | 代码编辑 | 编译通过 | 真机验证 |
|-----|------|------|---------|---------|---------|
| CRITICAL-1 并发请求 ID 错位 | BookSourceEngine.ets + bridge.html | bridge://result 带 id | ✅ | ✅ | ❌ |
| CRITICAL-2 TTS onStop 竞态 | TTSManager.ets | reqId 守卫 isPlaying | ✅ | ✅ | ❌ |
| CRITICAL-3 书架 load() 未调用 | SearchPage.ets | aboutToAppear 加 load() | ✅ | ✅ | ❌ |
| CRITICAL-4 openBook 传错源码 | SearchPage.ets | sources[0].code → sourceCode | ✅ | ✅ | ❌ |
| CRITICAL-5 autoTest 每次启动跑 | SearchPage.ets | 加 DEBUG 门控 | ✅ | ✅ | ❌ |
| CRITICAL-6 onUrlLoadIntercept 字段 | SearchPage.ets | e.data → e.requestUrl | ✅ | ✅ | ❌ |

**注意**: 编译通过但手机断连 (PHONE DISCONNECTED)，未能在真机验证任何修复。

---

## Todo #2: 修复 MODERATE bug（待办）

| Bug | 文件 | 修复 | 状态 |
|-----|------|------|------|
| MODERATE-1 resolveInWebView 转义脆弱 | BookSourceEngine.ets | 改用 JSON.stringify | ❌ |
| MODERATE-2 httpBatchGet 无 catch | BookSourceEngine.ets | 加 .catch + resolveInWebView 兜底 | ✅ 顺带修了 |
| MODERATE-3 splitText 超长段落 | TTSManager.ets | 硬切分兜底 | ❌ |
| MODERATE-4 TTS onError 无恢复 | TTSManager.ets | 调用 chapterCompleteCallback | ❌ |
| MODERATE-5 resume 从头重播 | TTSManager.ets | 跟踪播放偏移 | ❌ |
| MODERATE-6 Storage save 不 await flush | Storage.ets | 改异步 | ❌ |
| MODERATE-7 resultSourceMap 不清空 | SearchPage.ets | doSearch 开头清空 | ❌ |
| MODERATE-8 ChapterListPage 无限 spinner | ChapterListPage.ets | else 分支设 loading=false | ❌ |
| MODERATE-9 空内容续播停滞 | ReaderPage.ets | 空内容自动推进下一章 | ❌ |
| MODERATE-10 TTS 回调未注销 | ReaderPage.ets | aboutToDisappear 清回调 | ❌ |
| MODERATE-11 bridge URL 长度限制 | BookSourceEngine.ets | 大结果分块传输 | ❌ |
| MODERATE-12 JSON.parse 缺 cast | BookSourceEngine.ets | 加 as string[] | ❌ |
| MODERATE-13 fetchUrl 吞错误 | BookSourceEngine.ets | 返回错误对象 | ❌ |
| MODERATE-14 init fallback 强制 ready | BookSourceEngine.ets | reject readyPromise | ❌ |

---

## Todo #3-6: 后续步骤

- **#3 Round 2 Oracle**: 修复完成后重新检视，验证修复正确且未引入新 bug
- **#4 TDD 测试**: 写测试覆盖 import→search→bookInfo→chapterList→content→TTS 关键路径
- **#5 编译+安装+测试**: 连接手机，hvigorw 编译，hdc 安装，运行自动测试
- **#6 通知用户**: 告知用户可以进行实机测试

---

## 编译/安装命令参考

```powershell
# 编译
$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:PATH = "E:\soft\DevEco Studio\jbr\bin;$env:PATH"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"
& "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon

# 安装
& "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe" install "E:\workspace\read-listen\app\entry\build\default\outputs\default\entry-default-signed.hap"

# 查看日志
& "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe" shell "hilog -x 2>/dev/null | grep 'A09901' | tail -30"
```
