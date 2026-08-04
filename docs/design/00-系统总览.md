# 听书 App — 完整设计与使用文档

## 1. 项目概述

**应用名称**：听书  
**Bundle Name**：`com.legadoTeam.app`（复用已有签名）  
**平台**：HarmonyOS NEXT 6.1+（API 24）  
**功能**：导入 Legado Tauri .js 书源 → 搜索小说 → 章节列表 → TTS 朗读 → 后台连续听书

### 依赖说明（无额外软件需求）

| 能力     | 来源                               | 需要额外安装 |
| ------ | -------------------------------- | ------ |
| TTS 语音 | HarmonyOS Core Speech Kit（聆小珊女声） | 否      |
| 书源     | 用户从 yckceo.com 导入 .js 文件         | 否      |
| 小说内容   | 书源规则抓取网站                         | 需联网    |
| 书架/进度  | HarmonyOS preferences 本地存储       | 否      |
| 后台播放   | backgroundModes + AVSession      | 否      |
| 锁屏控制   | AVSession 媒体会话                   | 否      |

---

## 2. 架构设计

### 2.1 整体架构

```
┌─────────────────────────────────────────┐
│            听书 App (ArkTS)              │
│                                         │
│  ┌─────────┐  ┌────────┐  ┌──────────┐ │
│  │搜索/书架 │  │目录列表 │  │ 朗读页   │ │
│  │Bookshelf│  │ChapterL│  │ReaderPage│ │
│  └────┬────┘  └───┬────┘  └────┬─────┘ │
│       │           │            │        │
│  ┌────▼───────────▼────────────▼─────┐  │
│  │         BookSourceEngine          │  │
│  │  (WebView 1x1 + URL拦截通信)      │  │
│  │                                   │  │
│  │  legado.http.get() → iframe桥接   │  │
│  │  legado.dom.parse() → DOMParser   │  │
│  │  运行 .js 书源 → 返回书籍数据      │  │
│  └───────────────────────────────────┘  │
│                                         │
│  ┌──────────┐  ┌──────────────────┐    │
│  │TTSManager│  │BookshelfManager  │    │
│  │(CoreSpeech│  │(preferences持久化)│    │
│  │ Kit)     │  │                  │    │
│  └──────────┘  └──────────────────┘    │
└─────────────────────────────────────────┘
```

### 2.2 文件结构

```
listenbook/
├── AppScope/app.json5                    # bundleName, 版本号
├── build-profile.json5                   # 签名配置
├── entry/src/main/
│   ├── module.json5                      # 权限 + backgroundModes
│   ├── resources/rawfile/bridge.html     # WebView JS引擎 + legado.* API
│   └── ets/
│       ├── entryability/EntryAbility.ets # 入口
│       ├── common/
│       │   ├── BookSourceEngine.ets      # 书源引擎（核心）
│       │   ├── TTSManager.ets            # TTS 朗读管理
│       │   ├── BookshelfManager.ets      # 书架持久化
│       │   └── Storage.ets               # preferences 封装
│       └── pages/
│           ├── MainPage.ets             # Tabs容器
│           ├── BookshelfView.ets        # 搜索 + 书架
│           ├── SourceView.ets           # 书源管理
│           ├── SettingsView.ets         # 设置 + 自测
│           ├── ChapterListPage.ets      # 章节目录
│           └── ReaderPage.ets           # 阅读 + TTS 控制
```

### 2.3 核心通信机制：WebView URL 拦截

**问题**：`javaScriptProxy` 和 `onConsole` 在 HarmonyOS 上不可靠  
**方案**：JavaScript 创建 `iframe`，src 设为 `bridge://req?{JSON}`，ArkTS 通过 `onUrlLoadIntercept` 拦截

```
JS 调用 legado.http.get(url)
  → 创建 iframe src="bridge://req?{id,action,args}"
  → ArkTS onUrlLoadIntercept 拦截
  → ArkTS 执行 HTTP 请求
  → ArkTS 调用 runJavaScript('window._resolveRequest(id, result)')
  → JS Promise resolve(result)
```

**关键约束**：

- WebView 必须 1x1 像素（0x0 不加载页面）
- `onUrlLoadIntercept` 中 `e.data` 类型为 `string | WebResourceRequest`，需用模板字符串转换
- HTTP 请求头需过滤 `Origin`、`Referer`、`Host`（HarmonyOS HTTP 模块拒绝这些头）

---

## 3. 功能清单

### Phase A — 后台连续听书 ✅

- `module.json5` 添加 `backgroundModes: ["audioPlayback"]`
- TTS 读完一章自动加载下一章并继续朗读
- `autoContinue` 标志：用户手动暂停时停止连读，手动播放时开启连读
- 修复 BookshelfView 重复 `onPageEnd` 回调

### Phase B — 书架 + 持久化 ✅

- 书源导入后保存到 preferences，重启不丢失
- 搜索结果点击后自动加入书架
- 书架显示书名、作者、上次读到章节
- 阅读位置记忆：章节索引 + 段落索引
- 退出阅读页时自动保存位置

### Phase C — 多书源并行搜索 ✅

- 同时搜索所有已导入书源（10秒超时/源）
- 结果按 bookUrl 去重
- 每条结果标注来源书源

### Phase D — 体验打磨 ✅

- 倍速：Slider 滑块（0.5x~2.0x，步长 0.25）
- 睡眠定时：🌙 按钮循环 15→30→60→关闭
- 控制栏两行布局：
  - 第一行：⏮ ▶/⏸ ⏭ [滑块] 🌙
  - 第二行：上一章 | 进度 | 下一章

---

## 4. 验证记录

### 4.1 已验证 ✅

| 测试项      | 结果                                          | 日志证据                |
| -------- | ------------------------------------------- | ------------------- |
| 编译       | BUILD SUCCESSFUL                            | hvigorw 28s         |
| 签名       | install bundle successfully                 | hdc install         |
| 书源导入     | Import OK: 速读谷, len=9892                    | fetchUrl OK         |
| 书源持久化    | Loaded 2 sources / Loaded 3 sources         | Storage initialized |
| 搜索（速读谷）  | search returned 1 results: 斗破苍穹 by 天蚕土豆     | execute OK: search  |
| 搜索（3A小说） | 用户确认搜索成功                                    | 用户反馈                |
| TTS 初始化  | TTS engine created / TTS ready              | A09902/TTSManager   |
| 桥接通信     | bridgeRequest → fetchUrl → resolveInWebView | URL拦截完整链路           |
| 书架显示     | 用户看到书架                                      | 用户反馈                |

### 4.2 待验证 ⏳

| 测试项                | 原因                                        | 修复状态                                      |
| ------------------ | ----------------------------------------- | ----------------------------------------- |
| bookInfo（GET请求）    | HarmonyOS HTTP模块拒绝 Origin/Referer 头 → 返回空 | **已修复**：fetchUrl 过滤 origin/referer/host 头 |
| chapterList（GET请求） | 同上                                        | **已修复**：同上                                |
| 章节正文+TTS朗读         | 依赖 bookInfo/chapterList 修复                | 待验证                                       |
| 后台播放               | 依赖完整流程通过                                  | 待验证                                       |
| 自动连读               | 依赖完整流程通过                                  | 待验证                                       |
| 睡眠定时               | 依赖完整流程通过                                  | 待验证                                       |
| 倍速滑块               | 依赖完整流程通过                                  | 待验证                                       |

### 4.3 已知问题

1. **速读谷书源不可用**：`http://www.sudugu.org` 网站已下线（HTTP 超时）
2. **3A小说正文加密**：chapterContent 使用 AES-CBC 解密，需要 `legado.base64ByteSlice` 和 `legado.aesDecryptB64Iv` API（当前 bridge 未实现）
3. **GET请求头过滤**：HarmonyOS HTTP 模块拒绝 `Origin`、`Referer`、`Host` 头 → 已在 fetchUrl 中过滤
4. **HarmonyOS ArkWeb 跨域限制**：ArkWeb 内核对 file/resource 协议有跨域限制，不影响当前架构（使用 $rawfile + URL拦截通信）
5. **设备屏幕锁定**：开发者模式下无法远程启动 App，需手动解锁后打开

---

## 5. 使用指南

### 5.1 首次使用

1. 打开「听书」App
2. 点「书源」按钮
3. 粘贴书源 URL（推荐）：
   - 3A小说：`https://www.yckceo.com/legadotauri/shuyuan/json/id/23`
   - 天悦小说：`https://www.yckceo.com/legadotauri/shuyuan/json/id/36`
   - 更多：https://www.yckceo.com/legadotauri/shuyuan/index.html
4. 点「导入」
5. 输入小说名 → 点「搜索」
6. 点击搜索结果 → 自动加入书架
7. 选择章节 → 点 ▶ 朗读

### 5.2 日常使用

- **书架**：App 打开后显示书架，点击继续阅读
- **朗读控制**：
  - ▶/⏸ 播放/暂停
  - ⏮/⏭ 上一段/下一段
  - 滑块调速 0.5x~2.0x
  - 🌙 睡眠定时 15/30/60 分钟
  - 上一章/下一章
- **后台播放**：切到其他 App 或锁屏后 TTS 继续播放
- **自动连读**：一章读完自动接下一章

### 5.3 书源推荐

选择书源时注意：

- ✅ 用 HTTPS 的网站（如 `https://www.aaawz.cc`）
- ❌ 用 HTTP 的网站可能不稳定（如 `http://www.sudugu.org` 已下线）
- ❌ 正文需要 AES 解密的书源暂不支持（如 3A小说的正文）

---

## 6. 开发指南

### 6.1 编译

```powershell
$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:PATH = "E:\soft\DevEco Studio\jbr\bin;$env:PATH"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"
& "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

### 6.2 安装

```powershell
& "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe" install "E:\workspace\listenbook\entry\build\default\outputs\default\entry-default-signed.hap"
```

### 6.3 查看日志

```powershell
& "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe" shell "hilog -x 2>/dev/null | grep 'A09901' | tail -30"
```

### 6.4 签名

签名材料复用 DevEco Studio 自动签名（bundle name: `com.legadoTeam.app`）：

- Keystore: `~/.ohos/config/default_DevEcoStudioProjects_*.p12`
- Password: 通过 hvigor DecipherUtil 解密（见 sign-harmonyos-hap skill）
- Profile: `~/.ohos/config/default_DevEcoStudioProjects_*.p7b`

---

## 7. 技术约束

| 约束         | 说明                                        |
| ---------- | ----------------------------------------- |
| ArkTS 严格模式 | 禁止 `any`/`unknown`，对象字面量需对应接口             |
| WebView 尺寸 | 必须 1x1 像素（0x0 不加载页面）                      |
| 通信方式       | URL 拦截（javaScriptProxy 不可用，onConsole 不稳定） |
| HTTP 头过滤   | HarmonyOS 拒绝 Origin/Referer/Host 头        |
| TTS 单次上限   | 10,000 字符（需分段）                            |
| TTS 离线声音   | 仅聆小珊女声（person: 0）                         |
| 后台播放       | 需 backgroundModes: ["audioPlayback"]      |
