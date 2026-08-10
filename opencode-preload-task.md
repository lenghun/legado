# OpenCode 任务：TTS 预热排队 queueMode:1 实现

## 目标
修改 TTSManager.ets 和 TTSChunker.ets，实现预热排队消除段间间隙。

## 文件 1: TTSChunker.ets

### 修改 1: 移除 [p300] 停顿标签
在 `splitTextIntoChunks` 函数中，移除 `PAUSE_TAG` 相关代码。chunks 不再追加 `[p300]`。

改前：
```ts
const PAUSE_TAG = '[p300]';
for (let i = 0; i < paragraphs.length; i++) {
    const para = paragraphs[i].trim();
    const maxTextLen = maxLen - PAUSE_TAG.length;
    const subChunks = para.length > maxTextLen ? hardSplit(para, maxTextLen) : [para];
    for (const sc of subChunks) {
      chunks.push(sc + PAUSE_TAG);
      chunkParaMap.push([i, i]);
    }
}
```

改后：
```ts
for (let i = 0; i < paragraphs.length; i++) {
    const para = paragraphs[i].trim();
    const subChunks = para.length > maxLen ? hardSplit(para, maxLen) : [para];
    for (const sc of subChunks) {
      chunks.push(sc);
      chunkParaMap.push([i, i]);
    }
}
```

## 文件 2: TTSManager.ets

### 修改 1: doSpeak 加 queueMode 参数
```ts
private doSpeak(queueMode: number = 0): void {
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) {
      hilog.info(DOMAIN, TAG, '[doSpeak] no content → isPlaying=false');
      this.isPlaying = false; this.notifyState(); return;
    }
    this.requestId = Date.now().toString() + '-' + this.currentChunkIndex;
    hilog.info(DOMAIN, TAG, '[doSpeak] reqId=%s chunkIndex=%d/%d chunkLen=%d queueMode=%d',
      this.requestId, this.currentChunkIndex, this.chunks.length,
      this.chunks[this.currentChunkIndex].length, queueMode);
    const params = buildSpeakParams(this.speed, 0.8, 1.0, this.requestId, queueMode);
    try {
      this.engine.speak(this.chunks[this.currentChunkIndex], params);
    } catch (e) { hilog.error(DOMAIN, TAG, 'engine.speak failed: %s', String(e)); this.isPlaying = false; this.notifyState(); }
}
```

### 修改 2: speakCurrentChunk 调 doSpeak(0)
```ts
speakCurrentChunk(): void {
    if (!this.engine || this.currentChunkIndex >= this.chunks.length) { this.isPlaying = false; this.notifyState(); return; }
    const timeSinceStop = Date.now() - this.lastStopTime;
    if (timeSinceStop >= ENGINE_RECOVERY_MS) { this.doSpeak(0); return; }
    const delay = ENGINE_RECOVERY_MS - timeSinceStop;
    this.recoveryTimerId = setTimeout(() => { this.recoveryTimerId = -1; this.doSpeak(0); }, delay) as number;
}
```

### 修改 3: 新增 preloadNextChunk 方法
在 doSpeak 之后添加：
```ts
private preloadNextChunk(): void {
    const nextIdx = this.currentChunkIndex + 1;
    if (nextIdx >= this.chunks.length || !this.engine) return;
    const reqId = Date.now().toString() + '-' + nextIdx;
    const params = buildSpeakParams(this.speed, 0.8, 1.0, reqId, 1); // queueMode:1 = QUEUE
    try {
      this.engine.speak(this.chunks[nextIdx], params);
      hilog.info(DOMAIN, TAG, '[preloadNextChunk] chunk-%d queued (queueMode:1)', nextIdx);
    } catch (e) { hilog.warn(DOMAIN, TAG, '[preloadNextChunk] failed: %s', String(e)); }
}
```

### 修改 4: onStart 回调中调 preloadNextChunk
```ts
onStart: (reqId: string, response: textToSpeech.StartResponse) => {
    hilog.info(DOMAIN, TAG, 'onStart: reqId=%s audioType=%s sampleRate=%d', reqId, response.audioType, response.sampleRate);
    this.lastStartTime = Date.now();
    this.notifyState();
    this.preloadNextChunk(); // ★ 预热下一段
},
```

### 修改 5: onChunkComplete 不调 speakCurrentChunk
```ts
onChunkComplete(): void {
    hilog.info(DOMAIN, TAG, '[onChunkComplete] chunkIndex=%d/%d → advance', this.currentChunkIndex, this.chunks.length);
    this.lastCompletedReqId = this.requestId;
    this.currentChunkIndex++;
    // 预热排队模式：下一段已在队列中，不调 speakCurrentChunk
    if (this.currentChunkIndex >= this.chunks.length) {
      this.isPlaying = false; this.notifyState();
      if (this.chapterCompleteCallback) { this.chapterCompleteCallback(); }
    }
    // 如果 currentChunkIndex 变了但下一段没预热（比如 stopAndSpeak 后），preloadNextChunk 会在新的 onStart 中触发
}
```

### 修改 6: speak 方法中首次播放调 doSpeak(0)
speak 方法末尾：
```ts
if (isEngineBusy) { this.stopAndSpeak(() => {}, true); } else { this.doSpeak(0); }
```
（原来是 `this.speakCurrentChunk()`，改为 `this.doSpeak(0)` 跳过 recovery delay，首次播放不需要等待）

## 文件 3: Ability.test.ets

### 更新测试中所有 [p300] 断言
搜索 `[p300]` 和 `PAUSE_TAG`，将断言改为：
- 原来 `expect(true).assertEqual(chunks[0].includes('[p300]'))` → 改为 `expect(false).assertEqual(chunks[0].includes('[p300]'))` （不再包含 [p300]）
- 或者删除相关断言行
- maxLen 相关的测试：原来预留 PAUSE_TAG.length 的空间，现在不需要了，更新 maxTextLen 计算

### 新增 preloadNextChunk 相关 UT
在 TTSChunker 测试中加：
```ts
// C29: buildSpeakParams queueMode 参数验证
it('ADV_preload_queueMode', 0, () => {
    const params = buildSpeakParams(1.0, 0.8, 1.0, 'test-req', 1);
    expect(1).assertEqual(params.extraParams['queueMode']);
    const paramsFlush = buildSpeakParams(1.0, 0.8, 1.0, 'test-req', 0);
    expect(0).assertEqual(paramsFlush.extraParams['queueMode']);
});
```

## 约束
- ArkTS 严格模式
- 编译必须通过：JAVA_HOME="/e/soft/DevEco Studio/jbr" PATH="/e/soft/DevEco Studio/jbr/bin:$PATH" DEVECO_SDK_HOME="E:/soft/DevEco Studio/sdk" "/e/soft/DevEco Studio/tools/hvigor/bin/hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
- TTSManager.ets ≤250 行
- TTSChunker.ets ≤250 行
- 不修改 ReaderPage.ets
