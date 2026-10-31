# 7_switchsource: 换源流程精简（用户拍板 2026-10-24）

## 用户拍板（原话汇总，最高优先级）
1. 换源面板缓存去除（loadCachedOptions/saveCachedOptions 整套删）——每次打开现构建
2. 阶段1搜索：20并发、单源10秒超时【拍板追加：超时从webview实际执行起算，同5号简报A0】
3. 命中判定：书名【和】作者都必须严格一致（trim全等）。结果条目无作者=异常数据，与请求失败同处理——丢弃/移除，不进统计
4. 阶段2探测：20并发、10秒超时（实际执行起算，同上），探测章节数+末章名
5. 全或无：搜索命中 AND 探测成功（章节数+末章都有数据）→ 才显示进可选列表；任一步失败/超时/不匹配 → 移除，面板不显示该源。无"搜索超时/未找到"保留态，白名单制废除
6. 点源切换：直接切换不检验——保存该源为当前源，后续初始化与默认打开书流程完全一致。例外：该源无bookUrl时（还没刷新完/未命中）现场搜一次只为拿bookUrl（不做书名作者校验），拿不到提示"未找到"不切换
7. 设计理念：简洁可靠
8. 排序保留现有三级分组（当前源置顶→已关联章节数降序→未关联沉底）；但现在未关联源在刷新完成前不显示，刷新后未关联=已通过三重过滤的可选源，排序逻辑需适配（见改动2）

## 改动清单

### A. entry/src/main/ets/common/SwitchSourceManager.ets（核心重构）
1. 删 loadCachedOptions/saveCachedOptions/CachedSourceEntry/CACHE_KEY_PREFIX
2. buildOptions 保留但简化：当前源+书架已关联源+全部其余启用源（status统一为刷新中，UI在刷新完成前只显示当前源和已关联源——具体见C）
3. refreshAllSources 重构：
   - REFRESH_CONCURRENCY 8→50，PROBE_CONCURRENCY 8→50（与搜书 BookshelfActions 同参数）
   - judgeRefreshSearch 改为：条目必须 name严格相等 AND author严格相等（trim全等）；items空或全部不匹配→miss；【新增】结果条目author空=异常，按miss处理
   - 三值判定改二值：hit→阶段2；其余（超时/异常/空结果/不匹配/author空）→ onMiss 移除（onTimeout 回调删除）
   - 阶段2：探测成功（chapterCount>=0 且 lastChapter非空）→ onUpdate(面板行显示章节数+末章, 进入可选列表)；【拍板澄清2026-10-24】探测成功不自动关联书架（不调addBook）——只是展示；探测失败/超时→ onMiss 移除（不再"未找到"保留）
   - 移除=isCurrent外从面板options里删（removeSourceOption 保留，isCurrent 永不移除）
4. selectSource 重构：
   - isAssociated → 直接 onSwitch（现状保留）
   - 未关联：【拍板澄清】点击=关联+切换一气呵成且无任何额外动作——此刻才 addBook 关联；该源有刷新命中的 bookUrl → 直接 addBook+onSwitch；无 bookUrl → 现场搜一次仅取bookUrl（拿到即 addBook+onSwitch，不校验书名作者；拿不到提示"未找到"不切换）
   - 删掉现场搜+严格匹配+800ms延迟的旧逻辑
5. 删 onTimeout 回调链与'搜索超时'状态字符串；'未找到'仅保留在切换无bookUrl场景
6. FileLogger 诊断行保留（[refresh.search]/[refresh.probe]/[removeSource]）

### B. entry/src/main/ets/common/SearchSort.ets —— 无改动（换源排序 sortSourceOptionsFlocked 在 SwitchSourceManager.ets 本文件内）

### C. entry/src/main/ets/pages/components/SwitchSourcePanel.ets（UI 适配）
- 删"搜索中..."占位行渲染：刷新未完成的源不显示（面板初始只显示当前源+书架已关联源；刷新过程中命中的源探测完成后逐个出现）
- 状态列仅剩：当前源高亮 / 已关联源（章节数+末章）/ 切换中临时态
- isNoticeChapter 末章公告过滤保留

### D. 不动清单
- 搜书侧（BookshelfActions/SearchSort）——另一份简报处理
- BookshelfManager.addBook/getBookUrl（关联存储结构不变）
- BookSourceEngine（webview bridge不动）
- UT：tests 里 SwitchSource 相关用例（judgeRefreshSearch三值→二值、并发50、author空=miss、探测失败=miss）全部按新逻辑重写，node 跑通

## 验收自检（逐条 grep）
1. grep SwitchSourceManager.ets 无 loadCachedOptions / saveCachedOptions / CACHE_KEY_PREFIX / onTimeout / REFRESH_CONCURRENCY = 8
2. grep REFRESH_CONCURRENCY = 20 与 PROBE_CONCURRENCY = 20
3. grep judgeRefreshSearch 内含 author 严格相等与 author 空=miss
4. grep SwitchSourcePanel.ets 无 '搜索中...'
5. node tests 全过
6. 版本号+0.01 由汇总脚本统一处理（2.3.0→2.3.1）
