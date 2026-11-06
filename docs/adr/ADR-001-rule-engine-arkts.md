# ADR-001：书源规则引擎改为纯 ArkTS，不执行源脚本

- **Status**：accepted（2026-11-05）
- **Context**：旧实现用 1px 隐藏 WebView（ArkWeb/Chromium）跑 Legado 规则，常驻 render 进程 48~61MB；而按项目铁律，我们本就不执行源脚本，只需要「HTML 解析 + CSS 选择器 + 正则 + JSONPath + 模板」。
- **Decision**：用纯 ArkTS 重实现（`RuleEngineCore` + `ArkBookSourceEngine`），删除 WebView 与 bridge；`@js:`/`<js>`/`java.*` 一律空返回。
- **Consequences**：
  - render 进程消失；搜索/换章链路改为直接 HTTP（`HttpHelper`）
  - 语义必须与旧引擎逐条对齐：无效选择器返回 0 条、`bookSourceUrl#分组标签` 取 origin 时剥离、列表规则按 `@` 分步
  - `docs/reference/bridge-engine.html` 保留为 parity 基线，不参与运行时
- **Agent constraint**：
  - MUST NOT 引入 `@kit.ArkWeb` 或任何 WebView 组件
  - MUST 保持「不执行源脚本」：新增规则语法只允许声明式解释
  - MUST 修改规则语义时同步跑 `tests/node/ruleengine.test.mjs` 与 `arksource.test.mjs`
