# 34 · 规则引擎 ArkTS 化（L4：去掉内置浏览器）

> 2026-11-05｜状态：已实现并编译通过，待真机验证
> 关联：`blackbox-capabilities.md` BB-02（ArkWeb 黑盒）、`WebviewLifecycleFlow`（已删除，2026-11-05）

## 1. 为什么做

按架构铁律「不执行源脚本」，引擎实际只需要四件事：**HTML 解析 + CSS 选择器 + 正则链 + JSONPath/模板**。
此前这四件事跑在 1px 隐藏的 ArkWeb（Chromium）里，代价是常驻一个 render 进程：

| 口径 | 数值 | 来源 |
|---|---|---|
| 主进程 Pss + render | 115MB + 48MB | `_briefs/25` |
| render + arkweb | 56MB + 13MB | `_briefs/24` |

方案B（懒挂载 + 空闲 60s 释放）只是"少挂一会儿"，render 进程仍在；L4 是**把它整个拿掉**。

## 2. 新架构

```
ReaderPage / MainPage
   └─ BookSourceEngine（门面，保留 USE_ARK_ENGINE 开关）
        ├─ USE_ARK_ENGINE=true  → ArkBookSourceEngine（纯 ArkTS）
        │     ├─ RuleEngineCore：DomNode/解析器/选择器/JSONPath/模板/正则链（纯函数，可 UT）
        │     └─ HttpHelper.httpFetch（唯一网络出口）
        └─ false（回退）        → bridge.html（旧 ArkWeb 路径，代码保留但 UI 已不再挂载）
```

- `ArkBookSourceEngine` 的 HTTP 走**注入点** `SourceFetch`：生产用 `httpFetch`，单测用假实现（离线可测）。
- `MainPage` 不再渲染 `Web(...)`，`docs/reference/bridge-engine.html` 仅作为历史参考留在 rawfile。

## 3. 语义对齐（与 bridge.html 一致，勿"顺手改进"）

| 能力 | 说明 |
|---|---|
| HTML 解析 | 宽容解析（不要求良构、自动闭合、script/style 原文、数字+命名实体解码） |
| 选择器 | `tag` / `.class` / `#id` / `[attr]` / `[= ~= ^= $= *=]` / 后代 / **子代 `>`** / 逗号 |
| 无效选择器 | XPath `//`、伪类 `:`、兄弟 `~ +`、范围 `[0:2]`、前导 `-` → **0 个匹配**（旧引擎 querySelectorAll 抛错同效果） |
| 规则执行 | `@` 分步、`!n` 跳过、`.n` 取下标、`@text/@textNodes/@html/属性`、`##` 正则链、`\|\|`/`&&`、`{{模板}}`、`$..k`/`a[n]`/`a[*]`、DOM 根 `$.title` |
| 分页 | `nextTocUrl` / `nextContentUrl`（各 50 页上限 + URL 去重） |
| 正文抢救 | 规则取空时：常见正文容器 → 隐藏域/iframe 链接 → 拉取后取最长文本（深度/次数受限） |
| A 类源 | `@js:baseUrl` 等字面量规则 → 返回章节链接，零请求（`detectLiteralLinkRule`） |
| 架构红线 | `@js:` / `<js>` / `java.*` **不执行**，返回空 |

## 4. 验证

| 项 | 结果 |
|---|---|
| 新旧引擎 parity（11930 条真实规则 × 真实章节页） | 逐字节 **99.3%** / 忽略空白 **100.0%**（11926/11930） |
| 剩余差异 | 4 例：`$..href` 在 DOM 根的 jsdom 伪值（2 例）、嵌套 `ul/li` 导航列表顺序（2 例）——见 §6 |
| 单测 | **610/610**（引擎核心 18 条 + 四段引擎 11 条，全部离线可跑） |
| PC 侧真实网络 E2E（2026-11-06 快照） | 64 个源：CONTENT_OK **34**（多轮区间 28–35，站点波动）；对旧基线 更好 22 / 持平 38 / 更差 4（均为站点问题：ECONNRESET、搜索命中不同书） |
| 编译 | BUILD SUCCESSFUL（主 HAP + 设备 UT 目标） |

## 5. 回退

`BookSourceEngine.ets` 顶部 `export const USE_ARK_ENGINE = true;` 改 `false` 即回旧路径
（但 MainPage 的 Web 组件已移除，回退需同时恢复该块 —— 见 git 历史 `cb0baf3` 前后）。

## 6. 已知缺口（后续可补）

1. **XPath**：`//div/a/@href` —— 旧引擎同样不支持（querySelectorAll 抛错），无退化
2. **Legado 范围/多下标**：`span[0:2]`、`!0:1:2` —— 旧引擎同样取不到；选择节点时按"保留上一步节点"降级
3. **嵌套 `ul/li` 的导航列表顺序**：与浏览器 HTML5 树构造略有差异（只影响 2 条导航类规则，
   不影响正文抓取）；正文正文容器不依赖这种顺序
4. **`$..href` 在 DOM 根的伪值**：jsdom 的 `document.href` 是 `about:blank`，我们返回空串（更合理）
5. **XML 命名空间**：`<xhtml:div>` 未特判（tag 原样保留）
6. **编码**：非 UTF-8 页面依赖 `httpFetch` 的 charset 处理（同旧实现）

> 伪类已支持：`:nth-of-type(...)`（含 `n+2` 公式）、`:not(...)`、`:contains(...)`、`:first-child`
> （2026-11-05 补齐，原 5 条受影响源已并入 parity）；未在白名单内的伪类一律按"不支持"处理。
