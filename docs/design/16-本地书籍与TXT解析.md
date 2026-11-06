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

## 实现与状态

见 [`40-TXT解析实现`](40-TXT解析实现.md)：实现思路、状态管理、错误处理、已知限制。
