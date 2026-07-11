# 听书 App — 完整设计文档

> 本文档是所有设计方案的最终归档。包含架构、模块、约束、用例、方法论。
> 最后更新: 2026-07-11

---

## 目录

1. [项目概述](#1-项目概述)
2. [架构设计](#2-架构设计)
3. [模块划分](#3-模块划分)
4. [TabBar 分页设计](#4-tabbar-分页设计)
5. [视觉规范](#5-视觉规范)
6. [端到端用户场景](#6-端到端用户场景)
7. [技术约束](#7-技术约束)
8. [Legado 规则引擎](#8-legado-规则引擎)
9. [方法论](#9-方法论)

---

## 1. 项目概述

**应用名称**：听书
**Bundle Name**：`com.legadoTeam.app`
**平台**：HarmonyOS NEXT 6.1+（API 24）
**语言**：ArkTS（严格模式）
**功能**：导入 Legado 标准书源 → 搜索小说 → TTS 朗读 → 后台连续听书

---

## 2. 架构设计

```
MainPage (Tabs 容器 + WebView bridge)
├── Tab 0: BookshelfView (搜索 + 书架)
├── Tab 1: SourceView (书源管理 + 导入)
├── Tab 2: SettingsView (缓存 + 关于)
│
└── router.pushUrl → ChapterListPage → ReaderPage
    ReaderPage: Stack overlay 沉浸式 + 换源面板
```

### 共享模块层

| 模块 | 职责 |
|------|------|
| BookSourceEngine | Legado 规则引擎 + WebView 桥接 |
| BookSourceManager | 书源管理 + 自动校验(3s) + 文件存储 |
| BookshelfManager | 多源书架 + 位置记忆 + 源删除联动 |
| ContentCache | LRU 缓存 (100章 + 章节列表) |
| TTSManager | TTS + 分块 + 倍速持久化 + startChunk |
| AVSessionManager | 锁屏 + 后台 + 蓝牙 + 后台任务 |
| Storage | preferences + 文件存储 (TextDecoder) |

---

## 3. 模块划分

### BookSourceManager
- `importFromUrl(url)` — 导入单个/合集
- `removeSource(url)` / `toggleSource(url)`
- `getSources()` — enabled && available
- `checkSource(url)` — 3s 超时校验
- `checkAllSources()` — 并行批量校验
- 存储：文件 `sources.json`（preferences 有 8KB 限制）

### BookshelfManager
- `addBook(name, author, sourceUrl, bookUrl, coverUrl)` — 同 name+author 合并多源
- `switchSource(bookKey, sourceUrl)` — 切换源
- `removeSourceFromBooks(sourceUrl)` — 源删除联动
- `updatePosition(bookKey, chapterIndex, chapterName, chunkIndex)`

### ContentCache
- `getChapterContent(url)` / `putChapterContent(url, data)` — LRU 100章
- `getChapterList(bookKey)` / `putChapterList(bookKey, data)`

### AVSessionManager
- `init(context)` — 创建 AVSession + 注册事件 + 激活
- `setMetadata(bookName, chapterName)` — 锁屏元数据
- `setPlaying(isPlaying)` — 播放状态 + 后台任务启停
- 事件：play/pause/playNext/playPrevious/stop

### TTSManager
- `speak(text, startChunk)` — 从指定块恢复
- `pause()` / `resume()` / `next()` / `previous()`
- `setSpeed(speed)` — 持久化到 Storage
- `getCurrentChunk()` — 供 ReaderPage 保存位置

---

## 4. TabBar 分页设计

ArkUI `Tabs` 组件，底部固定。

- Tab 0: BookshelfView — 搜索栏 + 书架列表 + 搜索结果
- Tab 1: SourceView — 导入栏(顶部) + 书源列表 + ⋮ 更多操作(检测)
- Tab 2: SettingsView — 缓存管理 + 关于

TabBar 纯文字，无图标。选中 `#ffffff` Bold，未选中 `#666`。

---

## 5. 视觉规范

### 色板（暗黑风格）

| 用途 | 色值 |
|------|------|
| 主背景 | `#121212` |
| 卡片/列表项 | `#1e1e1e` |
| 按钮填充 | `#2a2a2a` |
| 主文字 | `#e0e0e0` / `#ffffff` |
| 次要文字 | `#888` / `#666` |
| 边框 | `#333` |
| 选中强调 | `#64b5f6` |
| 删除/错误 | `#ef5350` |

### 按钮

`ButtonType.Normal` + `#2a2a2a` + `borderRadius(8)` + `fontColor('#ffffff')`

### 阅读页 (Stack overlay)

- 内容：`fontSize(22)` `lineHeight(40)` 全屏不变
- 顶栏：`position({ x: 0, y: 0 })` 浮在顶部
- 底栏：`position({ x: 0, y: '100%' }).markAnchor({ x: 0, y: '100%' })` 浮在底部
- 点击中心切换控件显隐，内容不重排

### 换源面板

列表式，和搜索结果风格一致。当前源置顶置灰，未关联源自动搜索。

---

## 6. 端到端用户场景

| ID | 意图 | 路径 |
|----|------|------|
| J0 | 获取书源 | 书源Tab → 粘贴URL → 导入 → 自动校验 |
| J1 | 找书 | 书架Tab → 搜索 → 点结果 → 直达阅读页 |
| J2 | 看书 | 阅读页 → 全屏沉浸 → 点击中心 → 控件 |
| J3 | 听书 | 阅读页 → 听书 → 速度/定时 → 锁屏控制 |
| J4 | 继续读 | 书架 → 点书 → 直达上次位置 |
| J5 | 换源 | 阅读页 → 换源 → 列表 → 自动搜索 → 切换 |

---

## 7. 技术约束

### 平台
- HarmonyOS NEXT 6.1+ (API 24), ArkTS 严格模式
- 禁止 `any`/`unknown`, 禁止 `delete` 操作符
- `TextDecoder` 不可用 → 用 `util.TextDecoder` from `@kit.ArkTS`

### WebView
- URL 拦截: JS iframe `bridge://req?{JSON}` → ArkTS `onUrlLoadIntercept`
- WebView 1x1 像素
- 请求 ID 必须传递
- eval 变量冲突 (let/const 全局声明)

### HTTP
- 禁止 Origin/Referer/Host 头
- 默认 User-Agent 必须补
- header 需 `as Record<string, string>` cast

### TTS
- 单次 speak() 上限 10,000 字符
- `speak(text, startChunk)` 支持位置恢复
- volume=0 (调试静音，发布改 0.8)

### 持久化
- preferences 单值限制 8KB → 书源用文件存储 `sources.json`
- `fileIo.accessSync` 返回 void，文件不存在抛异常
- `getFile` 用 `util.TextDecoder.create('utf-8').decodeWithStream()`

### 后台播放
- `backgroundTaskManager.startBackgroundRunning()` 运行时调用
- AVSession: `import { avSession } from '@kit.AVSessionKit'` (小写 avSession)
- PlaybackState: `PLAYBACK_STATE_PLAY=2`, `PAUSE=3`
- `wantAgent.getWantAgent(info)` 不传 context
- `@State isToggling` 才能触发 UI 更新 (private 不行)

### 流程
- 书架→直达阅读页: `autoOpenReader` + `router.replaceUrl`
- Stack overlay: 顶栏 `position({x:0,y:0})`, 底栏 `position+markAnchor`
- 换源: 只显示可用源, 自动并行搜索未关联源

---

## 8. Legado 规则引擎

双格式: Legado JSON (`_executeLegadoSource`) + Tauri JS (`_executeSource`)

规则语法: CSS选择器 / JSONPath / `||` OR / `&&` AND / `##regex` / `@js`

Node.js 单测 10/10 通过, ArkTS 自测 17/17 通过。

---

## 9. 方法论

端到端场景驱动 + 子 agent 多轮检视:
1. 写端到端旅程
2. 构建场景矩阵
3. Explore 审计代码
4. Oracle 检视场景
5. 合并收敛
6. 实现 + 编译
7. 真机验证 (uitest + hilog)
8. 迭代

验证层级: L1 Node.js单测 → L2 编译 → L3 设备自测 → L4 真机集成
