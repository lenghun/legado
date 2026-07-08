# 技术约束清单

> 本文档汇总听书 App 开发中遇到的全部硬性技术约束。所有代码改动必须遵守。

## 1. 平台约束

| 约束 | 说明 | 影响 |
|------|------|------|
| HarmonyOS NEXT 6.1+ (API 24) | 目标平台，不兼容旧版 | SDK 路径：`E:\soft\DevEco Studio\sdk` |
| ArkTS 严格模式 | 禁止 `any`/`unknown`，对象字面量需对应接口 | `JSON.parse` 返回值需显式 cast |
| Bundle Name | `com.legadoTeam.app` | 复用已有 legado 签名 |

## 2. WebView 通信约束

| 约束 | 说明 | 影响 |
|------|------|------|
| javaScriptProxy 不可用 | HarmonyOS 上不稳定 | 改用 URL 拦截 |
| onConsole 不稳定 | 同上 | 不依赖 console 日志通信 |
| URL 拦截方案 | JS 创建 iframe src=`bridge://req?{JSON}`，ArkTS `onUrlLoadIntercept` 拦截 | 核心通信机制 |
| WebView 尺寸 | 必须 1x1 像素（0x0 不加载页面） | 隐藏 WebView 不能设 0x0 |
| onUrlLoadIntercept 字段 | `WebResourceRequest` 接口暴露 URL 为 `requestUrl`，不是 `data` | **CRITICAL-6**：读错字段会导致整个 bridge 失效 |
| bridge://result URL 长度 | 大响应（10KB+）可能超 URL 长度限制 | **MODERATE-11**：大章节内容需分块传输 |
| 请求 ID 必须传递 | bridge 返回结果必须带 id，否则并行请求错位 | **CRITICAL-1**：多源搜索核心 bug |

## 3. HTTP 请求约束

| 约束 | 说明 | 影响 |
|------|------|------|
| 禁止 Origin/Referer/Host 头 | HarmonyOS HTTP 模块拒绝这些头 | `fetchUrl` 必须过滤 |
| 其他可能受限的头 | Content-Length, Connection, Accept-Encoding 等 | **MINOR-7**：如遇请求失败需扩展过滤列表 |
| 错误处理 | 网络失败返回空字符串 `''`，不抛异常 | **MODERATE-13**：调试困难，需区分空响应与失败 |

## 4. TTS 约束

| 约束 | 说明 | 影响 |
|------|------|------|
| 单次 speak() 上限 | 10,000 字符 | 需分段，`MAX_CHUNK_LENGTH = 8000` |
| 离线声音 | 仅聆小珊女声（person: 0） | 无声音选择 |
| onStop 回调异步 | 旧请求的 onStop 可能在新请求开始后才触发 | **CRITICAL-2**：需用 reqId 守卫 isPlaying |
| onError 无恢复 | 错误后静默停播，不推进 | **MODERATE-4**：需调用 chapterCompleteCallback |
| splitText 超长段落 | 单段落 >8000 字可能超上限 | **MODERATE-3**：需硬切分 |
| resume 从头重播 | 当前实现从块开头重播 | **MODERATE-5**：非断点续播 |

## 5. 持久化约束

| 约束 | 说明 | 影响 |
|------|------|------|
| preferences 模块 | HarmonyOS 本地存储 | 书源、书架、阅读位置 |
| put() 需 await flush() | `save()`/`saveSources()` 同步 void 不 await | **MODERATE-6**：快速退出可能丢数据 |
| BookshelfManager.load() 需手动调用 | 不自动加载 | **CRITICAL-3**：aboutToAppear 需调用 |

## 6. 后台播放约束

| 约束 | 说明 | 影响 |
|------|------|------|
| backgroundModes | module.json5 需声明 `["audioPlayback"]` | 后台 TTS 不被冻结 |
| AVSession | 锁屏控制需创建媒体会话 | 锁屏显示播放控件 |
| 页面销毁回调 | aboutToDisappear 需清理 TTS 回调 | **MODERATE-10**：否则在已销毁页面触发 |

## 7. 书源约束

| 约束 | 说明 | 影响 |
|------|------|------|
| 书源格式 | Legado Tauri .js 文件 | 从 yckceo.com 导入 |
| AES 解密 | 部分书源正文用 AES-CBC 加密 | 需 `legado.base64ByteSlice` 和 `legado.aesDecryptB64Iv` API（未实现） |
| HTTP 书源不稳定 | `http://` 网站可能下线 | 推荐用 HTTPS 书源 |
| eval 全局作用域 | `_executeSource` 用 eval 定义函数 | **MINOR-3**：多源函数名冲突风险 |

## 8. 编译环境约束

```
JAVA_HOME     = E:\soft\DevEco Studio\jbr
DEVECO_SDK_HOME = E:\soft\DevEco Studio\sdk
hvigorw       = E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat
hdc           = E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe
```

## 9. 签名约束

| 约束 | 说明 |
|------|------|
| 签名配置 | `build-profile.json5` 中 signingConfigs，引用 `~/.ohos/config/` 下的 .cer/.p7b/.p12 |
| 密码 | DevEco Studio DecipherUtil 加密存储 |
| 复用 legado 签名 | Bundle name `com.legadoTeam.app` 已有签名材料 |
| 签名材料目录 | `signing/` 下有 cert-chain, profile, debug.p12 等 |
