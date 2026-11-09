# ADR-006：规则引擎兼容性扩展（模板/选择器/JSON/兜底/Cookie/base64/XPath/ajax）

- **Status**：accepted（2026-11-08）
- **Context**：《道门见闻》用 522 源合集实测基线 **73 个可用源**，而同类软件更多。逐源诊断后，
  449 个失败里 57 个是"能拿到含书名的页面但解析 0 条"，归因为解析器/规则覆盖不足；另有
  265 个失败源启用 CookieJar（缺登录态/反爬首包），44 个源在搜索链路里用 `java.ajax`。
- **Decision**（逐项落地，均已实测）：
  1. **JSON 裸键/点路径**：非 DOM 根上 `data.datas.list`、`title` 也按 JSONPath 取。
  2. **Legado 选择器方言**：`class.a b` → `.a.b`（多类名）、`id.x`/`tag.x` 前缀、`:has(...)`、
     `:nth-child`/`:last-child`/`of-type`、`@` 步进、列表规则 `a||b` 回退。
  3. **字段兜底**：`name`/`bookUrl` 规则取空时回退到条目内 `<a>` 文本/`href`/`title` 属性，或 JSON 常见键
     （title/bookName/url/bookUrl…），避免整条被丢弃。
  4. **CookieJar**：`HttpHelper` 按 host 存取 `Set-Cookie` 并回传（进程内，重启失效）。
  5. **`java.ajax` 预取**：引擎在求值前扫描字面量 `java.ajax('http…')`（≤2 个）并预取，
     求值器的 `java.ajax` 只读缓存、不发网络（保持"求值器无网络"的安全边界）。
  6. **base64 响应解码**：`base64(JSON)` 响应自动解码（util 不可用时走纯实现）。
  7. **最小 XPath**：`@XPath://tag[@class='x']` 近似翻译为 CSS。
- **Consequences**（实测《道门见闻》，522 源）：
  - 可用源 **73 → 138**（+65，+89%），`parsed-empty` 197 → 141
  - CookieJar 单独贡献很小（+2~3）：被封站点多数是 Cloudflare 类 JS 挑战，不是缺 cookie
  - 仍不支持：`webView: true`（架构冲突）、`new`/原型链（需完整 JS 引擎）、
    动态 URL 的 `java.ajax`、**gzip 响应体**（HarmonyOS zlib 只有文件级异步 API，
    需要应用上下文与临时文件，收益 ~10 源，暂不做——已在 §遗留登记）
  - 2026-11-09 补：CookieJar 改为 **Storage 持久化**（重启后仍有效）；
    `java.t2s/s2t` 走 `i18n.Transliterator`（繁简转换）
- **Agent constraint**：
  - 求值器**不得**引入网络/文件/反射/动态执行；`java.ajax` 只能读预取缓存
  - 兜底逻辑不得伪造数据：只在规则为空时取结构上明确存在的内容（`<a>`/`title`/同名键）
  - 每次扩展规则能力后 MUST 用 522 源语料复测《道门见闻》可用数，不得下降
