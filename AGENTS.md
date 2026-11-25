# AGENTS.md — 开源听书（read-listen）

> **本文件是每次会话自动注入的规则层**：只放「永远要在上下文里」的东西（≤120 行）。
> 更细的规则在 `docs/context.md`（改代码前必读）与 `docs/architecture/constraints.md`。

## 1. 项目事实（不写数字，现取）

- HarmonyOS NEXT 小说听书 App：导入 Legado 书源 → 搜索开书 → TTS 听书（后台/锁屏可播）→ 本地 TXT
- Bundle：`com.opensource.audiobook`｜ArkTS 严格模式｜根目录即 DevEco 工程
- 版本号：`grep -E "versionName|versionCode" AppScope/app.json5`｜HEAD：`git rev-parse --short HEAD`
- node UT：`node tests/node/run.mjs` 末行｜设备 UT：`grep -c "^\s*it(" entry/src/ohosTest/ets/test/Ability.test.ets`

## 2. 五条铁律（违反即不合格）

| # | 铁律 | 守护 |
|---|---|---|
| R1 | **不执行任意脚本**：`@js:`/`<js>` 只走 `JsExprFlow` 白名单子集（无 eval/网络/文件/反射），`java.*` 只允许白名单内置，不支持即空返回（ADR-005） | UT `js_rules_whitelisted_subset_only` |
| R2 | **UI 不直连引擎**，只经中间层（缓存 `CacheService`、搜索 `SearchService`、阅读 `ReaderPageControls`） | depcruise INV-01（无 `pathNot` 豁免，2026-11-25 收敛为 0） |
| R3 | **TTS 停走统一入口** `requestStopThen`，禁止裸 stop 后直接 speak | UT `ttsmanager.ets` + code review（无静态检查） |
| R4 | **内存告警必须处置**（CRITICAL/rss>80% → `MemorySlimmer.slimMemory()`） | UT `cachetrim.ets` |
| R5 | **文档只写现状**，不写过程推演；废弃实现直接删段 | `claim-audit.py` + `conventions.md` |

## 3. 动代码前的固定动作

1. 读 `docs/context.md`（受管目录 + 已知风险点）→ 再读 `docs/architecture/constraints.md`
2. 查代码图谱确认影响面：GitNexus MCP（`mcp__gitnexus__context` / `impact`）；索引过期就 `gitnexus analyze .`
3. 判断改动属于哪条链路（搜索 / 阅读 / TTS / 后台 / 书源引擎），找对应用例的验收口径

## 4. 提交前（pre-commit 会自动跑，别用 --no-verify）

```bash
node tests/node/run.mjs
bash scripts/consistency-check.sh
python scripts/lint-check.py
python scripts/doc-blackbox-check.py
bash scripts/slop-scan.sh
npx depcruise "entry/src/main/ets/**/*.ets" --config .dependency-cruiser.cjs
```

## 5. 文档地图（详见 `docs/README.md`）

| 想知道 | 去哪 |
|---|---|
| 系统是什么、边界在哪 | `docs/README.md` → `docs/architecture/overview.md` |
| 外部依赖（TTS/AVSession/内存/编码）的行为与坑 | `docs/architecture/blackbox-capabilities.md` |
| 代码怎么实现、谁调用谁 | **代码图谱**（GitNexus），不是文档 |
| 为什么这么设计 | `docs/adr/` |
| 验收口径 | `docs/usecases/` + 测试代码 |

## 6. 编译环境

```bash
export JAVA_HOME='E:\soft\DevEco Studio\jbr'
export DEVECO_SDK_HOME='E:\soft\DevEco Studio\sdk'
export PATH="/e/soft/DevEco Studio/jbr/bin:$PATH"
"/e/soft/DevEco Studio/tools/hvigor/bin/hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

装机：`hdc install -r entry/build/default/outputs/default/entry-default-signed.hap`

## 7. Always / Never

**Always**
- 改逻辑先写/改 UT，跑绿再改实现（本项目 UT 是唯一离线回归手段）
- 新增纯函数放 `*Flow/*Parser` 层，Manager 只做编排
- 组件/管理器计时器走 `common/TimerRegistry.ets`（命名 key + cancelAll），禁裸 `setTimeout/setInterval` 字段；仅 Promise 内部单次超时可用原生
- 提交信息写「为什么」而不是「改了哪些行」

**Never**
- 引入 `@kit.ArkWeb` / WebView（ADR-001）
- 在 UI 里直连 `HttpHelper`/`ContentCache`/`SourceParser`
- 用 `--no-verify` 绕过门禁
- 新增模块实现手册（属于代码图谱的职责，见 ADR-002）

<!-- gitnexus:start -->
# GitNexus — Code Intelligence

This project is indexed by GitNexus as **read-listen** (1194 symbols, 1780 relationships, 27 execution flows).

> Index stale? Run `node .gitnexus/run.cjs analyze --index-only` from the project root — it auto-selects an available runner. No `.gitnexus/run.cjs` yet? Bootstrap with `npx`, `bunx`, or `pnpm dlx` — e.g. `bunx gitnexus@latest analyze` (npm 11 npx crash; #1939).

## Always Do

- **MUST run impact before editing.** Use `impact({target: "symbolName", direction: "upstream"})` or `node .gitnexus/run.cjs impact "symbolName" --direction upstream --repo .`; report callers, processes, and risk. Never substitute grep for graph analysis.
- **MUST analyze graph changes before committing.** Use `detect_changes({scope: "all"})` (MCP) or `node .gitnexus/run.cjs detect-changes --scope all --repo .` (CLI fallback). `partial: true` or `truncated: true` is not a clean check — a zero means unseen, not unaffected; re-run it. For regression review: `detect_changes({scope: "compare", base_ref: "master"})` or `node .gitnexus/run.cjs detect-changes --scope compare --base-ref "master" --repo .`.
- MUST warn on HIGH/CRITICAL `risk` pre-edit; never use `riskSharedAxes` to waive a HIGH/CRITICAL `risk` warning. Compare File/symbol: MCP File omits axes; Graph-RAG expands File.
- **MUST treat `risk: UNKNOWN` as unresolved, not as low.** An empty caller set is not evidence the symbol is unused — it can also mean the callers are not resolvable by the index (plain-object property access, dynamic dispatch, cross-language calls). `impact` pairs `UNKNOWN` with a `riskNote` saying so. Confirm with a text search before treating the symbol as safe to change or delete; do not proceed on the strength of a zero.
- **MUST use `query({search_query: "concept"})` for concepts/flows, `context({name: "symbolName"})` for a named symbol, or `impact` for blast radius, on read-only callers, dependencies, imports, or execution flow.** Graph first; text search only for empty/`UNKNOWN`/literals.
- For security review, `explain({target: "fileOrSymbol"})` lists taint findings (source→sink flows; needs `analyze --pdg`).

## Never Do

- NEVER edit a function, class, or method before MCP/CLI impact analysis.
- NEVER ignore HIGH or CRITICAL risk warnings from impact analysis, and never read `UNKNOWN` as an all-clear — it means the walk could not answer, which is the one verdict that requires confirming by other means.
- NEVER rename symbols with find-and-replace — use `rename` which understands the call graph.
- NEVER commit before MCP/CLI graph change analysis.

## Resources

| Resource | Use for |
| --- | --- |
| `gitnexus://repo/read-listen/context` | Codebase overview, check index freshness |
| `gitnexus://repo/read-listen/clusters` | All functional areas |
| `gitnexus://repo/read-listen/processes` | All execution flows |
| `gitnexus://repo/read-listen/process/{name}` | Step-by-step execution trace |

## CLI

| Task | Read this skill file |
| --- | --- |
| Understand architecture / "How does X work?" | `.claude/skills/gitnexus-exploring/SKILL.md` |
| Blast radius / "What breaks if I change X?" | `.claude/skills/gitnexus-impact-analysis/SKILL.md` |
| Trace bugs / "Why is X failing?" | `.claude/skills/gitnexus-debugging/SKILL.md` |
| Rename / extract / split / refactor | `.claude/skills/gitnexus-refactoring/SKILL.md` |
| Tools, resources, schema reference | `.claude/skills/gitnexus-guide/SKILL.md` |
| Index, status, clean, wiki CLI commands | `.claude/skills/gitnexus-cli/SKILL.md` |

<!-- gitnexus:end -->
