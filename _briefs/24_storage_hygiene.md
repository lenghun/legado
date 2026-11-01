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

## 6. P2 收尾（v2.3.14）

审计报告里列的 5 条遗留，本轮关掉 3 条、2 条给结论与触发条件：

| 项 | 处置 | 说明 |
|---|---|---|
| 保活音 110.25Hz vs 注释 40Hz | ✅ 已修 | `keepaliveHalfPeriod(sampleRate, hz)` 按采样率反推半周期（44100/40/2 = 551 样本），注释与参数终于一致 |
| 字号变更后页边界错位（B8） | ✅ 已修 | `commitFontSize` 后若正在朗读：清预读队列 + 按新页 `speakChapter()` 重读当前页，避免拿旧版式 chunks 去消费新版式预读 |
| 长时任务"暂停不取消" | ✅ 已修（兜底） | 暂停开始计时，超 10 分钟且仍无人听 → `stopBackground` 释放 AUDIO_PLAYBACK 配额；再播放时重新申请。`docs/design/15 §6.5` 的权衡保留（不频繁 start/stop），只加超时兜底 |
| WebView 常驻（~70MB 内存大头） | ⏸ 不改代码，给方案 | 见下 |
| 书架/进度迁 RDB | ⏸ 不迁移，给结论 | 见下 |

### 6.1 WebView 为什么没动

现状：MainPage 里 1px 的 `Web({src: bridge.html})` 随页面常驻，render 进程 56MB + arkweb 13MB 在应用生命周期内不释放。

按需创建/空闲释放能省约 70MB，但它是**核心链路**（搜索、章节列表、正文全部依赖 bridge 的 JS 执行），改动需要同时处理：
1. 卸载时把 `BookSourceEngine.ready` 置 false 并重建 `readyPromise`（当前 promise 只结算一次，重挂后仍会用旧 controller）；
2. 请求侧要有"等 controller 就绪"的排队门（现有 `pendingRequests` 只管回调，不保证 controller 有效）；
3. 正在跑任务时严禁卸载（in-flight 计数 + 超时兜底）；
4. 重挂后 bridge 会重新发 ready 信号，时序要与首启一致。

结论：**必须先真机联调再上线，不做盲改**。预期收益 70MB、风险面是"搜索/翻页全挂"，性价比要等你实际使用频次来定。

### 6.2 为什么不做 RDB

原判断"进度更新=全量重写书架 JSON"是问题；但书架源映射裁剪到 4 源后，单本条目从 61KB 降到约 2KB。按 20 本书估算整份书架 JSON 约 40KB，每次翻页序列化 40KB 已可接受。
触发再迁的条件（任一命中）：书架 > 50 本、单次序列化 > 200KB、或需要按作者/标签做检索排序。

### 6.3 验证

| 关卡 | 结果 |
|---|---|
| Node UT | 585 → **591 全绿**（+6：半周期反推 3 条、空闲释放阈值 2 条、常量 1 条） |
| 构建 | BUILD SUCCESS 1242.9KB |
| 真机 | 装机后待验：保活音不再有 110Hz 成分、改字号不重复/漏段、暂停 10 分钟后长时任务释放 |
