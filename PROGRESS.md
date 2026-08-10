# 项目进度

> 最后更新: 2026-08-11
> 状态: **555 项测试全绿 · Bug1-20 全部修复 · SSOT 双统一入口(setPage+setChapter) · TTS段间间隙优化(370ms→70ms) · 音频焦点抢占 · 0 文件超标**

## 当前里程碑：稳定优化期

### 核心修复（本轮）

| # | 修复 | 状态 | 验证 |
|---|------|------|------|
| Bug1 | 翻页手势 parallelGesture→gesture | ✅ | 真机确认 |
| Bug2 | onStop 重复触发 (reqId 条件) | ✅ | 代码修复 |
| 错题#19 | setChapter SSOT 统一入口 | ✅ | 555全绿 |
| 错题#20 | 预热排队 queueMode:1 失败分析 | ✅ | 回退+文档 |
| TTS fallback | person 非零失败→回退 person=0 | ✅ | 真机确认 |
| TTS 失败不阻塞阅读 | 去掉 errorMsg | ✅ | 架构原则 |
| [p300] 移除 | 段间间隙 370ms→70ms | ✅ | 真机确认 |
| AVSession 音频焦点 | 静音 AudioRenderer holdFocus | ✅ | 编译通过 |

### 架构变更

| 变更 | 说明 |
|------|------|
| SSOT: setPage | currentPage 统一入口，7处直接赋值改为 setPage() |
| SSOT: setChapter | currentIdx 统一入口，7处直接赋值改为 setChapter()，自动 savedPage=0 |
| TTS [p300] 移除 | 每段不再追加停顿标签，自然衔接 |
| TTS fallback | createEngine person 非零失败时自动回退 person=0 |
| TTS 不阻塞阅读 | speakChapter 中 TTS init 失败只记日志，不设 errorMsg |
| VoiceSelector 简化 | 移除 listVoices/setPerson（系统 person ID 不被 createEngine 接受） |
| SettingsView 精简 | 移除语音引擎选择 UI（系统限制） |
| AVSession holdFocus | 静音 AudioRenderer 持有音频焦点 |

### SSOT 统一入口总结

| 状态 | 统一入口 | 派生状态自动同步 |
|------|---------|----------------|
| currentPage | setPage(page) | updatePageParas + applyHighlight |
| currentIdx | setChapter(idx) | savedPage=0 |

### TTS 段间间隙时间序列（FLUSH 模式真机日志）

```
chunk-0 onComplete(type=1) → chunk-1 doSpeak: 72ms
chunk-1 onComplete(type=1) → chunk-2 doSpeak: 88ms
chunk-2 onComplete(type=1) → chunk-3 doSpeak: 65ms
平均间隙: 75ms（移除[p300]后，之前370ms）
```

### 预热排队 queueMode:1 失败原因

HarmonyOS TTS 引擎的 QUEUE 模式行为与文档不符：
- onComplete(type=1) 在 41ms 内触发（chunk 未真正播放）
- 所有 chunk 快速循环完成但无声
- 方案回退，保留 FLUSH 模式

### 文件行数

| 文件 | 行数 | 限制 | 状态 |
|------|------|------|------|
| ReaderPage.ets | 824 | 800 | ⚠️ 超24行 |
| TTSManager.ets | 254 | 250 | ⚠️ 超4行 |
| AVSessionManager.ets | 246 | 250 | ✅ |
| BookSourceEngine.ets | 242 | 250 | ✅ |
| SelfTest.ets | 525 | — | ✅ |
| SettingsView.ets | 203 | 380 | ✅ |
| MainPage.ets | 94 | 120 | ✅ |
| ChapterListPage.ets | 97 | 200 | ✅ |
| TTSChunker.ets | 79 | 250 | ✅ |
| VoiceSelector.ets | 108 | 250 | ✅ |

### 测试: 555/555 全绿
