# 40 — 本地书与 TXT：实现（白盒）

> **读者**：改本模块实现前读。**不写**：模块职责总览（见 `16-本地书籍与TXT解析.md`）、历史方案。
> **最后核验**：2026-11-06

## 4. 实现思路

### 4.1 章节标题正则（TxtParser 核心）

`CHAPTER_HEADING_REGEX` 是组合正则，行首匹配（`^` + `m` 标志），大小写不敏感（`i` 标志），全局匹配（`g` 标志）：

```ts
const CHAPTER_HEADING_REGEX =
  /^(第[一二三四五六七八九十百千零\d]+[章节回]\s*.+
  |第[一二三四五六七八九十百千零\d]+卷\s+.+
  |(?:序章|楔子|前言|引言|序言)(?=\s|$)
  |Chapter\s+\d+
  |卷[一二三四五六七八九十百千零\d]+\s*.+)/gim;
```

| 分支 | 匹配示例 | 防误匹配设计 |
|---|---|---|
| `第X章/节/回` | `第一章 风起` / `第二章标题` | `\s*` 允许无分隔符；量词集合 `[章节回]` 限定 |
| `第X卷` | `第一卷 大幕` | **要求 `\s+` 空格分隔**，防 `第一卷心菜` 误匹配 |
| `序章/楔子/前言/...` | `序章` / `楔子 楔` | `(?=\s\|$)` 前瞻，后跟空格或行尾 |
| `Chapter X` | `Chapter 1` / `chapter 2 Title` | `i` 标志大小写不敏感 |
| `卷X` | `卷一` / `卷1 序` | 独立卷标，数字后允许标题 |

**防误匹配示例**（来自源码注释）：

- `第一封信` — `封` 不在 `[章节回卷]` 量词集 → 不匹配
- `第一卷心菜` — `第X卷` 分支要求卷后跟 `\s+`，`心` 非空格 → 不匹配
- `卷心菜` — `心` 非数字 → 不匹配

### 4.2 解析流水线（parseChapters）

```
parseChapters(content)
   │
   ├─ 1. indices = findChapterHeadings(content)
   │      └─ CHAPTER_HEADING_REGEX.exec 循环（重置 lastIndex 防模块级正则状态残留）
   │
   ├─ 2. indices.length === 0?
   │      ├─ yes → return splitByChunkSize(content, 3000)   ← 兜底
   │      └─ no  → 继续
   │
   ├─ 3. chapters = splitByHeadings(content, indices)
   │      └─ 每段：首行（到 \n）为 name，剩余为 content
   │         无 \n 时取前 20 字符为 name，content 为空
   │
   └─ 4. 引言序章：indices[0] > 0 时，首标题前的内容 > 20 字 → unshift {name:'序章', content:intro}
```

**关键决策**：

| 决策 | 原因 |
|---|---|
| 兜底字数 3000 | 平衡章节粒度：太短（1000）章节过多，太长（10000）单章播放过久 |
| 引言阈值 20 字 | 过短的引言（如版权声明）不作为序章，避免目录噪音 |
| 无 `\n` 时 name 取前 20 字 | 兜底单行文件，避免 name 为整段超长文本 |
| `lastIndex = 0` 重置 | 模块级正则带 `g` 标志会保留 `lastIndex`，跨调用复用导致漏匹配 |

### 4.3 持久化（importBook）

```
importBook(bookName, content)
   │
   ├─ bookKey = `local_${bookName.replace(/\s+/g, '_')}`   ← 空白转下划线
   │
   ├─ chapters = parseChapters(content)
   ├─ data = { bookName, chapters }
   ├─ filePath = `${filesDir}/local_${bookKey}.json`
   │
   ├─ try:
   │    file = openSync(filePath, CREATE | READ_WRITE)
   │    writeSync(file.fd, JSON.stringify(data))
   └─ finally:
        if (file) closeSync(file)   ← finally 块确保关闭
```

**关键决策**：

| 决策 | 原因 |
|---|---|
| `bookKey` 前缀 `local_` | 与书源 `bookKey`（`BookshelfManager.makeBookKey` 的 `name\u0001author`）区分，避免碰撞 |
| 空白转 `_` | 文件名安全，避免空格/换行导致的路径问题 |
| JSON 而非 preferences | 大书籍（数百章）JSON 体积可能超 preferences 单 key 限制（错题 #6 同类教训） |
| `finally` 关闭 | `writeSync` 失败也确保 `closeSync`，防文件描述符泄漏（错题 #5 同类教训） |

### 4.4 读取与缓存（getBookData）

```
getBookData(bookKey)
   │
   ├─ 1. bookCache.get(bookKey)  ← 命中直接返回
   │      └─ hit → return cached
   │
   ├─ 2. 未命中：fileIo.accessSync(filePath)?
   │      └─ no → return null
   │
   ├─ 3. readTextSync(filePath) → JSON.parse → LocalBookData
   │
   ├─ 4. bookCache.set(bookKey, data)   ← 回填缓存
   │
   └─ 5. return data
```

- 缓存为 `Map<string, LocalBookData>`，无容量上限（本地书数量有限，不做 LRU）。
- `removeBook` 时同步清缓存 + 删文件，避免脏读。

### 4.5 章节 URL 协议

```ts
chapters.map((ch, idx) => ({ name: ch.name, url: `local://${bookKey}/${idx}` }))
```

- `local://{bookKey}/{chapterIndex}` 是虚拟 URL，不发起网络请求。
- `ChapterLoader` 检测 `url.startsWith('local://')` 时分流到 `LocalBookManager.getChapterContent`，否则走 `BookSourceEngine.chapterContent`。

### 4.6 splitByChunkSize 兜底

```
for (i = 0; i < content.length; i += chunkSize)
   chunk = content.substring(i, min(i+chunkSize, length)).trim()
   if (chunk) chapters.push({ name: `第${chapters.length+1}节`, content: chunk })
```

- 自动命名 `第N节`（1-indexed），与 `第X章` 正则命名风格一致。
- `trim()` 跳过纯空白块，避免空章节。

---

## 5. 状态管理

### 5.1 单例字段

| 字段 | 类型 | 初始值 | 说明 |
|---|---|---|---|
| `instance` | `LocalBookManager \| null` | `null` | 单例（静态） |
| `filesDir` | `string` | `''` | 文件根目录，`init(ctx)` 注入 |
| `bookCache` | `Map<string, LocalBookData>` | `new Map()` | 内存缓存，读取时回填 |

### 5.2 缓存状态机

> **换书驱逐（2026-10-27 内存审计 P1）**：`getChapterContent` / `getChapterContentAsync` 缓存未命中时先执行 `clearOtherBooks(bookKey)`——删除所有非 `${bookKey}/` 前缀的章节缓存键，仅保留当前书。导入路径不灌缓存（切章已写盘持久化），整本全文不再常驻内存。

```
[未加载] ──getChapterList/getChapterContent──▶ [查找缓存]
                                                   │
                                    ┌──────────────┴──────────────┐
                                    ▼                              ▼
                              [缓存命中]                       [缓存未命中]
                              return cached                        │
                                                                   ▼
                                                            [读文件]
                                                    ┌──────────────┴──────────────┐
                                                    ▼                              ▼
                                              [文件不存在]                    [文件存在]
                                              return null                     │
                                                                               ▼
                                                                        [JSON.parse]
                                                                        bookCache.set
                                                                        return data
```

### 5.3 导入生命周期

```
[importBook 调用]
   │
   ├─ parseChapters(content)          ← CPU 密集（大文件可能 100ms+）
   ├─ JSON.stringify(data)            ← 内存占用峰值
   ├─ openSync → writeSync → closeSync ← 文件 IO
   └─ return ImportResult             ← 不主动入缓存（下次读取时加载）
```

### 5.4 删除状态流转

```
removeBook(bookKey)
   ├─ bookCache.delete(bookKey)       ← 先清缓存
   └─ fileIo.unlinkSync(filePath)     ← 再删文件
```

先清缓存后删文件，避免删文件后缓存仍命中返回旧数据的窗口。

---

## 6. 错误处理

### 6.1 文件操作错误

| 错误场景 | 处理方式 | hilog |
|---|---|---|
| `getBookData` 文件读取/JSON 解析失败 | try-catch，返回 `null` | `getBookData failed: %s` |
| `importBook` `openSync`/`writeSync` 失败 | try-catch 记录，**不中断返回**（仍返回章节列表） | `importBook write failed: %s` |
| `closeSync` 失败 | finally 块内层 try-catch | `closeSync failed: %s` |
| `hasBook` `accessSync` 异常 | try-catch，返回 `false` | `hasBook accessSync failed: %s` |
| `removeBook` `unlinkSync` 失败 | try-catch 记录（缓存已清，文件残留不影响） | `removeBook failed: %s` |

### 6.2 解析边界

| 场景 | 处理 |
|---|---|
| `content` 为空字符串 | `findChapterHeadings` 返回 `[]` → `splitByChunkSize` 返回 `[]`（空数组） |
| 无章节标题的纯文本 | `splitByChunkSize(content, 3000)` 兜底切分 |
| 单行超长文本（无 `\n`） | `splitByHeadings` 取前 20 字符为 `name`，`content` 为空 |
| 章节标题在文件首行 | `indices[0] === 0` → 不生成序章 |

### 6.3 索引越界

```ts
getChapterContent(bookKey, chapterIndex):
  if (!data || chapterIndex < 0 || chapterIndex >= data.chapters.length) return '';
```

- 越界返回空字符串，调用方（TTS/阅读器）按空内容处理，不抛异常。

### 6.4 日志规范

- `hilog` domain `0x9905`，TAG `'LocalBookManager'`。
- 格式统一：`'operation failed: %s'` + `(e as Error).message`。
- `TxtParser` 为纯函数，**不使用 hilog**（无副作用原则，见错题 #6）。

### 6.5 错误容忍策略

`importBook` 的写文件失败不中断返回——即使持久化失败，调用方仍拿到 `chapters` 列表，可在当前会话使用（但退出后丢失）。这是**可用性优先于持久性**的取舍，因为解析本身已成功，丢弃结果无意义。

---

## 7. 已知限制

| # | 限制 | 原因 | 影响 | 缓解 |
|---|---|---|---|---|
| L1 | `bookKey` 仅用书名生成 | `local_${bookName.replace(/\s+/g,'_')}`，不含作者/哈希 | 同名不同作者的本地书会碰撞，后导入覆盖前者 | 实际本地书数量少，用户可改名区分 |
| L2 | 仅支持 UTF-8 编码 | 上游 `TextDecoder.create('utf-8')` 硬编码 | GBK/GB2312 编码 TXT 会乱码 | 可扩展编码检测（chardet / BOM 判断） |
| L3 | 内存缓存无上限 | `bookCache: Map` 无 LRU 淘汰 | 导入大量大书籍可能内存膨胀 | 本地书数量有限（通常 < 50），暂不处理 |
| L4 | 正则不识别 `第X节` 独立标题 | `[章节回]` 合并分支，`节` 允许无分隔符 | `第一节标题` 被识别为章节（符合预期），但 `第一节` 单独成行也可能误匹配正文 | 实际正文罕见表述，可接受 |
| L5 | `splitByChunkSize` 硬编码 3000 字 | `parseChapters` 调用 `splitByChunkSize(content, 3000)` | 无标题文件的章节粒度固定 | 可暴露参数让调用方配置 |
| L6 | 无增量更新 | 重新导入同名书会覆盖文件 | 章节索引变化导致书签/阅读进度错位 | `removeBook` 后重新导入是推荐流程 |
| L7 | `importBook` 不入缓存 | 导入后立即 `getChapterList` 会触发一次文件读 | 多一次 IO（可忽略） | 设计选择，保持缓存一致性简单 |
| L8 | 正则不匹配英文 `Volume X` / `Prologue` | 仅支持中文量词 + `Chapter X` | 英文小说的 `Volume 1` / `Prologue` 不被识别 | 可扩展正则分支 |
| L9 | 大文件解析无流式处理 | `parseChapters(content)` 接收完整字符串 | 超大 TXT（> 10MB）内存占用高 | ArkTS `readTextSync` 限制下可接受 |
| L10 | `bookKey` 不去重后缀 | 与 `SearchSort.makeSearchKey` 不同 | `斗破苍穹.txt` 与 `斗破苍穹 全集.txt` 生成不同 key | 本地导入不涉及多源去重，设计如此 |

---
