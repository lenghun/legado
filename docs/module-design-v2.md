# 听书 App — 模块化架构设计 v2

> 核心原则：模块隔离、多源切换、全量缓存、无硬编码源、自动校验。

---

## 一、模块划分

```
┌──────────────────────────────────────────┐
│              底部 TabBar                  │
│  [书架]    [书源]    [设置]               │
├──────────┬──────────┬───────────────────┤
│          │          │                   │
│ BookshelfPage │ SourcePage │ SettingsPage│
│          │          │                   │
├──────────┴──────────┴───────────────────┤
│              共享模块层                    │
│  ┌─────────────┐ ┌──────────────────┐   │
│  │BookSource   │ │BookshelfManager  │   │
│  │Manager      │ │(多源切换)         │   │
│  │(自动校验)    │ │                  │   │
│  └──────┬──────┘ └────────┬─────────┘   │
│         │                 │              │
│  ┌──────┴─────────────────┴──────────┐  │
│  │         ContentCache              │  │
│  │  (章节内容缓存 + 章节列表缓存)      │  │
│  └───────────────────────────────────┘  │
│         │                                │
│  ┌──────┴──────────────────────────┐    │
│  │      BookSourceEngine           │    │
│  │  (Legado规则引擎 + WebView桥接)  │    │
│  └─────────────────────────────────┘    │
└──────────────────────────────────────────┘
```

---

## 二、数据模型变更

### BookSource（变更）

```typescript
interface BookSource {
  name: string;
  url: string;           // 书源网站URL（唯一标识 + 去重key）
  code: string;          // 完整源码（JSON或JS）
  enabled: boolean;      // 用户手动启用/禁用
  available: boolean;    // 自动校验结果（3s超时）
  lastCheckTime: number; // 上次校验时间戳
}
```

### BookshelfItem（变更 — 多源）

```typescript
interface BookshelfItem {
  bookKey: string;        // name+author 拼接的唯一标识（跨源去重）
  bookName: string;
  author: string;
  coverUrl: string;
  // 多源支持：同一本书可来自多个书源
  sourceUrls: string[];   // 所有提供此书的书源URL列表
  activeSourceUrl: string; // 当前使用的书源URL
  // 每个源的独立URL（不同源bookUrl不同）
  bookUrls: Record<string, string>; // sourceUrl → bookUrl 映射
  // 阅读位置（全局，不绑定源）
  lastChapterIndex: number;
  lastChapterName: string;
  lastChunkIndex: number;
  updatedAt: number;
}
```

### CacheEntry（新增）

```typescript
interface CacheEntry {
  key: string;        // chapterUrl 或 bookUrl
  data: string;       // 内容或章节列表JSON
  timestamp: number;  // 缓存时间
}
```

---

## 三、各模块职责

### 3.1 BookSourceManager（独立模块）

| 方法 | 说明 |
|------|------|
| `importFromUrl(url)` | 导入单个源或合集（JSON数组） |
| `removeSource(url)` | 删除书源 |
| `toggleSource(url)` | 手动启用/禁用 |
| `getAvailableSources()` | 返回 enabled && available 的源 |
| `getAllSources()` | 返回全部源（含不可用） |
| `checkSource(url)` | 3s超时校验：发搜索请求，成功=available |
| `checkAllSources()` | 批量校验所有源（并行，每个3s超时） |
| `getSource(url)` | 获取单个源 |

**自动校验逻辑：**
- App 启动时调用 `checkAllSources()`
- 导入新源时自动校验
- 校验 = 发一个简单搜索请求，3s内返回有效结果=available
- 不可达的源 `available=false`，不参与搜索
- 用户可手动「重新校验」

### 3.2 BookshelfManager（重构 — 多源）

| 方法 | 说明 |
|------|------|
| `addBook(item)` | 添加书，支持多源合并（同name+author=同一本） |
| `addSourceToBook(bookKey, sourceUrl, bookUrl)` | 为已有书添加源 |
| `switchSource(bookKey, sourceUrl)` | 切换当前源 |
| `getBookshelf()` | 返回书架列表 |
| `getItem(bookKey)` | 获取单本 |
| `removeBook(bookKey)` | 删除 |
| `updatePosition(bookKey, ...)` | 更新阅读位置 |
| `getActiveSourceUrl(bookKey)` | 获取当前源 |

**多源切换逻辑：**
- 搜索时，多源可能返回同一本书（name+author相同）
- 合并为一个 BookshelfItem，记录所有源
- 书源失效时，用户可切换到另一个源
- 切换源后，chapterList 和 chapterContent 从新源获取

### 3.3 ContentCache（新增）

| 方法 | 说明 |
|------|------|
| `getChapterContent(chapterUrl)` | 获取缓存内容 |
| `putChapterContent(chapterUrl, data)` | 缓存内容 |
| `getChapterList(bookKey)` | 获取缓存的章节列表 |
| `putChapterList(bookKey, data)` | 缓存章节列表 |
| `clearBook(bookKey)` | 清除某书的所有缓存 |
| `clearAll()` | 清空缓存 |
| `getCacheSize()` | 缓存条目数 |

**缓存策略：**
- LRU 淘汰，最多 100 章
- 章节列表不淘汰（每本书保留一份）
- 离线时可读缓存内容
- 拉取新内容时刷新缓存

### 3.4 BookSourceEngine（不变）

保持现有 Legado 规则引擎 + Tauri JS 引擎 + WebView 桥接。作为底层执行引擎，被上层调用。

---

## 四、页面结构

### 4.1 TabBar 导航

```
┌─────────────────────────────┐
│                             │
│       当前 Tab 内容          │
│                             │
│                             │
├──────┬──────┬──────────────┤
│ 📚书架 │ 📋书源 │ ⚙️设置     │
└──────┴──────┴──────────────┘
```

- 底部固定 TabBar，3 个 Tab
- 暗黑风格：`#121212` 背景 + `#1e1e1e` TabBar
- 选中 Tab 高亮 `#64b5f6`

### 4.2 BookshelfPage（书架模块）

- 网格/列表显示书籍
- 每本：书名 + 作者 + 上次读到 + 源数量
- 点击 → 直达阅读页
- 长按 → 菜单：切换源 / 删除 / 清除缓存
- 下拉刷新：重新校验书源可用性

### 4.3 SourcePage（书源模块）

- 书源列表：名称 + 状态(✓可用/✗不可达) + 开关 + 校验时间
- 导入：URL 输入框（支持合集链接）
- 校验：「全部校验」按钮
- 删除：单条删除
- 无硬编码推荐源 — 纯用户导入

### 4.4 SettingsPage（设置模块）

- 缓存管理：查看大小 / 清除缓存
- TTS 设置：倍速默认值
- 关于：版本号
- 后续扩展：字体大小 / 夜间模式切换

---

## 五、用户用例

### UC-01：导入书源合集

1. 点「书源」Tab → 粘贴合集 URL → 导入
2. 系统自动校验每个源（3s超时/源）
3. 列表显示每个源 + 可用性状态
4. 不可达的源自动标记 ✗，不参与搜索

### UC-02：搜索并打开书

1. 在书架页搜索框输入关键词
2. 所有可用源并行搜索
3. 结果按 name+author 去重，合并多源
4. 点击结果 → 直达阅读页 + 自动加入书架
5. 书架记录所有提供此书的源

### UC-03：切换书源

1. 书架长按书 → 「切换源」
2. 显示所有可用源列表
3. 选择新源 → 重新加载章节列表
4. 阅读位置保持（同书同名章节）

### UC-04：离线阅读

1. 之前读过的章节已缓存
2. 断网打开书架 → 点书 → 阅读页
3. 缓存的章节可读
4. 未缓存的章节提示「需要网络」

### UC-05：书源失效自动处理

1. 书源网站改版 → 搜索返回空/超时
2. 自动校验标记 available=false
3. 书架书的该源标记不可用
4. 如果书有其他可用源 → 提示切换
5. 如果无其他源 → 提示「请导入新书源」

### UC-06：刷新缓存

1. 阅读页下拉 → 重新拉取当前章节内容
2. 设置页「清除缓存」→ 清除所有缓存
3. 书架长按「清除本书缓存」→ 清除单本

---

## 六、实现清单

| 文件 | 改动 |
|------|------|
| `docs/module-design-v2.md` | 本文档 |
| `common/BookSourceManager.ets` | 新建 — 从 BookSourceEngine 拆出源管理 + 自动校验 |
| `common/BookshelfManager.ets` | 重构 — 多源支持 |
| `common/ContentCache.ets` | 新建 — LRU 缓存 |
| `common/BookSourceEngine.ets` | 精简 — 只保留执行引擎，移除源管理 |
| `pages/MainPage.ets` | 新建 — TabBar 容器 |
| `pages/BookshelfPage.ets` | 新建 — 独立书架页 |
| `pages/SourcePage.ets` | 新建 — 独立书源页 |
| `pages/SettingsPage.ets` | 新建 — 设置页 |
| `pages/SearchPage.ets` | 精简或移除 — 搜索功能并入书架页 |
| `pages/ChapterListPage.ets` | 适配多源 |
| `pages/ReaderPage.ets` | 适配缓存 + 多源 |
| `SearchPage.ets` | 移除推荐源硬编码 |
