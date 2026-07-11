# 设计文档：TabBar 分页 + 无边框暗黑风格

> 日期: 2026-07-11
> 状态: 待用户审核

## 1. 概述

将当前单页面 SearchPage 拆分为 3 个独立 Tab 页面（书架/书源/设置），使用 ArkUI Tabs 组件实现底部导航。全局暗黑风格，按钮采用填充式无边框设计。

## 2. 架构

### 文件结构

```
pages/
├── MainPage.ets          # 新建 — Tabs 容器 + WebView bridge
├── BookshelfView.ets     # 新建 — Tab 0: 搜索 + 书架
├── SourceView.ets        # 新建 — Tab 1: 书源管理
├── SettingsView.ets      # 新建 — Tab 2: 设置
├── ChapterListPage.ets   # 不变 — router.pushUrl
└── ReaderPage.ets        # 不变 — router.pushUrl
```

### 导航流

```
MainPage (Tabs)
├── Tab 0: BookshelfView
│   ├── 搜索栏 (TextInput + 搜索按钮)
│   ├── 书架列表
│   └── 空状态提示
├── Tab 1: SourceView
│   ├── 书源列表 (名称 + 状态 + 开关 + 删除)
│   ├── 导入输入框
│   └── 校验/自测按钮
├── Tab 2: SettingsView
│   ├── 缓存管理
│   └── 关于
│
└── router.pushUrl → ChapterListPage → ReaderPage
```

### WebView Bridge

WebView (1x1 pixel) 放在 MainPage 中，所有 Tab 共享。BookSourceEngine 单例持有 controller，Tab 切换不重新初始化。

## 3. 视觉规范

### 色板

| 用途 | 色值 |
|------|------|
| 主背景 | `#121212` |
| TabBar 背景 | `#1e1e1e` |
| 卡片/列表项 | `#1e1e1e` |
| 按钮填充 | `#2a2a2a` |
| 按钮按下 | `#3a3a3a` |
| 主文字 | `#e0e0e0` |
| 次要文字 | `#888` |
| 提示文字 | `#666` |
| 边框/分割线 | `#333` |
| 选中强调 | `#64b5f6` |
| 删除/错误 | `#ef5350` |
| 书架项底色 | `#1e2a1e` |

### 按钮样式（填充式无边框）

```typescript
Button('搜索', { type: ButtonType.Normal })
  .backgroundColor('#2a2a2a')
  .fontColor('#e0e0e0')
  .borderRadius(8)
  .borderWidth(0)
```

- 无边框（`borderWidth(0)`）
- 深色填充背景（`#2a2a2a`）
- 圆角 8px
- 按下时背景变亮（系统默认按压效果或 `stateStyles`）

### TabBar 样式

- 底部固定，高度 56dp
- 背景 `#1e1e1e`，顶部 0.5px 分割线 `#333`
- 每个 Tab：图标(20dp) + 文字(11sp)
- 选中：`#64b5f6`，未选中：`#666`
- 图标用 Unicode 字符：📚 / 📋 / ⚙️

## 4. 各 Tab 页面设计

### Tab 0: BookshelfView

```
┌─────────────────────────────────┐
│ [搜索小说...          ] [搜索]  │  ← 搜索栏
├─────────────────────────────────┤
│ 状态提示文字                     │
├─────────────────────────────────┤
│ 书架 (3本)                       │
│ ┌─────────────────────────────┐ │
│ │ 斗破苍穹            2源     │ │  ← 书架项
│ │ 天蚕土豆                     │ │
│ │ 读到: 第五章 聚气散          │ │
│ └─────────────────────────────┘ │
│ ┌─────────────────────────────┐ │
│ │ 凡人修仙传          1源     │ │
│ │ 忘语                         │ │
│ │ 读到: 第十章                 │ │
│ └─────────────────────────────┘ │
├─────────────────────────────────┤
│ 📚书架    📋书源    ⚙️设置     │  ← TabBar
└─────────────────────────────────┘
```

- 搜索栏：TextInput (70%) + 搜索按钮 (30%)，无边框填充式
- 书架项：卡片样式，`#1e2a1e` 底色，长按删除
- 搜索结果：替换书架区域显示，返回后恢复书架
- 空状态：居中 "📚 导入书源后搜索小说"

### Tab 1: SourceView

```
┌─────────────────────────────────┐
│ 书源管理 (5个，3个可用)  [校验] │
├─────────────────────────────────┤
│ ✓ 笔趣阁          [启用●] [删除]│
│ ✗ 速读谷          [禁用○] [删除]│
│ ✓ 69书吧          [启用●] [删除]│
├─────────────────────────────────┤
│ [书源URL...           ] [导入]  │
├─────────────────────────────────┤
│ 📚书架    📋书源    ⚙️设置     │
└─────────────────────────────────┘
```

- 每行：状态图标 + 源名 + Toggle + 删除按钮
- 状态：✓ = available, ✗ = 不可达
- 导入：URL 输入 + 导入按钮，支持合集 JSON 数组
- 校验按钮：触发 `checkAllSources()`，3s 超时/源

### Tab 2: SettingsView

```
┌─────────────────────────────────┐
│ 设置                            │
├─────────────────────────────────┤
│ 缓存                            │
│   章节缓存: 42章                │
│   [清除缓存]                    │
├─────────────────────────────────┤
│ 关于                            │
│   听书 v1.0.1                   │
│   Bundle: com.legadoTeam.app    │
├─────────────────────────────────┤
│ 📚书架    📋书源    ⚙️设置     │
└─────────────────────────────────┘
```

- 缓存大小 + 清除按钮
- 版本信息
- 后续扩展：字体大小、夜间模式

## 5. 数据流

```
MainPage.aboutToAppear
  → Storage.init(ctx)
  → AVSessionManager.init(ctx)
  → BookSourceManager.load()
  → BookshelfManager.load()
  → ContentCache.load()
  → TTSManager.init()
  → BookSourceManager.checkAllSources()  (异步，不阻塞 UI)
```

- Tab 切换不触发数据重载（Tabs 组件保持状态）
- 搜索结果在 BookshelfView 内部 @State 管理
- 书源列表在 SourceView 内部 @State 管理
- 数据变更通过 Manager 单例通知（直接刷新 @State）

## 6. 迁移计划

| 步骤 | 改动 |
|------|------|
| 1 | 新建 MainPage.ets — Tabs 容器 + WebView bridge + 数据初始化 |
| 2 | 新建 BookshelfView.ets — 从 SearchPage 提取搜索 + 书架逻辑 |
| 3 | 新建 SourceView.ets — 从 SearchPage 提取书源管理逻辑 |
| 4 | 新建 SettingsView.ets — 缓存 + 关于 |
| 5 | 更新 EntryAbility — loadContent 改为 'pages/MainPage' |
| 6 | 更新 main_pages.json — 注册新页面 |
| 7 | 删除 SearchPage.ets（逻辑已拆分到各 View） |
| 8 | 全局按钮样式统一为填充式无边框 |

## 7. 约束

- ArkTS 严格模式：禁止 `any`/`unknown`，对象字面量需对应接口
- 暗黑风格：`COLOR_MODE_DARK` + 硬编码暗色色值
- 无硬编码书源：推荐源列表已移除，纯用户导入
- WebView bridge：1x1 pixel，URL 拦截通信
