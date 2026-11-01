# 24_storage_hygiene: 内存与存储卫生（v2.3.13, 2026-11-02）

> 触发问题："这种小软件为什么这么占内存？该存文件和数据库的是不是都合理存了？"
> 方法：真机实测（nova 15）+ 冷启动/长跑对照 + 把 preferences 文件拉下来解析。

## 1. 内存实测结论（先回答"为什么大"）

| 进程 | 场景 | VmRSS | Pss | Swap |
|---|---|---|---|---|
| 主进程 | 冷启动空闲 | 242 MB | 110 MB | 61 MB |
| 主进程 | 运行 7.5 h | 278 MB | 129 MB | 61 MB |
| WebView render | 冷启动 | 66 MB | ~56 MB | 20 MB |

主进程 Pss 分项（冷启动）：`.so` 47 MB / `native heap` 31 MB（alloc 59 MB）/ `arkweb-pa` 13 MB / **`ark ts heap` 8.1 MB** / GL 4.8 MB / ttf 3 MB。

- **ArkTS 堆只有 8 MB → 业务数据没有堆在内存里，这一项是健康的**；7.5 小时只涨 19 MB（JS +0.9 MB），无泄漏特征。
- 常驻大头是**内嵌 Chromium WebView**（render 56 MB + arkweb 13 MB + 相关 native/so，约 70~100 MB）与**平台运行时库映射**（.so 47 MB）。
- 对照：同机纯 ArkTS 桌面 Pss 496 MB（自身业务更大）、系统 TTS 服务 164 MB → "小应用大内存"是嵌入 WebView 应用的常态，不是语言框架问题。
- 根治只有两条路：WebView 按需创建/空闲释放（省 ~70 MB），或书源引擎不用 WebView（重写为 ArkTS HTTP+解析）。均属 P2。

## 2. 落盘审计：哪些合理、哪些不合理

合理（大 JSON 都在 files，preferences 只放小配置）：

| 数据 | 位置 | 体积 |
|---|---|---|
| 书源 `sources.json` | files | 706 KB |
| 章节缓存 `cache_chapters.json`（上限 30 章） | files | 204 KB |
| 目录缓存 `cache_tocs.json`（上限 10 本） | files | 99 KB |
| 换源任务 `switch_task_*.json` | files | 61 KB |
| `tts_speed` / `reader_font_size` | preferences | 9 B |

不合理的三条（本轮修复）：

1. **preferences 357 KB 历史死键**：`search_cache_*`（215 KB）、`switch_source_cache_*`（142 KB）、`search_cache_index`。v2.3.0 换源重构后代码零引用，但每次 `put/flush` 都整文件重写 → 磁盘浪费 + 写放大 54%。
2. **书架单本 59 KB**：`bookUrls` 记录了 94 个源 → URL 的映射（58,966 字符/本）。而 `updatePositionAndPage` 每次翻页都 `JSON.stringify(整本书架)` + `prefs.flush`。
3. **日志无上限**：`app_1001.log` 6.7 MB、`app_1031.log` 5.0 MB，3 天 11.8 MB；只按"文件个数 ≤3"清，没有单文件上限/滚动。

## 3. 改动（v2.3.13）

| 改动 | 位置 | 要点 |
|---|---|---|
| prefs 死键一次性清理 | `common/Storage.ets`（新增 `purgeLegacyKeys`）+ `pages/MainPage.ets` 启动调用 | 只删登记过的遗留键（前缀/精确），不碰未知键；不 await，失败不影响启动 |
| 书架源映射裁剪 | `common/BookshelfManager.ets` | `MAX_SOURCES_PER_BOOK = 4`（活跃源 + 最近 3 个）；`addBook` 后裁剪，`load()` 对存量数据一次性瘦身并回写 |
| 日志单文件上限 + 滚动 | `common/FileLogger.ets` | 8 MB 上限，`app.log` → `.1` → `.2`；`cleanOldLogs` 连滚动文件一起删，避免孤儿 |
| 判定逻辑纯函数化 | 新增 `common/MaintenanceFlow.ets` | `isLegacyPrefKey`/`pickLegacyPrefKeys`/`keepBookSourceKeys`/`shouldRotateLog`，node 可直测 |

## 4. 验证

| 关卡 | 结果 |
|---|---|
| Node UT | 573 → **585 全绿**（新增 12 条 maintflow） |
| 构建 | BUILD SUCCESS（1238.2 KB） |
| 真机 | 装 v2.3.13 后检查 preferences 体积应从 660 KB 降到约 62 KB、书架条目从 61 KB 降到 KB 级 |

## 5. 遗留

- **WebView 生命周期**（P2）：目前 1px WebView 随 MainPage 常驻，render 进程 56 MB 不会释放；按需创建可省 ~70 MB，但首次搜索有 1~2s 延迟，需实测取舍。
- **数据库**：当前无 RDB，书架/进度靠 preferences JSON 全量重写。书架规模上来后建议迁 RDB（一行一本、进度 UPDATE 单行）。
- **native heap 59 MB 基线**：7.5h 只涨 4 MB，暂无泄漏证据；后续版本可继续用 `hidumper --mem <pid>` 对比跟踪。
