# CodeGraph 使用规则

## 初始化

```bash
cd E:\workspace\read-listen
codegraph init
```

## 更新索引

```bash
codegraph sync
```

> CodeGraph 有文件监听器，通常自动同步。但大改动后建议手动 `codegraph sync` 确保索引最新。
> 如果看到 `⚠️ Some files referenced below were edited since the last index sync`，说明索引过期，需 `codegraph sync`。

## 升级

```bash
codegraph upgrade
```

## 改代码前必须查

```typescript
// 改 parseSourceCode 前先查：
codegraph_explore("parseSourceCode importFromUrl checkSource")
```

**查询返回：**

1. **目标函数源码** — 确认当前实现（不需要 Read）
2. **Blast radius** — 谁调了这个函数？改了会影响哪些文件？
3. **测试覆盖** — `⚠️ no covering tests found` = 改前必须先写测试

## 禁止

- ❌ 不查 CodeGraph 直接改代码（除非是单行 typo 修复）
- ❌ CodeGraph 标 `⚠️ no covering tests` 的函数改了不补测试
- ❌ 忽略 staleness 警告 — 需 Read 确认最新内容
