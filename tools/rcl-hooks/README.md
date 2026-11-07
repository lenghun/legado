# RCL hooks（最小 host 插件）

> 与 DSH 真实契约对齐版（`tools/pre-execute(exec, next)` / `tools/post-execute(exec, result, next)`）。
> **所有路径必须显式 `return next()`** —— 上一版 post-execute 忘了 return，导致每个工具调用都抛
> `Cannot read properties of undefined (reading 'kind')`，把工具层锁死（2026-11-07 事故）。

## 作用

| 钩子 | 行为 |
|---|---|
| `tools/pre-execute` | 改受管目录（`entry/src/main/ets`、`tests/node`、`scripts`）前，若本会话未读 `docs/context.md` → `{kind:'deny'}`；其余一律 `next()` |
| `tools/post-execute` | 结果含 `MUST NOT`/`禁止`/`回滚`/`事故` → emit `rcl:adr-candidate`（默认关闭，`captureAdr: true` 才注册） |

## 启用（profile 追加后**重启 DSH**）

```yaml
- insert:
    - id: rcl-hooks
      name: 'file:///E:/workspace/read-listen/tools/rcl-hooks/index.js'
      config:
        contextFile: 'docs/context.md'
        guardedDirs: ['entry/src/main/ets', 'tests/node', 'scripts']
        captureAdr: false
```

## 验证

1. 直接 `edit` 一个 `entry/src/main/ets/` 下的文件 → 应被拒绝，reason 指向 `docs/context.md`
2. `read` 一次 `docs/context.md`
3. 再改同一文件 → 应放行

## 干跑（不启动 DSH 就能验证）

```bash
node --check tools/rcl-hooks/index.js
node /tmp/rcl_hooks_test2.mjs   # 8 项断言：deny/allow/会话隔离/post 返回/ADR 事件/空参数
```

## 回退

profile 里删掉上面那段（或加 `disabled: true`）→ 重启。等效于"门禁不存在"，其余功能不受影响。
