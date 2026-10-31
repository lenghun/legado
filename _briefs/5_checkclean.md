# 5_checkclean: 检测清除重构（用户拍板 2026-10-24）

## 用户拍板（原话，最高优先级）
- 超时源直接清除销毁，不用确认直接删除
- 一边检查一边删除（不要等全部检测完再统一删）
- 保持 20 并发线程，相互不干扰
- 每个线程独立：检查完一个源，无效（含超时）立即删除该源，继续下一个

## 改动要求
文件：entry/src/main/ets/common/BookSourceManager.ets、entry/src/main/ets/pages/SourceView.ets、SourceActions.ets（如涉及）

0. 【2026-10-24拍板追加】超时从实际执行起算+并发20（防排队误杀，检测清除全删事故根因）：
   - BookSourceEngine.execute 的30s兜底超时改到 webview 脚本内部实现：bridge.html 的 _executeLegadoSource/_executeSource 外包一层 setTimeout（排队未执行不计时，脚本真正开始跑才启动超时）→ 天然"实际执行起算"
   - app侧各处 Promise.race 的 setTimeout 超时全部删除（排队等待不再计入超时）
   - CHECK_CONCURRENCY 50→20；下方所有"50并发"字样按20理解
1. 重构 checkAllSourcesWithPool / doCheckClean：
   - 每个 worker 检测完一个源：available=false（含 5s 超时）→ **立即在 worker 内调用 removeSource(url)**（removeSource 内部已有 save 落盘），然后继续取下一个
   - 删除 doCheckClean 里"检测完成后再 filter+批量 removeSource"的旧逻辑（保留最终弹窗统计：检测 N 个、清除 M 个、可用 K 个）
   - onProgress 改为报"已检测 x / 已删除 y / 总 z"
2. 导入书源完成后（SourceActions.doNetworkImport 的 checkAllSources().then 里）改为同样逻辑：检测+即时删除，弹窗报"已导入 N 个，自动清除无效 M 个，剩余 K 个"——修掉"导入后要点两次清除"的 bug
3. 移除 SourceView.doCheckClean 的"清除前确认"（用户明确不要确认弹窗），只在完成后弹结果统计
4. 注意：removeSource 遍历安全——worker 内按 url 删，不要在遍历 sources 数组时边遍历边删（删除基于 url 精确匹配，天然安全）
5. available 默认值保持 true（SourceParser 不动）

## 验收自检（完成后自查）
- grep 确认 doCheckClean 不再有"then 里批量 filter+removeSource"
- grep 确认 worker 内有 removeSource 调用
- grep 确认 CHECK_CONCURRENCY 仍为 50
- 逻辑：单个源挂死只影响自己那一路（有 5s race 兜底），不阻塞其他 49 路
