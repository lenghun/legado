# ADR-008：TTSManager 暂不拆分到 400 行以内

- 状态：accepted
- 日期：2026-12-01
- 背景提案：把 `TTSManager`（594 行 / 原预算 600，统一后 1000）拆到 <400 行，按「段落生命周期 / 引擎恢复 / PCM 编排」分成三个协作者。

## 决定

**本轮不拆。** 保留单类，直到触发条件出现（见下）。

## 为什么

1. **行数只是代理指标，不是问题本身。** 594 行里有约 90 行是看门狗/恢复/PCM 的 host 适配器（`onStartTimeout`、`onProgressStall`、`get/setRequestIdValue` 等），它们是接口实现，拆出去只会变成「一个类 + 一堆转发」，代码总量不降、调用链变长。
2. **状态耦合是真问题，拆分会扩大风险面。** `chunks/targetChunk/isListening/machine/requestId/rebuilding` 被状态机、看门狗、PCM 三边共享；要拆就得先把这些状态抽成 session 对象，再改四组接口与 20+ 处引用。这属于「重写编排层」，不是「搬方法」。
3. **时机不对。** 本轮刚改完音频生命周期（单流复用、淡入淡出、`beginChunk`），真机听感还没复测；此时再动编排层，一旦回归很难区分是音频问题还是拆分问题。
4. **现有测试能兜住行为，但兜不住「结构等价」。** 789 项 UT 能证明行为不变，不能证明拆分没有引入新的时序窗口；收益（可读性）与风险（并发/时序）不成比例。

## 触发条件（满足任一就拆）

- `TTSManager` 超过 1000 行预算（line-counts 门禁会先红）；
- 需要同时改「引擎恢复 + PCM 生命周期 + 章节推进」中的两条以上；
- 新增第三处需要复用 `chunks/targetChunk/requestId` 的协作者；
- 出现只能靠拆分才能定位的时序 bug（例如 stop/settle 与 PCM 完成回调互相踩）。

## 拆分方案（预先设计，执行时按此顺序）

1. `TtsChapterSession`：持有 `chunks/chunkParaMap/targetChunk` 与推进、段落索引；先搬 6 个只读访问器，再搬 `onChunkComplete`。
2. `TtsEngineRecovery`：`init/recreateEngine/onAppBackground/onAppForeground` 与重建预算；host 接口保持 TTSManager 现有方法签名。
3. `TtsPlaybackBridge`：PCM host 适配器（`onPlaybackFinished/onRendererRetry/onRendererGiveUp`、push/mark）。
4. 每步独立提交、跑全量 UT + 设备 UT；目标 <400 行，达标后更新 `line-counts.md` 预算。

## 后果

- 接受「594 行、距 1000 预算尚有空间」的现状；新增功能前先看是否触顶。
- 行数门禁继续生效（`docs/architecture/line-counts.md` + claim-audit）。
- 若本轮之后仍被要求强制拆分，按上面 4 步执行，不与音频修复混在同一提交。
