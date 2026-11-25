# Context：read-listen（开源听书）

> **读者**：任何要改这个仓库的 Agent。**改受管目录前 MUST 读完本文件。**
> **最后核验**：2026-11-07 ｜ 本文件 ≤200 行，是人读层的地基，不是模块手册。

## 1. 受管目录

修改下列路径前必须已阅读本文件（门禁会拦）：

- `entry/src/main/ets/`（全部 .ets）
- `tests/node/`、`entry/src/ohosTest/`
- `scripts/`（门禁脚本）

## 2. 五条铁律（每条都有机器守护）

| # | 约束 | 守护 |
|---|---|---|
| R1 | **不执行任意脚本**：`@js:`/`<js>` 只走 `JsExprFlow` 受限求值（无 eval/网络/文件/反射），不支持即空串（ADR-005） | UT `js_rules_whitelisted_subset_only` |
| R2 | **UI 不直连引擎**：pages 经 `CacheService` / `SearchService` / `ReaderPageControls` 访问缓存与引擎，不 import 实现 | depcruise `pages-not-import-engines`（INV-01，无豁免） |
| R3 | **TTS 停走统一入口**：所有「停 +（可选）读」走 `requestStopThen`，禁止裸调 `engine.stop()` 后直接 speak | UT `ttsmanager.ets` + code review |
| R4 | **内存告警要处置**：CRITICAL/rss>80% 必须走 `MemorySlimmer.slimMemory()`，不能只写日志 | UT `cachetrim.ets` |
| R5 | **文档只写现状**：不写“曾经/考虑过/权衡后”，废弃实现直接删段 | `conventions.md` §4 + `claim-audit.py` |

## 3. 改代码前的三件事

1. 读本文件 + `architecture/constraints.md`（ArkTS 严格模式/颜色/持久化等细则）
2. 用代码图谱取线索：`bash scripts/graph.sh status` 确认索引没落后 HEAD，再 `query` / `context` / `impact`；
   **`impact` 返回 0 或 UNKNOWN 时必须 grep 复核**（它对 `pages/` 与 Manager 的 `this.xxx()` 解析不出，命中率约 1/3，见 ADR-003）
3. 明确改动属于哪条链路：搜索/阅读/TTS/后台/书源引擎（见 `architecture/overview.md`）

## 4. 提交前必须全绿

```bash
bash scripts/ci.sh                           # 全量门禁（pre-commit 按改动域裁剪的并集）
```

单跑某道：`node tests/node/run.mjs` / `bash scripts/consistency-check.sh` / `python scripts/lint-check.py` /
`python scripts/doc-blackbox-check.py` / `python scripts/arkui-audit.py` / `bash scripts/slop-scan.sh` /
`npx depcruise "entry/src/main/ets/**/*.ets" --config .dependency-cruiser.cjs`。

三道门（提交前 8 道 / 推送前 / CI）的权威清单见 `workflow/11-质量门禁.md`；**不要用 --no-verify 绕过**。

## 5. 文档分工（哪类信息去哪里找）

| 想知道 | 去哪 |
|---|---|
| 系统是什么、边界在哪 | `docs/README.md` → `architecture/overview.md` |
| 外部依赖（TTS/AVSession/内存/编码）的行为与坑 | `architecture/blackbox-capabilities.md` |
| 代码怎么实现、谁调用谁、改这里影响谁 | **代码图谱**：`bash scripts/graph.sh query/context/impact`（线索，不参与门禁；不可靠场景见 ADR-003） |
| 为什么这么设计（已拍板的决策） | `docs/adr/` |
| 验收口径 | `usecases/` + 测试代码 |
| 不能违反的规则 | 本文件 §2 + `architecture/constraints.md` |

## 6. 已知风险点（改之前先想清楚）

- **TTS 最脆**：三态机 + 停稳 300ms + 哑死 4s + 推进看门狗 5s，任何一处异步时序改动都要跑 `ttsmanager.test.mjs`
- **退后台不重建引擎**（ADR-004）：只有 `BG_PROACTIVE_REBUILD=true` 才走老的“销毁重建+重读”路径
- **换源/搜书全或无**：严格书名+作者匹配；未命中要标记而不是删行（用户会以为“源丢了”）
- **换源按主机分桶**：同主机源串行、异主机并行（82 源压在 48 主机，77dushu 一家 9 个，并发会被限流回空）
- **书架关联源**：上限 50，`load()` 不做裁剪（曾经裁到 4，用户数据被静默抹掉）
- **规则引擎**：无效选择器必须取不到，不能瞎匹配（`isSupportedSelector`）
