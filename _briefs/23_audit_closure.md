# 23_audit_closure: 四类问题审计闭环（v2.3.12, 2026-11-02）

> 上游：`_briefs/22_deep_audit_audio_continuity_bg_mem.md`（22 项问题 + 三轮审查）
> 本文件只记录"这轮到底改了什么、怎么验的、还剩什么"，不重复分析。

## 1. 本轮落地清单

| # | 项 | 文件 | 改法要点 |
|---|---|---|---|
| A1 | 日志降压 | `common/FileLogger.ets` | `logCritical` 从"逐行同步四连IO"改为 50ms 合并落盘；`flushNow()` 保持同步立即写（崩溃取证语义不变） |
| A2 | clear() 不再拆停稳窗口 | `common/TTSManager.ets` | 只清数据（含 `pendingText/pendingStartChunk`）；STOPPING 保留 timer 自然收口；SPEAKING 裸调走停稳协议 |
| A3 | 错误≠读完 | `common/TTSManager.ets` | `onError` 先校验 reqId（迟到错误忽略）→ 重读当前段，每段最多 2 次 → 超限 `pause()` + `onAbort` 通知上层收尾 |
| A4 | 单段页不再复读 | `common/TTSManager.ets`、`pages/ReaderPage.ets`、`common/ReaderPageHelper.ets` | 预读条件与 chunk 数解耦；`speak()` 清预读队列；预读带「章:页」令牌消费时校验；页末改「先翻页→设新页基准→再读」；`setPage(page, bookmarkChunk)` 避免书签写旧页末段 |
| A5 | 定时停收尾 | `pages/ReaderPage.ets` | 睡眠到期 / 本节播完两条路径补 `AVSessionManager.setPlaying(false)`，不再让心跳每 15s 刷 PLAY |
| A6 | 冷启动保活 | `common/ReaderPageHelper.ets` | 引擎未就绪分支补 `setPlaying(true, readChars)`（原分支只 speak，无心跳/长时任务/保活流） |
| A7 | 加载失败不静默 | `pages/ReaderPage.ets` | catch 不再清空 `errorMsg`，改为可读文案 → 走已有"重试/换源"覆盖层 |
| A8 | resume 假播态 | `common/TTSManager.ets` | 早退前回滚 `isListening=false` + 归 IDLE + notifyState |
| B1 | 推进看门狗 | `common/TTSManager.ets` | 新增 `MS_PER_CHAR=300`、`lastChunkStartTs/lastChunkChars`、5s 巡检；预算=字数×300/语速×2，下限 60s；三级响应 重读→重建→放弃+`onAbort` |
| C1 | 内存告警真处置 | `abilitystage/MyAbilityStage.ets`、`common/LocalBookManager.ets`、新增 `common/CacheTrimFlow.ets` | CRITICAL 先落遗言再动手：清 ContentCache → 裁 chapterCache/indexCache（保留最近写入）→ 再 flush；缓存 `set` 后自约束 40/5 |
| C2 | TXT 导入流式 | `pages/BookshelfActions.ets`、`common/TxtParser.ets`、新增 `common/TxtStreamFlow.ets` | 整文件读 → 64KB 分块流式解码（跨块多字节续接）+ 每 16 块让出 UI；`parseChapters` 去掉 `split('\n')` 改偏移游标 |

附带修正：`AVSessionManager.checkSessionAlive` 心跳只报"真在播"（没在听时报 PAUSE，仍作会话存活探针）；
`EntryAbility`/`MemWatermark` 两处"logCritical 立即落盘"的过期注释同步。

## 2. 验证

| 层 | 结果 |
|---|---|
| Node UT | 530 → **573 全绿**（新增 8 条 cachetrim + 29 条 txtstream + 6 条 timeline 时序回归） |
| ArkTS 构建 | `build.ps1 -Mode hap` **BUILD SUCCESS**（1221.9KB，含类型检查） |
| 质量扫描 | 0 错误（2 条既有 >500 行警告：SwitchSourceManager 550、TTSManager 804） |
| 一致性校验 | 0 错误（行数表 9 行校正 + 新增 2 个纯函数文件入表） |

时序回归用例（`tests/node/blocks/timeline.ets`，用假引擎注入）覆盖：
`clear during STOPPING 保留窗口`、`onError 重试同段→超限放弃`、`迟到 onError 被忽略`、
`resume 无内容不留假播态`、`看门狗一级响应重读同段`、`预读令牌不匹配拒绝消费`。

## 3. 未做（明确边界）

- `playType:0` + 自持 AudioRenderer 播 TTS PCM（根治"伪静音流冒充有效播放"+ 16k 窄带音质，架构级，需单独评估）
- 停稳协议核心状态机本体（本轮只补 clear() 与它的交互缺口）
- 长时任务"暂停不取消"的权衡（文档已声明；本轮只补了定时停/放弃恢复两条收尾路径）
- 字体/版式变更后的页边界错位（B8，P2）
- 保活流 110.25Hz vs 注释 40Hz（A1 参数失真，幅度 -90dBFS 不可闻，仅注释级）

## 4. 设备验证待办（装机后）

| 验证 | 判据 |
|---|---|
| 停稳窗口 | 日志 `[STATE] clear during STOPPING → keep settle window` 出现后，新页第 1 段必读且只读一次 |
| 错误重试 | 弱网下出现 `[onError] retry 1/2` / `give up`，无整段静默丢失 |
| 推进看门狗 | 长段落正常朗读不出现 `[progressWatchdog]` 误报；人为冻结时可见升级链路 |
| 定时停收尾 | 定时结束后通知栏转暂停、长时任务释放 |
| 导入 | 50MB TXT 导入时 UI 不冻结，`[mem]` 峰值明显低于旧版 |
