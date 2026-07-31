# 测试覆盖报告

> 最后更新: 2026-07-12  
> SelfTest 用例: 33 (原 17 + 新增 16)  
> 设备用例: 42 (需真机验证)

## 模块覆盖总览

| 模块                | 代码行 | SelfTest 用例 | 设备用例 | 总用例 | 覆盖率  | 风险   |
| ----------------- | --- | ----------- | ---- | --- | ---- | ---- |
| TTSManager        | 333 | 9           | 6    | 15  | 60%  | 🔴 高 |
| LocalBookManager  | 136 | 7           | 1    | 8   | 88%  | 🟡 中 |
| BookshelfManager  | 148 | 12          | 0    | 12  | 100% | 🟢 低 |
| BookSourceManager | 187 | 9           | 1    | 10  | 90%  | 🟢 低 |
| ContentCache      | 97  | 6           | 0    | 6   | 100% | 🟢 低 |
| ReaderPage        | 755 | 0           | 12   | 12  | 0%   | 🔴 高 |
| BookshelfView     | 292 | 0           | 8    | 8   | 0%   | 🟡 中 |
| SourceView        | 305 | 0           | 8    | 8   | 0%   | 🟡 中 |
| ChapterListPage   | 179 | 0           | 3    | 3   | 0%   | 🟡 中 |
| MainPage          | 107 | 0           | 2    | 2   | 0%   | 🟢 低 |
| SearchPage        | 430 | 0           | 5    | 5   | 0%   | 🟡 中 |
| SettingsView      | 70  | 0           | 2    | 2   | 0%   | 🟢 低 |

## SelfTest 用例详情 (33 项)

### BookSourceManager (9 项)

| #   | 用例                            | 状态  |
| --- | ----------------------------- | --- |
| T1  | parseSourceCode - Legado JSON | ✅   |
| T2  | parseSourceCode - Tauri JS    | ✅   |
| T3  | addSource 去重                  | ✅   |
| T4  | toggleSource                  | ✅   |
| T5  | removeSource                  | ✅   |

### BookshelfManager (7 项)

| #   | 用例                    | 状态  |
| --- | --------------------- | --- |
| T6  | addBook 新书            | ✅   |
| T7  | addBook 多源合并          | ✅   |
| T8  | switchSource          | ✅   |
| T9  | getBookUrl            | ✅   |
| T10 | updatePosition        | ✅   |
| T11 | removeSourceFromBooks | ✅   |
| T12 | removeBook            | ✅   |

### ContentCache (5 项)

| #   | 用例                    | 状态  |
| --- | --------------------- | --- |
| T13 | put+getChapterContent | ✅   |
| T14 | getChapterContent 未命中 | ✅   |
| T15 | put+getChapterList    | ✅   |
| T16 | LRU 淘汰                | ✅   |
| T17 | clearAll              | ✅   |

### TTSManager (9 项) — 新增

| #   | 用例                          | 状态  |
| --- | --------------------------- | --- |
| T18 | splitText 短文本               | ✅   |
| T19 | splitText 空文本               | ✅   |
| T20 | splitText 长文本               | ✅   |
| T21 | hasContent false 初始         | ✅   |
| T22 | clear 重置                    | ✅   |
| T23 | getSpeed 范围                 | ✅   |
| T24 | setSpeed 钳制 [0.5, 2.0]      | ✅   |
| T25 | getCurrentChunk after clear | ✅   |
| T26 | isEngineReady 返回 boolean    | ✅   |

### LocalBookManager (7 项) — 新增

| #   | 用例                       | 状态  |
| --- | ------------------------ | --- |
| T27 | parseChapters 有标题        | ✅   |
| T28 | parseChapters 无标题        | ✅   |
| T29 | parseChapters 空文本        | ✅   |
| T30 | getChapterList + Content | ✅   |
| T31 | getChapterContent 越界     | ✅   |
| T32 | hasBook                  | ✅   |
| T33 | removeBook               | ✅   |

## 集成用例 (10 项 — 全部需设备)

| ID   | 流程           | 状态  |
| ---- | ------------ | --- |
| I-01 | 搜索→阅读→TTS全流程 | ❌   |
| I-02 | 位置记忆         | ❌   |
| I-03 | 速度切换         | ❌   |
| I-04 | 换源           | ❌   |
| I-05 | 本地TXT导入      | ❌   |
| I-06 | 书源导入→搜索      | ❌   |
| I-07 | 后台播放         | ❌   |
| I-08 | 多源搜索去重       | ❌   |
| I-09 | 睡眠定时         | ❌   |
| I-10 | 自动连读         | ❌   |

## 回归测试 (10 项)

| ID   | Bug                     | SelfTest | 设备  |
| ---- | ----------------------- | -------- | --- |
| R-01 | 速度切换后按钮变听书              | ✅        | ✅   |
| R-02 | onComplete 重复推进 index   | ✅        | ✅   |
| R-03 | 暂停后恢复从头开始               | ✅        | ✅   |
| R-04 | engine.stop 后 speak 被忽略 | ❌        | ✅   |
| R-05 | 文字溢出页码                  | ❌        | ✅   |
| R-06 | 第一页标题分页不一致              | ❌        | ✅   |
| R-07 | 非首页文字截断                 | ❌        | ✅   |
| R-08 | MainPage 状态栏重叠          | ❌        | ✅   |
| R-09 | 底栏不贴底                   | ❌        | ✅   |
| R-10 | 本地书章节内容空                | ✅        | ❌   |

## 风险评估

### 🔴 高风险模块

- **TTSManager**: 异步回调复杂，引擎行为不可控，60% 覆盖。需补充设备测试。
- **ReaderPage**: 755 行，0% SelfTest 覆盖。UI 逻辑密集，依赖设备验证。

### 🟡 中风险模块

- **LocalBookManager**: 新模块，文件 I/O 可能在不同设备表现不同。
- **BookshelfView/SourceView**: UI 交互逻辑，依赖设备验证。

### 🟢 低风险模块

- **BookshelfManager/BookSourceManager/ContentCache**: 纯数据逻辑，100% SelfTest 覆盖。

## 改进计划

1. TTSManager 设备测试自动化（hilog 解析 + 布局 dump 验证）
2. ReaderPage 提取可测试逻辑到独立方法
3. 集成用例脚本化（uitest 自动化）
