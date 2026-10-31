# 6_searchflow: 搜书流程精简（用户拍板 2026-10-24）

## 用户拍板（原话，最高优先级）
1. 删"关键词缓存秒开"（先铺旧结果）——每次搜索全新搜
2. 删"本地书架匹配先行显示"——搜索结果不混书架书
3. 界面刷新节流 100ms → 500ms
4. 删聚合管线（归一作者/按书名分组/组内按作者细分/空作者并入）——只保留"书名+作者"生成键去重合并（sourceCount 累加）
5. 排序只留两级：匹配度（EQUAL/CONTAINS，书名与关键词）→ 源数降序
6. 删后台章节探测（probeWorker 整块）——搜书只要书名+作者+源数，不要章节数/末章
7. 换源面板是另一套界面和逻辑，本次不动
8. 点搜索结果：现状保持——只有选书了才打开详情，默认用第一个可用书源打开，不对用户自己换源

## 改动清单

### A0. 【2026-10-24拍板追加】超时从实际执行起算+并发20
- 同5号简报A0：webview脚本内部setTimeout超时（排队不计时），app侧race超时删除
- SEARCH_CONCURRENCY 50→20（grep确认改动处）
### A. entry/src/main/ets/pages/BookshelfActions.ets（doSearch 重构）
- 【用户拍板】搜索结果逐条校验：name非空 且 author非空，author空=异常数据与请求失败同处理——丢弃该条不进bookMap不进统计
- 删 SEARCH_CACHE_KEY_PREFIX 缓存读写（writeSearchCache 及读取段）
- 删 localMatch/baseLocal/mergeLocalInto——结果只来自网络搜索 bookMap
- scheduleRefresh 节流 100→500（const SEARCH_REFRESH_MS = 500）
- 删探测段：probeTargets/probeWorker/probeWorkers/probeOne 调用链（probeOne 函数若他处不用一并删，先 grep 确认调用面）
- 完成段：setResults(排序后 bookMap 值数组) + 进度文案 + setSearching(false)，无探测启动
- 【用户拍板】结果上限：排序后最多取前 100 条（slice(0,100)），超出丢弃；进度文案可提示"已合并 N 条，显示前 100"（N>100时）
- SearchResult 产出仍含 chapterCount=-1/isLocal=false 字段（接口不动，避免涟漪）

### B. entry/src/main/ets/common/SearchSort.ets（精简）
- 删 aggregateResults/mergeSameBook/normalizeName/cleanNameOf 聚合链
- 删 normalizeAuthor 的多段归一复杂逻辑调用面（makeSearchKey 若依赖 normalizeAuthor，键规则保留"trim+小写"即可，作者不再做多段清洗——键=书名trim+作者trim，小写）
- sortResults 改两级：getMatchType 升序（EQUAL=0 > TAGS/CONTAINS/OTHER）→ sourceCount 降序
- logDiag 保留（[sort]/[sort.top] 诊断行仍在，方便日志排查）
- 保留 makeSearchKey 导出（BookshelfNavHelper/bookshelf 侧仍在用，签名与语义不变）
- 注意：sortSourceOptions（换源侧排序）在 SwitchSourceManager.ets，不动

### C. entry/src/main/ets/pages/components/SearchResultsList.ets（UI 精简+加固）
- 右列删章节数/末章/探测状态分支——只显示 `${sourceCount}源`
- 本地结果分组段删（localResults/remoteResults 合一，splitResults 删）
- 右列 Column 加 .constraintSize({ maxWidth: '40%' })
- 书名/作者 Text 补 .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
- ForEach 键仍用 `${item.name}_${item.author}`
- '已在书架'标记逻辑保留（isInShelf 不动）

### D. 不动清单
- SwitchSourceManager.ets（换源全套不动）
- BookshelfNavHelper.openSearchResult（点结果开书逻辑不动——已确认现状即"第一个可用源打开"）
- BookshelfManager / ContentCache（正文缓存不动）
- UT：tests 里 SearchSort 相关用例按新两级排序更新，node 跑通

## 验收自检（完成后逐条 grep）
1. grep BookshelfActions.ets 无 SEARCH_CACHE_KEY_PREFIX / probeWorker / mergeLocalInto / localMatch
2. grep SEARCH_REFRESH_MS = 500
3. grep SearchSort.ets 无 aggregateResults
4. grep SearchResultsList.ets 有 constraintSize maxWidth '40%'，无 chapterCount 渲染
5. node tests 全过
6. 版本号 app.json5 +0.01（当前 2.3.0 → 2.3.1），SettingsView 版本显示同步
