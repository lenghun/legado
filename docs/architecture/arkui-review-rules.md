# ArkUI/ArkTS 审查规则（吸收自 Open Code Review 内置规则包）

> **读者**：写/审 `.ets` 的人。**来源**：阿里开源 `@alibaba-group/open-code-review` v1.13.6 的内置
> `**/*.ets` 规则包（`ocr rules check <file>` 可查当前文件命中的规则）。
> **用途**：本仓 code review 与自审的统一清单；`bash scripts/ocr-review.sh rules <file>` 可复现原规则。

## 1. 状态与属性

| 规则 | 判定 |
|---|---|
| `@State` 数组/对象 | push 或改属性**不会**触发刷新，必须整体替换引用 |
| `@Prop` vs `@Link` | 单向/双向语义要对上；`@Prop` 用于只读传入 |
| 嵌套对象更新 | 必须 `@Observed` + `@ObjectLink` |
| 层级透传 | 超过 3 层用 `@Provide/@Consume` |
| `@StorageLink/@StorageProp` | 只用于真正的全局状态 |

## 2. 生命周期

- `aboutToAppear` 里创建的定时器/监听，**必须在 `aboutToDisappear` 释放**
- 页面级逻辑放 `onPageShow/onPageHide`，不要塞进组件生命周期
- 生命周期里禁止耗时同步操作（阻塞 UI 线程）

## 3. 声明式语法

- `build()` 里禁止副作用（网络请求、定时器、日志）
- `ForEach`/`LazyForEach` 必须给**稳定唯一**的 key 生成函数
- 条件渲染用 `if/else`，不要 `switch`
- 禁止在 build 之外直接操作组件实例

## 4. 性能

- 大列表（>20 项）用 `LazyForEach`，不要 `ForEach`
- build 里禁止新建对象/闭包/调用返回样式的函数（引发子组件重建）
- 复杂计算结果用 `@Watch` 缓存，别每次渲染都算
- 图片要有缓存策略

## 5. 资源与文案

- 禁止硬编码字符串，用 `$r('app.string.key')`
- 图片走 `$r('app.media.*')` 或 `$rawfile(...)`，禁止硬编码路径

## 6. 本仓现状（2026-11-08 自查）

| 项 | 计数 | 说明 |
|---|---|---|
| `ForEach(` 使用点 | 6 | 已把两处大列表（书源 698 项、章节目录上千章）换成 `LazyForEach`（`common/ui/LazyArray.ets`）；其余均 <20 项 |
| `Text('硬编码')` | 3 | 空态文案与「失效」已入 `app.string.*`；剩 3 处为 emoji/符号（📚/📥/›），无需资源化 |
| `build()` 内副作用 | 0（抽查） | 搜索定时器在 actions 层，不在 build |
| `aboutToAppear` 定时器泄漏 | 0（抽查） | 页面均成对释放 |
