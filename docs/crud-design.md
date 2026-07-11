# 听书 App — 书源/书架 CRUD 设计 + 章节显示修复

> 补充 LISTENBOOK-DESIGN.md，覆盖书源管理、书架管理 UI 设计及章节显示 bug 修复。

---

## 1. 问题背景

当前 App 缺少基础管理功能：
- 书源：只能导入，无法查看列表、删除、禁用
- 书架：只能自动添加和查看，无法删除
- 章节列表：HTTP 请求失败时返回空列表，用户看到空白页或无限 loading

日志证据（2026-07-09 01:10:15-16）：
```
fetchUrl FAIL: https://www.aaawz.cc/448/ err={"code":2300007,"message":"Failed to connect to the server"}
execute OK: chapterList, resultLen=2  ← 返回 "[]" 空数组，章节列表为空
```

根因：HTTP 请求无 User-Agent 时部分服务器拒绝连接。bookInfo/chapterList 返回空时 UI 无错误提示。

---

## 2. 书源管理设计

### 2.1 数据模型（已有，无需改动）

```typescript
interface BookSource {
  name: string;
  url: string;      // 书源网站 URL，用作去重 key
  code: string;     // 完整 .js 源码
  enabled: boolean; // 启用/禁用
}
```

### 2.2 后端 API（BookSourceEngine 新增）

| 方法 | 说明 |
|------|------|
| `removeSource(url: string): void` | 按 url 删除书源 |
| `toggleSource(url: string): void` | 切换启用状态 |
| `getSourceCount(): number` | 总数（含禁用） |
| `getEnabledCount(): number` | 启用数 |

已有：`getSources()` 返回仅启用的，`addSource()` 添加（需加 url 去重）。

### 2.3 UI 设计（SearchPage 书源面板改造）

当前书源按钮只切换导入输入框。改为展开完整管理面板：

```
┌─────────────────────────────────┐
│ 书源管理 (3个，2个启用)           │
├─────────────────────────────────┤
│ 天悦小说        [启用●]  [删除]  │
│ 3A小说          [启用●]  [删除]  │
│ 速读谷          [禁用○]  [删除]  │
├─────────────────────────────────┤
│ [书源URL输入框        ] [导入]   │
└─────────────────────────────────┘
```

- 每行：书源名 + Toggle 开关 + 删除按钮
- 底部：导入输入框（保留现有功能）
- 空列表时显示「暂无书源，请在下方导入」

---

## 3. 书架管理设计

### 3.1 后端 API（BookshelfManager 已有）

已有：`addBook()`、`removeBook()`、`getBookshelf()`、`updatePosition()`、`getItem()`。无需改动。

### 3.2 UI 设计（SearchPage 书架区域改造）

当前书架区域固定高度 180px，无法滚动，无删除操作。改为：

```
┌─────────────────────────────────┐
│ 书架 (3本)                       │
├─────────────────────────────────┤
│ 斗破苍穹                         │
│ 天蚕土豆 · 读到: 第三章          │  ← 长按弹出删除
│ ─────────────────────────────── │
│ 凡人修仙传                       │
│ 忘语 · 读到: 第十章              │  ← 长按弹出删除
└─────────────────────────────────┘
```

- 书架区域用 `layoutWeight(1)` 占满剩余空间（可滚动）
- 每条：长按弹出操作菜单（删除）
- 删除需确认（防误触）

实现方式：ArkTS `List` + `ListItem` 的 `onSwipe` 或长按菜单。最简方案：长按弹出 `AlertDialog` 确认删除。

---

## 4. 章节显示修复

### 4.1 默认 User-Agent

`fetchUrl` 中，当请求头无 User-Agent 时补一个默认值：

```typescript
const DEFAULT_UA = 'Mozilla/5.0 (Linux; Android 12; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

// 在 header 过滤逻辑后：
if (!headers['User-Agent'] && !headers['user-agent']) {
  headers['User-Agent'] = DEFAULT_UA;
}
```

### 4.2 空章节列表错误处理

`ChapterListPage.loadChapters()` 中，加载成功但列表为空时显示明确提示：

```typescript
if (list.length === 0) {
  this.errorMsg = '未获取到章节，该书源可能不可用或网络异常';
}
```

### 4.3 bookInfo 失败重试

bookInfo 和 chapterList 都依赖 HTTP 请求。若第一次失败（返回空），提供重试按钮（已有，只需确保错误路径触发 errorMsg）。

---

## 5. 实现清单

| 文件 | 改动 |
|------|------|
| `BookSourceEngine.ets` | `removeSource`、`toggleSource`、`getEnabledCount`、`addSource` 加去重、`fetchUrl` 加默认 UA |
| `SearchPage.ets` | 书源管理面板改造（列表+开关+删除）、书架长按删除、书架区域可滚动 |
| `ChapterListPage.ets` | 空章节列表错误提示 |

---

## 6. 验收对照

| 场景 | 验收点 |
|------|--------|
| 书源-查 | 点「书源」可见所有书源列表 |
| 书源-删 | 删除后列表更新，重启后确认 |
| 书源-改 | 禁用后不参与搜索 |
| 书源-增 | 重复导入不产生重复 |
| 书架-查 | 书架可滚动，显示完整信息 |
| 书架-删 | 长按可删除，重启后确认 |
| 章节显示 | 加载失败有明确提示+重试，非空白页 |
