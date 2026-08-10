# OpenCode 任务：AVSession 音频焦点抢占

## 问题
网易云在后台播放时，我们的 AVSession 虽然调了 activate()，但无法抢占音频焦点，通知栏和状态栏的音乐控件被网易云覆盖。

## 解决方案
使用 HarmonyOS `audio.InterruptMode` + `audio.AudioInterrupt` 主动请求音频焦点，让其他应用暂停。

## 具体修改

### 文件：entry/src/main/ets/common/AVSessionManager.ets

在 `setPlaying(true)` 时，除了 `session.activate()` 外，还需要：

1. 导入 audio 模块（如果没导入）：
```ts
import { audio } from '@kit.AudioKit';
```

2. 在类中添加 audio renderer 或 stream manager 的 interrupt 处理。但因为我们用的是 TTS 引擎（不是 AudioRenderer），需要用 `audio.AudioManager` 请求音频焦点：

```ts
// 在 setPlaying(true) 时请求音频焦点
private audioManager: audio.AudioManager | null = null;

// init 中获取 AudioManager
this.audioManager = audio.getAudioManager();

// setPlaying(true) 时：
if (isPlaying && this.audioManager) {
  // 请求音频焦点，让其他应用暂停
  this.audioManager.requestAudioFocus(this.session); // 或用其他 API
}
```

3. 查阅 HarmonyOS API 文档。正确的做法可能是：
   - `audio.AudioManager.activate()` 
   - 或 `audio.AudioManager.requestAudioFocus()`
   - 或在 AVSession 创建时设置 `AVSessionType.AUDIO`
   
4. 如果 HarmonyOS API 没有 direct requestAudioFocus，另一个方案是：
   - 在 `session.activate()` 后调 `session.setAVPlaybackState(PLAY)` 
   - 确保我们的 session 是最后激活的
   - 或者用 `avSession.session` 的 `on('play')` 事件来确保我们的 session 优先

5. 另一个可能的方案：用 `audio.AudioManager` 的 `getAudioManager()` + `on('audioInterrupt')` 来监听和处理音频中断

## 关键
- 编译必须通过：JAVA_HOME="/e/soft/DevEco Studio/jbr" PATH="/e/soft/DevEco Studio/jbr/bin:$PATH" DEVECO_SDK_HOME="E:/soft/DevEco Studio/sdk" "/e/soft/DevEco Studio/tools/hvigor/bin/hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
- AVSessionManager.ets 必须 ≤250 行
- 不修改测试文件

## 参考路径
- AVSessionManager.ets: entry/src/main/ets/common/AVSessionManager.ets
- TTSManager.ets: entry/src/main/ets/common/TTSManager.ets
