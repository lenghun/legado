# 质量门禁

> pre-commit hook + Slop 扫描脚本的使用说明。执行时机：提交前。

## pre-commit hook

### 安装

```bash
cp scripts/pre-commit .git/hooks/pre-commit
chmod +x .git/hooks/pre-commit
```

> `.git/hooks/pre-commit` 不被 git 跟踪，每位开发者本地安装。
> `scripts/pre-commit` 是源文件（被 git 跟踪），用于分发。

### 行为

每次 `git commit` 触发：

1. 设置 `JAVA_HOME` / `PATH` / `DEVECO_SDK_HOME`
2. 运行 `hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon`
3. 编译失败 → 阻止提交（exit 1）
4. 编译成功 → 允许提交（exit 0）
5. 超时 120 秒自动终止

### 跳过

```bash
git commit --no-verify
```

> 仅紧急情况使用。跳过后必须手动编译验证。

## Slop 扫描

### 使用

```bash
bash scripts/slop-scan.sh
```

退出码：`0` = 干净，`1` = 有发现，`2` = 目录不存在。

### 9 类检查

| #   | 类别           | 检查内容                                   |
| --- | -------------- | ------------------------------------------ |
| 1   | 空 catch 块    | `catch(...)` 后跟 `}` 或 `/* ignore */`    |
| 2   | any/unknown    | `\bany\b` / `\bunknown\b`（排除类型定义和 hilog） |
| 3   | new Set        | `\bnew Set\b`（ArkTS 严格模式禁止）         |
| 4   | 解构声明       | `const { x } = obj`（ArkTS 严格模式禁止）   |
| 5   | @ts-ignore     | 永远不允许                                 |
| 6   | as any         | 永远不允许                                 |
| 7   | 未使用 import  | import 的符号在文件中无其他引用             |
| 8   | 注释复述代码   | `// 设置X=` / `// 返回return` 模式          |
| 9   | console.log    | `console.log` / `console.error` 残留        |

### 何时运行

| 时机             | 工具           |
| ---------------- | -------------- |
| 提交前（自动）   | pre-commit hook |
| 3+ 文件改动后    | `bash scripts/slop-scan.sh` |
| 功能迭代后       | `bash scripts/slop-scan.sh` + `run-tests.ps1` |
| 提交前（手动）   | `bash scripts/slop-scan.sh` |

### 修复规则

- 空 catch → 补 `hilog.error(...)`
- 死代码 → 删除
- any/unknown → 用具体 interface 或 `Record<string, Object>`
- new Set → 用数组 + `includes`/`push`
- 解构 → 用 `const r = obj; const a = r.a`
- @ts-ignore / as any → 用正确类型
- console.log → 用 `hilog`
- 注释复述 → 删除注释（保留解释 WHY 的注释）
