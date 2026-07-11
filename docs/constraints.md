# 技术约束清单

> 最后更新: 2026-07-11

## 1. 平台
- HarmonyOS NEXT 6.1+ (API 24), ArkTS 严格模式
- 禁止 `any`/`unknown`, 禁止 `delete` 操作符
- `TextDecoder` 不可用 → `util.TextDecoder` from `@kit.ArkTS`
- Bundle: `com.legadoTeam.app`

## 2. WebView 通信
- URL 拦截: JS iframe `bridge://req?{JSON}` → `onUrlLoadIntercept`
- WebView 1x1 像素
- 请求 ID 必须传递
- eval 变量冲突 (let/const 全局声明)

## 3. HTTP
- 禁止 Origin/Referer/Host 头
- 默认 User-Agent 必须补
- header 需 `as Record<string, string>` cast
- `accessSync` 返回 void, 不存在抛异常

## 4. TTS
- 单次 speak() 上限 10,000 字符, MAX_CHUNK=8000
- `speak(text, startChunk)` 支持位置恢复
- onStop 异步 → reqId 守卫
- `@State isToggling` 才触发 UI (private 不行)
- volume=0 调试静音

## 5. 持久化
- preferences 单值限制 8KB → 书源用文件 `sources.json`
- `util.TextDecoder.create('utf-8').decodeWithStream()` 解码
- `fileIo.OpenMode.WRITE_ONLY | CREATE | TRUNC`

## 6. 后台播放
- `backgroundTaskManager.startBackgroundRunning()` 运行时调用
- `import { avSession } from '@kit.AVSessionKit'` (小写)
- PlaybackState: `PLAYBACK_STATE_PLAY=2`, `PAUSE=3`
- AVMetadata.assetId 必填
- `wantAgent.getWantAgent(info)` 不传 context

## 7. 书源
- Legado 标准 JSON + Tauri JS 双格式
- 按 `bookSourceUrl` 去重
- sourceCode 内嵌 BookshelfItem, 源删除后仍可打开
- 自动校验 3s 超时
- 无硬编码源

## 8. 流程
- `autoOpenReader` + `router.replaceUrl` 直达阅读页
- Stack overlay: 顶栏 `position({x:0,y:0})`, 底栏 `position+markAnchor`
- 换源: 只显示可用源, 自动并行搜索
- `router.back({ url: 'pages/MainPage' })` 返回书架

## 9. 编译
```
JAVA_HOME = E:\soft\DevEco Studio\jbr
DEVECO_SDK_HOME = E:\soft\DevEco Studio\sdk
hvigorw = E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat
hdc = E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe
```

## 10. 日志标签
- A09901: SearchPage/MainPage/BookshelfView/SourceView
- A09902: TTSManager/AVSessionManager
- A09903: BookSourceEngine
- A09904: BookshelfManager
