# 20_fgunload: 删回前台健康检查重复重读（2026-10-30 用户拍板"开始"）

## 用户症状与拍板
"从后台再回到App它又重读了，后台回App应该是不用重读的" → 拍板删除。

## 根因实锤（app_20261030.log + 代码）
- EntryAbility.onForeground 里有 2026-10-23 加的兜底：回前台 3 秒无 onComplete 推进 → forceRefresh() 重读当前段
- 病理：日志实锤 chunk 朗读时长中位 2.3s 但**长段 6~18s 常见**——3 秒窗口撑不过 → **长段朗读回前台必然被打断重读** = 用户听到的重复
- 历史使命已完成：它防的"后台引擎冻结"已被 17 号 onAppBackground 销毁重建根治（退后台时引擎已是全新）。且 14 号 startWatchdog（doSpeak 4s 无 onStart→重建）仍在位，真哑死仍有兜底
- forceRefresh 本体保留（requestStopThen→speakTargetChunk），只删 onForeground 调用点

## 改动清单（全部在 EntryAbility.ets，一处）
1. 删：`if (fgTts.isCurrentlyListening()) { setTimeout(...3000ms fgHealthCheck...) }` 整块（含 setTimeout、forceRefresh 调用、catch）
2. 留：onForeground 开头的 hilog + EV 留痕（事件溯源不动）
3. 注释更新：原"2026-10-23兜底"块替换为一行说明："回前台健康检查已删（20号, 2026-10-30用户拍板）：退后台已销毁重建引擎(17号)，回前台无需再检；引擎真哑由 startWatchdog(14号) 兜底"
4. forceRefresh 方法本体保留不动（grep 确认删除后全仓 forceRefresh 仅剩 TTSManager 定义处——若变零引用保留方法即可，不删方法，防未来需要）
5. 若 fgHealthCheck 字样有 UT/日志解析引用，一并清理（grep 实锤后处理）

## UT（TDD）
1. 新增：EntryAbility.ets 源码断言——全文不含 'fgHealthCheck'（防复发，同 17 号 stepBack 源码断言模式）；文件路径注意：run.mjs 在 <repo>/tests/node，repoRoot 上三级（17 号踩过的坑）
2. 全量回归零回退（基线 524）

## 验收（用户视角）
1. 听书中退后台 → 立刻回前台：**只有退后台那一次重读**，不再听到第二次重读
2. 长段（10s+）朗读中回前台：不打断、继续播
3. 若引擎真哑（极端场景）：startWatchdog 4s 自动重建仍兜底

## 版本
装机前统一 +0.01（v2.3.10）
