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
2. 查代码图谱取线索：`bash scripts/graph.sh impact "<符号>"` / `context`；返回 0 或 `UNKNOWN` 时必须 grep 复核（`impact` 对 `pages/` 与 Manager 调用解析不出，见下方图谱小节与 ADR-003）
3. 判断改动属于哪条链路（搜索 / 阅读 / TTS / 后台 / 书源引擎），找对应用例的验收口径

## 4. 提交前（pre-commit 会自动跑，别用 --no-verify）

```bash
node tests/node/run.mjs
bash scripts/consistency-check.sh
python scripts/lint-check.py
python scripts/doc-blackbox-check.py
bash scripts/slop-scan.sh
npx depcruise "entry/src/main/ets/**/*.ets" "modules/*/src/main/ets/**/*.ets" --config .dependency-cruiser.cjs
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

装机（有线 / 模拟器）：`hdc install -r entry/build/default/outputs/default/entry-default-signed.hap`

装机（无线真机）：手机「设置 → 系统和更新 → 开发人员选项 → 无线调试」页上的 `ip:端口`（每次开启都可能变）→
`hdc tconn <ip>:端口` → `.\install.ps1 -Device phone -Address <ip>:端口`；插 USB 线时直接 `.\install.ps1 -Device auto`。
签名包只由 `.\build.ps1 -Mode hap` 产出：它先跑 `ohpm install --all` 安装 HAR 本地依赖链接，再把 `jbr\bin` 加进 `PATH`；手调 `hvigorw` 漏了这步会报
`Init keystore failed / parseAlgParameters … tag = 48`（签名工具拿到错误的 keytool）。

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

## 8. 验收报告口径（用户拍板 2026-11-27，别再让 TA 重复）

给用户看的验收/回归报告必须：**说人话**（不写提交号堆砌、不堆术语）、**从用户用例出发**
（搜书 → 开书 → 换源 → 听书这条使用旅程逐站标注已验/未验）、**可视化**
（`html_preview` + `html_render` 出 HTML，前后对比用条形图，时间线标失败原因）、
**写清使用流程与效果变化**（行为有没有变、哪里变快/变稳/没变，不写无法验证的性能形容词）。
每份必须含：证据路径（任务单/日志/截图）、**未做清单**（不拿脚本驱动冒充人眼验收）、可复现命令。
通用做法与模板见 hermes-skills 的 `software-development/user-journey-acceptance-report`。

<!-- gitnexus:start -->
## 代码图谱（GitNexus）

- **入口**：`bash scripts/graph.sh <cmd>`。它固定 OpenSSL 3 的 PATH 与中文分词（bigram）；
  直接 `node .gitnexus/run.cjs` 会因缺 `libcrypto-3-x64.dll` 让 FTS 加载失败、中文 `query` 返回空。
- **可依赖**：`status`（是否落后 HEAD）、`query`（概念/流程，中文可用）、`context`（符号成员/持有者）、
  `detect`（改动面命名参考）。
- **不可依赖**：`impact` 解析不出 `pages/` 与 Manager 里的 `this.xxx()`、ArkUI `struct` 调用。
  2026-11-25 抽样 9 个**确知有调用方**的符号，6 个返回 `0 / UNKNOWN`（`dispatchCallback`、`doSearch` 等）。
- **规则**：改函数前可以先跑 `impact` 取线索；返回 0 或 `UNKNOWN` 时**必须** grep 复核调用方，
  不得据此判定「没人用」，也不得把它当放行依据。
- **禁止**：边编辑边 `analyze`（索引会把未提交改动当基线，之后 `detect-changes` 漏报）。
  `analyze` 前先提交；临时探查才加 `--allow-dirty`。
- **判定权**：代码图谱只提供线索，不参与门禁。结构以 dependency-cruiser 为准，行为以 node UT 为准。
- 实测数据与边界见 `docs/adr/ADR-003-code-graph-arkts.md`。
<!-- gitnexus:end -->
