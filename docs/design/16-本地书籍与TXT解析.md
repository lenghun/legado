# 25 — 本地书籍与 TXT 解析（LocalBookManager / TxtParser）

> 本文档描述 `LocalBookManager` 与 `TxtParser` 两个模块的设计：本地 TXT 书籍的导入、章节解析、存储与读取。
> `LocalBookManager` 是有状态单例（导入 + JSON 持久化 + 内存缓存），`TxtParser` 是无副作用纯函数模块（章节标题正则 + 切分），可独立单测。
> 所有接口签名保持英文原样，说明文字用中文。
> 关联模块：BookSourceEngine（`ChapterItem` 类型来源）、BookshelfManager（书架持久化）、BookshelfView（导入入口）。

---

## 1. 概述

### 1.1 模块定位

| 模块 | 文件 | 行数 | 职责 | 状态性 |
|---|---|---|---|---|
| `LocalBookManager` | `entry/src/main/ets/common/LocalBookManager.ets` | 131 | 单例：本地 TXT 导入、章节解析调度、JSON 文件持久化、内存缓存、章节列表/内容读取、删除 | 有状态单例 |
| `TxtParser` | `entry/src/main/ets/common/TxtParser.ets` | 84 | 纯函数：章节标题正则匹配、按标题切分、按字数兜底切分、引言序章处理 | 纯函数（无副作用） |

### 1.2 为什么需要本地书籍模块

- 听书 App 的核心内容来源是书源引擎（WebView + 网络书源），但用户常有自购/自存的 TXT 小说，希望离线阅读。
- TXT 文件无结构化元数据，需要**章节标题正则识别**将全文切分为可导航的章节列表，否则只能按整文件播放。
- 解析后的章节需持久化（避免每次打开都重新解析大文件），并提供与书源书籍一致的 `ChapterItem[]` 接口，让阅读器/TTS 引擎无需区分来源。

### 1.3 关键约束

- **编码**：上游 `BookshelfView.pickLocalFile` 用 `TextDecoder.create('utf-8')` 解码，本模块接收的 `content` 已是 UTF-8 字符串，不处理编码转换（已知限制 L2）。
- **存储**：用 `fileIo` 写 JSON 文件到 `ctx.filesDir`，不用 `preferences`（避免大 JSON 触发错题 #6 类问题）。
- **单例**：全局唯一实例，`init(ctx)` 注入 `filesDir`，之后所有方法共享路径与内存缓存。
- **章节 URL 协议**：本地章节用 `local://{bookKey}/{chapterIndex}` 虚拟 URL，与书源章节的 `http(s)://` URL 区分。

---

## 2. 架构设计

### 2.1 组件关系

```
┌──────────────────────── ArkTS 层 ────────────────────────┐
│                                                           │
│  BookshelfView                                            │
│   ├─ pickLocalFile() ──读 TXT──▶ content: string          │
│   └─ LocalBookManager.importBook(bookName, content)       │
│                                                           │
│  LocalBookManager (singleton)                             │
│   ├─ filesDir: string                ← init(ctx) 注入     │
│   ├─ bookCache: Map<bookKey, LocalBookData>  ← 内存缓存   │
│   ├─ importBook(name, content) → ImportResult             │
│   │     ├─ parseChapters(content) ──委托──▶ TxtParser     │
│   │     └─ fileIo.writeSync(JSON)                         │
│   ├─ getChapterList(bookKey) → ChapterItem[]              │
│   ├─ getChapterContent(bookKey, idx) → string             │
│   ├─ hasBook(bookKey) → boolean                           │
│   └─ removeBook(bookKey)                                  │
│                                                           │
│  TxtParser (pure functions)                               │
│   ├─ findChapterHeadings(content) → number[]              │
│   ├─ splitByHeadings(content, indices) → ParsedChapter[]  │
│   ├─ splitByChunkSize(content, size) → ParsedChapter[]    │
│   └─ parseChapters(content) → ParsedChapter[]  ← 入口     │
│                                                           │
│  fileIo (CoreFileKit)                                     │
│   └─ ${filesDir}/local_${bookKey}.json                    │
│                                                           │
│  调用方:                                                   │
│   ├─ BookshelfView   — importBook（导入入口）              │
│   ├─ ReaderPage      — getChapterContent（翻页读取）       │
│   ├─ ChapterListPage — getChapterList（目录展示）          │
│   └─ BookshelfManager — hasBook / removeBook（书架联动）   │
└───────────────────────────────────────────────────────────┘
```

### 2.2 数据流：TXT 导入

```
BookshelfView.pickLocalFile()
        │
        ▼  content (UTF-8 string)
LocalBookManager.importBook(bookName, content)
        │
        ├─ 1. bookKey = `local_${bookName.replace(/\s+/g,'_')}`
        │
        ├─ 2. parseChapters(content)
        │      └─ TxtParser.parseChapters(content)
        │           ├─ findChapterHeadings → indices[]
        │           ├─ indices.length === 0 → splitByChunkSize(3000)
        │           └─ else → splitByHeadings + 引言序章
        │
        ├─ 3. data = { bookName, chapters }
        │
        ├─ 4. fileIo.openSync → writeSync(JSON.stringify(data)) → closeSync
        │
        └─ 5. return { bookKey, chapters: ChapterItem[] }
              （章节 URL = `local://${bookKey}/${idx}`）
```

### 2.3 两条调用路径

| 路径 | 入口 | 缓存命中 | 说明 |
|---|---|---|---|
| 导入 | `importBook` | 写入后不主动入缓存（下次读取时加载） | 解析 + 持久化，返回章节列表 |
| 读取 | `getChapterList` / `getChapterContent` | 内存缓存优先，未命中先驱逐其他书缓存（`clearOtherBooks`），再读文件并回填缓存 | 翻页/目录高频调用，缓存避免重复 IO；换书时旧书缓存即读即弃 |

### 2.4 与书源书籍的统一

`LocalBookManager` 输出的 `ChapterItem[]` 与 `BookSourceEngine.chapterList` 返回的结构一致（`{name, url}`），使 `ReaderPage` / `ChapterListPage` / TTS 引擎无需为本地书特殊分支——唯一差异是 `url` 的 scheme（`local://` vs `http(s)://`），由 `ChapterLoader` 在加载内容时分流到 `getChapterContent` 而非 `engine.chapterContent`。

---

## 3. 接口规格

### 3.1 数据结构

```ts
// TxtParser.ets
export interface ParsedChapter {
  name: string;
  content: string;
}

// LocalBookManager.ets（内部接口，未 export）
interface LocalBookData {
  bookName: string;
  chapters: ParsedChapter[];
}

interface ImportResult {
  bookKey: string;
  chapters: ChapterItem[];
}
```

> `ChapterItem` 复用自 `BookSourceEngine`：`{ name: string; url: string }`。

### 3.2 TxtParser（纯函数模块）

```ts
/** 在全文中查找所有章节标题的起始位置索引 */
export function findChapterHeadings(content: string): number[];

/** 按章节标题索引切分全文为章节列表 */
export function splitByHeadings(content: string, indices: number[]): ParsedChapter[];

/** 无章节标题时按固定字数切分 */
export function splitByChunkSize(content: string, chunkSize: number): ParsedChapter[];

/** 解析 TXT 全文为章节列表（入口函数） */
export function parseChapters(content: string): ParsedChapter[];
```

### 3.3 LocalBookManager（核心单例）

```ts
export class LocalBookManager {
  static getInstance(): LocalBookManager;

  /** 注入 filesDir（App 启动时调用） */
  init(ctx: common.UIAbilityContext): void;

  /** 导入 TXT：解析章节 + 持久化为 JSON 文件 */
  async importBook(bookName: string, content: string): Promise<ImportResult>;

  /** 读取章节列表（内存缓存优先） */
  getChapterList(bookKey: string): ChapterItem[];

  /** 读取单章正文内容 */
  getChapterContent(bookKey: string, chapterIndex: number): string;

  /** 判断本地书籍文件是否存在 */
  hasBook(bookKey: string): boolean;

  /** 删除本地书籍（清缓存 + 删文件） */
  removeBook(bookKey: string): void;
}
```

### 3.4 内部方法

```ts
private bookFilePath(bookKey: string): string;   // → `${filesDir}/local_${bookKey}.json`
private getBookData(bookKey: string): LocalBookData | null;  // 缓存优先读
private parseChapters(content: string): ParsedChapter[];     // 委托 TxtParser
```

### 3.5 调用方一览

| 调用方 | 使用的接口 | 用途 |
|---|---|---|
| `BookshelfView` | `getInstance` + `init` + `importBook` | TXT 导入入口 |
| `ReaderPage` / `ChapterLoader` | `getChapterContent` | 翻页读取本地章节 |
| `ChapterListPage` | `getChapterList` | 展示本地书目录 |
| `BookshelfManager` | `hasBook` / `removeBook` | 书架增删联动 |

---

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

## 8. 错题记录

> 引用 `docs/analysis/04-错题记录.md` 的错题本机制。本模块相关条目如下。

### 8.1 直接相关错题

| 错题 | 原则 | 在本模块的体现 |
|---|---|---|
| #5 `closeSync` 空 catch | 异常必须记录，不能静默吞 | `importBook` 的 `finally` 块对 `closeSync` 补全 try-catch + hilog.error（`closeSync failed: %s`） |
| #6 纯函数内使用 hilog | 纯函数不应有副作用 | `TxtParser` 全部函数无 hilog，解析失败返回空数组而非记日志 |
| #7 有回调时不估算 | 不预测执行时间 | `importBook` 是 async 但不设超时，直接等 `writeSync` 完成（同步 IO 本身快） |

### 8.2 间接相关教训

| 错题原则 | 在本模块的体现 |
|---|---|
| #2「改代码后不运行测试就声称完成」 | `TxtParser` 提取为纯函数，配套单测覆盖正则匹配 / 切分 / 兜底 |
| #6「大数据存 preferences」 | 本模块用 `fileIo` 写 JSON 文件，不用 `preferences`（与 `ContentCache` 同类决策） |

### 8.3 设计决策的防护

| 决策 | 防护措施 |
|---|---|
| 正则模块级声明 + `g` 标志 | `findChapterHeadings` 入口显式 `CHAPTER_HEADING_REGEX.lastIndex = 0`，防跨调用状态残留 |
| `第X卷` 要求空格分隔 | 防 `第一卷心菜` 误匹配（源码注释明确记录） |
| `finally` 关闭文件 | `closeSync` 失败不阻断已写入数据 |
| `bookKey` 前缀 `local_` | 与书源 `bookKey` 命名空间隔离 |
| 纯函数提取 | `TxtParser` 无状态依赖，可独立单测正则边界 |

### 8.4 正则防误匹配边界测试

| 测试项 | 输入 | 期望 | 说明 |
|---|---|---|---|
| `第一封信` | `第一封信\n内容` | 不匹配为章节 | `封` 非量词 |
| `第一卷心菜` | `第一卷心菜` | 不匹配 | `第X卷` 要求空格 |
| `卷心菜` | `卷心菜` | 不匹配 | `心` 非数字 |
| `第一章` | `第一章 风起\n内容` | 匹配，name=`第一章 风起` | 标准格式 |
| `Chapter 1` | `Chapter 1\ncontent` | 匹配，大小写不敏感 | 英文标题 |
| `序章` | `序章\n内容` | 匹配 | 独立序章 |
| 无标题纯文本 | 5000 字无标题 | 切分为 2 章（各 3000/2000 字） | 兜底 |

---

## 9. 业界参考

### 9.1 Legado（开源阅读）TXT 解析

- 仓库：gedoor/legado（Android Kotlin）
- Legado 的 `LocalBook` 模块同样用正则识别章节标题，支持 `第X章/节/回/卷`、`序章/楔子`、`Chapter X` 等格式。
- 本项目的正则分支设计与 Legado 的 `ChapterRule` 正则集高度一致，但用单条组合正则替代 Legado 的多规则配置——简化实现，牺牲用户自定义规则的能力。

### 9.2 章节标题正则模式

| 模式 | 本实现 | Legado | 通用做法 |
|---|---|---|---|
| 中文数字 | `[一二三四五六七八九十百千零\d]+` | 同 | 支持汉字 + 阿拉伯数字 |
| 量词集 | `[章节回]` / `卷` 独立分支 | 可配置 | 章节回卷是中文小说标准量词 |
| 卷后分隔符 | **强制 `\s+`** | 可配置 | 本实现为防误匹配的保守设计 |
| 英文 | `Chapter\s+\d+` | `Chapter\s+\d+` | 大小写不敏感 |
| 兜底 | 3000 字切分 | 按字数 / 段落 | 字数切分是常见兜底 |

### 9.3 对比其他阅读器的本地书处理

| 特性 | 本实现 | Legado | 起点/微信读书 |
|---|---|---|---|
| 支持格式 | 仅 TXT | TXT / EPUB / Epub | EPUB / TXT / PDF |
| 编码检测 | 仅 UTF-8 | 自动检测（GBK/GB2312/UTF-8） | 自动检测 |
| 章节规则 | 硬编码正则 | 用户可配置 | 内置 + 不可配置 |
| 持久化 | JSON 文件 | SQLite + 文件 | 应用私有存储 |

### 9.4 单例 + 纯函数拆分模式

本模块沿用项目内 `BookSourceEngine` + `BridgeProtocol` 的拆分范式：

- **有状态单例**（`LocalBookManager`）：管理文件 IO、缓存、生命周期。
- **无状态纯函数**（`TxtParser`）：核心算法（正则匹配 + 切分），可独立单测。

这种拆分使章节解析逻辑可在不启动 App、不注入 `filesDir` 的情况下单测，与 `BridgeProtocol` 的测试策略一致（见 `docs/design/12-书源引擎.md` §4.6）。

### 9.5 虚拟 URL 协议

`local://{bookKey}/{idx}` 是虚拟 URL scheme，与 Legado 的 `local://` 协议、Android `content://` 协议思路一致——用 URL 作为统一资源标识，调用方无需关心底层存储。本项目的 `ChapterLoader` 据此分流本地/书源加载路径。

---

## 10. 变更记录

| 日期 | 版本 | 变更 | 关联 |
|---|---|---|---|
| 2026-08-05 | v1.0 | 初版：从 `LocalBookManager.ets`（131 行）+ `TxtParser.ets`（84 行）提取接口签名与实现逻辑，按 10 节结构编写 | 本文档 |

### 10.1 演进历史（代码层面）

| 阶段 | 变更 |
|---|---|
| 初始 | `LocalBookManager` 内联章节解析正则与切分逻辑 |
| 重构 | 提取 `TxtParser.ets` 为纯函数模块，支持独立单测（正则边界 / 切分 / 兜底） |
| 加固 | `importBook` 补全 `closeSync` try-catch（错题 #5 举一反三）；正则防误匹配（`第X卷` 强制空格、量词集限定） |
| 增强 | 引言序章处理（首标题前 > 20 字内容作为序章）；无标题兜底切分（3000 字） |

---

> **维护规则**：修改 `LocalBookManager.ets` 或 `TxtParser.ets` 时，必须同步更新本文档第 3 节（接口签名）与第 5 节（状态字段）。新增章节标题正则分支时，更新第 4.1 节与第 8.4 节边界测试。
