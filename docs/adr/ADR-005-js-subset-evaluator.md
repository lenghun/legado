# ADR-005：用「受限表达式求值器」替代「一律不执行脚本」

- **Status**：accepted（2026-11-08）
- **Context**：522 源合集实测：349/522（66.9%）在规则里使用 `@js:` / `<js>`；其中大量只是
  `result.replace(/x/,'')`、`String(result)`、`java.getString('field')`、`java.timeFormat(...)` 这类
  纯字符串/JSON 处理。旧策略（ADR-001 的 R1）一律返回空串，导致这些源"看起来能导入却搜不出书"，
  与 Legado 类软件的差距主要来自这里。
- **Decision**：
  1. 新增 `JsExprFlow.ets`：**受限表达式求值器**（词法+语法解析+白名单求值），不是 JS 引擎。
  2. 支持：变量（result/baseUrl/key/page/book/source）、字面量、对象/数组字面量、成员/下标、
     算术/比较/逻辑/三元/赋值/拼接、`var/let/const`、`if/else`、`return`、`while`/`for`/`for..of`（≤1000 次）、
     `String/Number/parseInt/parseFloat/Boolean/JSON.parse/JSON.stringify/Math.*`、
     `java.encodeURI/encodeURIComponent/getString/put/get/timeFormat/log`。
  3. 拒绝（抛 Unsupported → 规则该段回落空串）：`eval`/`Function`/`new`/`require`/`Packages.*`/
     `JavaImporter`/函数定义/箭头函数/网络类 `java.ajax`/文件与反射能力。
  4. 引擎 `@js:` 与 `<js>` 分支改为调用该求值器；不支持写法与旧行为完全一致（空串）。
- **Consequences**：
  - 实测 1,297 段真实 JS 片段：**464 段能算出非空结果**（旧实现 0 段；补箭头/函数声明/繁简转换前为 414）；仍不支持 736 段
    （主要：java.ajax 54、箭头函数 60、对象方法调用 70、函数定义 39、new 38、模板字符串等）
  - 安全性：解释器无全局对象、无网络、无文件、无动态执行入口；未知标识符直接抛错
  - 语义偏差：JS 的隐式类型转换我们只做了常见子集，复杂表达式可能得到与 Legado 不同的结果
- **Agent constraint**：
  - MUST NOT 在解释器里加入网络/文件/反射/动态执行能力（`eval`、`Function`、`require`、`java.ajax`）
  - MUST 保持"不支持 → 空串"的兜底，不得让单条规则异常冒泡到搜索流程
  - 扩展白名单函数时 MUST 同步 `tests/node/` 的求值用例与本节
