# ADR-003：代码图谱接入 GitNexus（能力边界与使用口径）

- **Status**：accepted（2026-11-07，2026-11-25 修订）
- **Context**：ADR-002 决定「代码结构不写文档、交给图谱」。GitNexus 1.6.12 的 TypeScript
  provider 只注册 `.ts/.tsx/.mts/.cts`，补丁后 `.ets` 走 TypeScript 解析，业务 `common/*.ets`
  可以建出符号与调用边；但 **ArkUI `struct`/装饰器/`this.controls.xxx()` 这类接收者类型
  建立不起来**，对应调用边缺失。
- **Decision**：
  1. 代码图谱只作为**线索工具**，不参与任何门禁；唯一入口是 `bash scripts/graph.sh <cmd>`
     （固定 OpenSSL 3 的 PATH 与 bigram 中文分词，见「运行前提」）。
  2. 结构约束以 dependency-cruiser 为准（INV-01/02），行为以 node UT 为准；图谱结论必须能被
     grep 复核。
  3. `impact` 的 `0 / UNKNOWN` **不是**「无人调用」的证据；改函数前必须用 grep 确认调用方。
  4. 不在编辑过程中 `analyze`：索引会把未提交改动当基线，之后 `detect-changes` 会漏报。
- **MCP 现状（2026-11-25）**：DSH `desktop` profile 把 `mcp-gitnexus` 设为 `disabled: true`
  （2026-11-19 工具瘦身：17 个工具 / 67KB schema 约占全部工具定义的 44%），`acp` profile 未安装该插件；
  因此本仓日常通过 `scripts/graph.sh`（CLI）访问图谱，不存在 `mcp__gitnexus__*`。
  要恢复 MCP：把 desktop profile 的 `disabled` 改 false 并重启 DSH，代价是每请求多约 67KB schema。
- **运行前提（Windows 实测）**：
  - FTS 扩展依赖 OpenSSL 3（`libcrypto-3-x64.dll` / `libssl-3-x64.dll`）。Git for Windows 自带，
    但 Node 只从 PATH 找依赖；`scripts/graph.sh` 会临时把 `C:\Program Files\Git\mingw64\bin`
    加进 PATH，否则 FTS 加载失败、中文 `query` 直接返回空。
  - 中文检索必须在 `analyze` 与 `query` 两侧使用同一分词模式（默认 `bigram`）；模式不一致时
    GitNexus 会警告「结果可能不全」。
  - VECTOR 扩展未安装，语义检索退化为 exact-scan；不影响 `query` 的关键词/图检索。
- **实测边界（2026-11-25，HEAD `590a4c0`）**：
  - 索引规模：4,611 节点 / 14,606 边 / 398 流程；全量重建约 2 分钟，索引目录约 144MB。
  - `query "TTS状态机"` 修复后可返回相关流程与符号（修复前 `processes: []`）。
  - `impact` 抽样 9 个**确知有调用方**的符号：3 个能解析（`sortSourceOptionsFlocked` 2、
    `getChapterContent` 2、`buildOptions` 1），6 个返回 0/UNKNOWN（`dispatchCallback`、
    `preloadAdjacentChapters`、`shouldShowReaderOverlay`、`doSearch`、`searchSourceBooks`、
    `readChapterText`）。命中率 3/9。
  - 真实引入的循环依赖 `ReaderPageControls ↔ ReaderPageHelper` 图谱未报告，dependency-cruiser
    的 `no-circular` 立即抓到。
- **Consequences**：
  - 适合回答「这个符号是什么、谁持有、概念大致落在哪」；不适合回答「改它会不会坏」。
  - 索引会随提交过期：先 `bash scripts/graph.sh status`，落后就 `analyze`（**已跟踪文件**不得有未提交改动；
    未跟踪文件如交接文档不影响，`--allow-dirty` 仅用于临时探查）。
  - 图谱统计数字不写进文档（会漂移）；要看就 `bash scripts/graph.sh status`。
- **Agent constraint**：
  - MUST 通过 `scripts/graph.sh` 调用，不要直接 `node .gitnexus/run.cjs`（会缺 OpenSSL/分词）。
  - MUST 在 `impact` 返回 `0 / UNKNOWN` 时 grep 复核；MUST NOT 据此判定符号未被使用。
  - MUST NOT 把图谱结论当作门禁或唯一证据；MUST NOT 边编辑边 `analyze`。
  - 改 `.ets` 解析行为时同步更新 `tools/patch-gitnexus-ets.py` 与本节的实测数据。
