// 由 entry 与 ohosTest 的实际 import 生成；新增使用点时同步补充，避免整包 export *。
export { AudioInterruptHandler } from './src/main/ets/AudioInterruptHandler';
export { AVSessionManager } from './src/main/ets/AVSessionManager';
export { SleepTimerHelper } from './src/main/ets/SleepTimerHelper';
export { TTSManager } from './src/main/ets/TTSManager';
export { TTSState } from '@audiobook/playback-core';
export { OnlineTtsEngine, OnlineTtsHost } from './src/main/ets/OnlineTtsEngine';
