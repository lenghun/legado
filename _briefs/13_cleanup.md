# 13_cleanup: 体检问题收尾（2026-10-25 独立体检产出, 用户拍板多轮检查）

## 背景
v2.3.1~v2.3.4 五轮改动已完成全面体检。功能层全绿（497/497），架构四块无矛盾。本简报只收尾体检发现的问题。

## 改动清单

### A. [P1] TTSManager.shutdown() 补齐状态清理（实锤：体检问题1）
entry/src/main/ets/common/TTSManager.ets `shutdown(): void` 尾部现有：
```
this.isListening = false; this.chunks = [];
this.machineState = TtsState.IDLE;
```
补两行（与 clear() 对齐）：
```
this.targetChunk = 0;
this.chunkParaMap = [];
```
并补一条 node UT：shutdown 后 targetChunk===0 且 chunkParaMap 长度 0（放 ttsmanager block）。

### B. [P2] 删 sortSourceOptions 死函数（实锤：全仓唯一调用方=Ability.test.ets 5 处，生产代码零调用）
1. 删 SwitchSourceManager.ets:128 的 export function sortSourceOptions（注意保留 sortSourceOptionsFlocked）
2. 删 Ability.test.ets 中引用它的测试用例（7918-7965 附近那段 describe/用例）
3. 若 tests/node 下有对应 block 一并删

### C. [P2] 换源刷新进度回调补 UT（覆盖缺口）
给 switchtask.ets 或 stateful.ets 补 1 条 UT：手动刷新任务跑完过程中 onProgress 依次回调 judged 递增、末次 done===total（对齐简报10-B 语义，实锤 UI 已接线 ReaderPage.ets:385-388）。

## 禁止
- 不碰其他逻辑；不改版本号；git 不操作
- 广告过滤仍不做（用户拍板）
