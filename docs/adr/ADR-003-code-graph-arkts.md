# ADR-003：代码图谱接入 GitNexus，并为 ArkTS(.ets) 打扩展补丁

- **Status**：accepted（2026-11-07）
- **Context**：ADR-002 决定“代码结构不写文档、交给图谱”。实测 GitNexus 1.6.12 的 TypeScript provider
  只注册 `.ts/.tsx/.mts/.cts`，`.ets` 被当作普通文件 → 图谱里**有文件节点、没有符号节点**，
  `context`/`impact` 全部查不到（实测：只有 142 个 Function，全来自 `.mjs` 测试文件）。
- **Decision**：
  1. 用 GitNexus MCP（`mcp__gitnexus__*`）作为代码结构查询入口，DSH profile 已接 `mcp-gitnexus`。
  2. 给全局 gitnexus 打两处扩展名补丁（`.ets` → TypeScript 解析器），脚本化并入库：
     `tools/patch-gitnexus-ets.py`（幂等，`npm i -g gitnexus` 升级后重跑）。
  3. 索引命令：`gitnexus analyze . --no-parse-cache`（补丁后必须清解析缓存）。
- **Consequences**：
  - 图谱覆盖 ArkTS：**3,861 节点 / 12,275 边 / 332 流程**（补丁前 1,194 节点且零业务符号）
  - ArkUI 的 `struct`/装饰器不是标准 TS，UI 文件解析可能不完整；业务 `common/*.ets` 覆盖良好
  - 索引会随提交过期：`list_repos` 的 `staleness` 会提示，过期就重跑 analyze
- **Agent constraint**：
  - MUST 在依赖 `context`/`impact` 结论前检查索引是否落后 HEAD（`gitnexus status`）
  - MUST NOT 把 `gitnexus` 补丁写进仓库代码；它只影响本机全局安装
  - 改 `.ets` 解析行为时同步更新 `tools/patch-gitnexus-ets.py` 与本节
