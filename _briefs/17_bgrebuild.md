# 17_bgrebuild: 退后台销毁重建TTS引擎+删减1补丁（2026-10-27 用户拍板"开始"）

## 用户拍板（原话语义）
- "只要监听到退出后台这个动作，我就直接把旧的那个通道销毁掉，直接重建TTS"
- "重建TTS后，让他重读当前段"
- "这样我就不用减一了" → **删除 onBackground stepBack（减1）补丁，根治替代**

## 背景根因（docs/design/28号审核文档）
1. 锁屏/后台场景：系统TTS引擎存在"正常reqId+当前段但提前报完成"的系统bug（ADR-3/用户实测），reqId校验防不了
2. 历史补丁 v2.0.2：EntryAbility.onBackground → tts.stepBack() 减1重读（治标）
3. 10-26事故：后台久置引擎哑死（14号已加watchdog自动重建）
4. 用户方案：退后台直接销毁重建引擎 → 三种病（提前完成/迟到余波/哑死）一起根治，位置锚=targetChunk不动，无跳段

## 现状实锤（改前必读）
- EntryAbility.ets:97-110 onBackground(): isListening → tts.stepBack() + EV快照 ← **要删的减1补丁在这**
- TTSManager.recreateEngine(): bare版(shutdown旧+init新), 无rebuilding窗口
- TTSManager.onStartWatchdogFired() L527+: 完整版重建(rebuilding=true→recreateEngine→finally false→重读targetChunk) ← 17号新方法**复用此模式**
- rebuilding标志: listener三回调入口(onComplete/onStop/onError L361/374/389)已按此标志忽略余波 ✅
- onForeground L65: 当前无恢复播放逻辑(不动)

## 改动清单

### A. TTSManager 新增 onAppBackground()（单一入口，勿在EntryAbility散写）
```
async onAppBackground(): Promise<void> {
  if (!this.isCurrentlyListening()) { log+EV快照(与旧一致); return; }
  const chunkBefore = this.targetChunk;
  this.rebuilding = true;                     // 重建窗口: 旧引擎余波全忽略
  try {
    if (this.engine) { try { this.engine.shutdown(); } catch {} this.engine = null; }
    await this.init();
  } catch { log失败→isListening=false+IDLE+notify; rebuilding=false; return; }
  this.rebuilding = false;
  // 重读当前段(锚点=targetChunk, 不动chunk不stepBack)
  if (this.isListening && this.targetChunk >= 0 && this.targetChunk < this.chunks.length) {
    this.speakTargetChunk();                  // 带startWatchdog保护(哑死兜底14号)
  } else if (this.isListening) {
    this.speakTargetChunk();                  // 越界时speakTargetChunk内部有哨兵归位
  }
  logCritical + EV: 'onBackground_rebuild' chunkBefore→targetChunk
}
```
注意:
- 保持isListening语义: 重建期间用户感知=短暂静默后重读当前段
- 重建期间若引擎回调(旧reqId)到达 → rebuilding窗口吸收 ✅ 既有机制
- chunks/nextChunks/targetChunk/预读队列**全不动**——引擎只是喇叭, 内容SSOT不变
- rebuildCount/startWatchdog语义不受影响: 新speak会重置rebuildCount(见doSpeak L329), watchdog继续兜底

### B. EntryAbility.onBackground() 改造
- 删: tts.stepBack() 及其"减1"注释(v2.0.2补丁连根删)
- 改: `tts.onAppBackground()`（fire-and-forget, 不await阻塞生命周期; .catch兜底log）
- 保留: EV快照语义可迁到onAppBackground内部(避免双份), EntryAbility只留一行调用+hilog
- onForeground不动

### C. stepBack() 本体保留
- stepBack还被stepBack手动回退链路用(handleNeedPrevChapter), **不删方法**, 只删onBackground调用点
- 委托时grep全仓stepBack调用方, 确认只删EntryAbility一处

### D. 28号设计文档同步
- docs/design/28-跨页后退数段-架构审核-2026-10-27.md 追加"最终方案: 退后台销毁重建(用户拍板), reqId校验方案废弃"
- README索引行更新

## UT（TDD先RED后GREEN）
1. onAppBackground: 听书中触发 → 旧engine.shutdown被调(fake断言) + 新engine创建 + speakTargetChunk(当前targetChunk)被调, targetChunk值不变
2. onAppBackground: 未在听 → 不重建不重读, EV快照仍留
3. 重建期间旧引擎迟到onComplete → 被rebuilding窗口忽略, 不advance
4. onBackground不再调stepBack(grep级断言: EntryAbility无stepBack; UT层: fake TTS记录stepBack未被调)
5. 重建失败(shutdown/init抛错) → IDLE+isListening=false, 无幻影SPEAKING
6. 全量回归零回退(基线=16号完成后的全量数)

## 边界与风险声明
- [已验证] recreateEngine/rebuilding/stepBack现状(行号见上)
- [不确定] 引擎shutdown()在SPEAKING中调用是否立即静音 — 若设备上表现为残余一小句, 属可接受(重读当前段用户语义内); 实测确认
- 重建耗时1~2s后台发生, 用户无感
- 音频焦点: 重建的新引擎注册同一AudioInterruptHandler — 确认重复注册无副作用(委托时核实AudioInterruptHandler.attach是否幂等, 不幂等则onAppBackground里先detach)

## 验收自检
1. grep: EntryAbility.ets零stepBack; onAppBackground在TTSManager且被EntryAbility调用; rebuilding窗口覆盖新方法
2. node tests全绿
3. 版本号不动(装机前统一+0.01)
