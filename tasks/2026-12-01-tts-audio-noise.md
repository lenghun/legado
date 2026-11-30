# 听书杂音：段间重建音频流（2026-12-01）

## 结论

用户日志 `app_20261201.log`（204 秒 / 46 段）显示：**不是 underrun**（段尾 drain 稳定 265–516ms，说明缓冲区是满的），而是**每段新建/销毁一次 AudioRenderer**：

- 45 次 `attach/detach`，约 13 次/分钟；
- `drained → 下一段 attach` 空洞 p50 **97ms**、p90 **110ms**；
- 6 段 ≤10 字，最短一段只播 0.19 秒（段落切分，`MAX_CHUNK_LENGTH=8000` 等于不设上限）。

每 4~5 秒一次「停流→建流」+ 100ms 空洞 + 起停瞬态，就是对白密集文本「咔哒/断续」的来源。

## 改动

1. **单流复用**（`PcmAudioRenderer` / `TtsPcmController`）：整次听书只建一条 AudioRenderer，段边界 `beginChunk()` 只重置完成状态，不 drain/不重建；整章收尾才 `stop(true)`（先 drain 保尾音），暂停 `stop(false)`（5ms 淡出后立即停）。
2. **起停淡入淡出**：流首 5ms 淡入；暂停前 5ms 淡出，消除阶跃爆点。
3. **长章节短段合并**：`splitTextIntoChunks(text, maxLen, minChars)`；`speak()` 对 ≥300 字的章节传 `MIN_CHUNK_CHARS=60`，连续短段落攒够 60 字再切。小文本/测试夹具保持逐段切（`minChars=0`），不改变既有 chunk 契约。`chunkParaMap` 记录段落区间，高亮取区间起点。
4. **保活方波移除**（`AVSessionManager`）：40Hz ±1 方波改为全零样本；`setSilentModeAndMixWithOthers` 与 `setVolume(0.001)` 拆成两个 try，前者失败也照样压音量。

## 验证

- node UT **783/783**（新增：单流跨段复用、段完成不 drain、淡出、chunker 合并 4 项）。
- `build.ps1 -Mode hap` 成功（ArkTS 编译）。
- consistency 20/20、lint 31 项（2 条既有警告）、doc-blackbox 88 项、slop 0。
- 日志复算：修复前 45 次重建 → 修复后同长度章节预期 1 次建流（待真机复测确认）。

## 未做（必须说清）

- **真机听感复测**：手机无线 hdc 掉线（`192.168.0.100:34773` Offline），未能边放边抓新日志。
- **锁屏 30 分钟保活复测**：删方波后系统是否仍判「有效播放」未验；若真机出现挂起，先取证再决定是否恢复非零波形。
- **设备 UT 复跑**：DevEco 模拟器冷启动后 1–2 分钟内 hdc 必掉（进程在、`tconn` 失败），连续三次未能在窗口内跑完 `aa test`；上一轮同机 857 项通过，本轮改动为纯逻辑且有 node UT 覆盖。

## 复现

```bash
node tests/node/run.mjs
.\build.ps1 -Mode hap
# 真机重连后：
.\run-all-tests.ps1 -DeviceId <ip:port>
```
