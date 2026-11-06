# RCL hooks（最小 host 插件）

> 只写 `apply`，不发布 bundle。启用后由 DSH 原生钩子执行，不新增任何自定义工具。

## 作用

| 钩子 | 行为 |
|---|---|
| `tools/pre-execute` | 改受管目录（`entry/src/main/ets`、`tests/node`、`scripts`）前，若本会话未读 `docs/context.md` → **deny**，提示先读 |
| `tools/post-execute` | 结果里出现 `MUST NOT` / `禁止` / `回滚` / `事故` 等信号 → 发出 `rcl:adr-candidate` 事件（供上层落 `docs/adr/candidates/`） |

## 启用（重启 DSH 生效）

在 `~/.dsh/profiles/<profile>/cordis.patch.yml` 追加：

```yaml
- insert:
    - id: rcl-hooks
      name: 'file:///E:/workspace/read-listen/tools/rcl-hooks/index.js'
      config:
        contextFile: 'docs/context.md'
        guardedDirs: ['entry/src/main/ets', 'tests/node', 'scripts']
```

## 验证

1. 直接 `edit` 一个 `entry/src/main/ets/` 下的文件 → 应被拒绝，reason 指向 `docs/context.md`
2. `read` 一次 `docs/context.md`
3. 再改同一文件 → 应放行

## 备注

- 钩子名以你的 DSH 版本为准；不一致时只改 `index.js` 顶部的 `HOOK_PRE` / `HOOK_POST`
- 纯文本降级：即使插件未启用，`docs/context.md` + `AGENTS.md` 铁律仍对 Agent 生效
