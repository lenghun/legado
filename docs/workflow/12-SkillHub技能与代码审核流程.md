# SkillHub 技能安装与代码审核流程

> 2026-08-14 · 固化 SkillHub skills 下载使用流程为常规手段

---

## 1. SkillHub CLI 安装

### 首次安装

```bash
# 下载安装脚本
python -c "import urllib.request; urllib.request.urlretrieve('https://skillhub-1388575217.cos.ap-guangzhou.myqcloud.com/install/install.sh', 'skillhub-install.sh')"

# 执行安装（仅 CLI）
bash skillhub-install.sh --cli-only
```

### 验证

```bash
python skills_store_cli.py --version
# 应输出: skillhub 2026.8.5
```

### 安装目录

SkillHub CLI 默认解压到临时目录。Skills 安装到 Hermes skills 目录：

```
C:\Users\<user>\AppData\Local\hermes\skills\
├── @clawhub_wpank/code-review/
├── @clawhub_wpank/quality-gates/
├── @clawhub_caingao/smart-code-review/
├── @clawhub_chandrasekar-r/security-audit/
├── @clawhub_theshadowrose/code-review-sr/
├── @clawhub_kimky1122/quality-driven-dev/
└── (Hermes 自带 skills)
```

## 2. 搜索与安装 Skills

```bash
SKILLHUB_DIR="<skillhub_cli_path>"
HERMES_SKILLS_DIR="C:/Users/magic book/AppData/Local/hermes/skills"

# 搜索
python "$SKILLHUB_DIR/skills_store_cli.py" search "code review"

# 安装（必须用 --dir 指定 Hermes skills 目录）
python "$SKILLHUB_DIR/skills_store_cli.py" install <skill-name> --namespace <namespace> --dir "$HERMES_SKILLS_DIR"
```

## 3. 已安装的审核 Skills

| Skill | 职责 | 触发场景 |
|-------|------|---------|
| `@clawhub_wpank/code-review` | 系统化代码审查（安全/性能/可维护性/正确性/测试） | PR 审查、提交前检查 |
| `@clawhub_wpank/quality-gates` | 质量门控（pre-commit→post-deploy） | CI/CD 流水线、发布前 |
| `@clawhub_caingao/smart-code-review` | AI 驱动多维度代码审查 | 代码变更审查 |
| `@clawhub_chandrasekar-r/security-audit` | 安全审计（凭证泄露/弱配置/漏洞） | 发布前安全扫描 |
| `@clawhub_theshadowrose/code-review-sr` | AI+静态分析深度审查 | 深度代码审查 |
| `@clawhub_kimky1122/quality-driven-dev` | 质量驱动开发（TDD/DDD/TRUST5） | 开发阶段质量保证 |
| `requesting-code-review`（自带） | 提交前独立审核（安全扫描+质量门+自动修复） | 每次 git commit 前 |
| `harmonyos-arkts-development`（自带） | HarmonyOS 9 点安全审计清单 | AGC 提交前 |

## 4. 常规审核流程

### 每次 commit 前

1. **`requesting-code-review`** — 独立审核 subagent + 安全扫描 + 质量门
2. **`@clawhub_wpank/code-review`** — 系统化代码审查（5 维度）

### 每次发布前（AGC 提交）

1. **`@clawhub_chandrasekar-r/security-audit`** — 安全审计
2. **`@clawhub_wpank/quality-gates`** — 质量门控检查
3. **`harmonyos-arkts-development`** — HarmonyOS 9 点安全审计清单
4. **`@clawhub_theshadowrose/code-review-sr`** — 深度代码审查

### 开发阶段

1. **`@clawhub_kimky1122/quality-driven-dev`** — TDD/DDD 方法论选择
2. **`@clawhub_caingao/smart-code-review`** — 代码变更实时审查

## 5. SkillHub 维护

```bash
# 检查已安装 skills 更新
python "$SKILLHUB_DIR/skills_store_cli.py" check

# 更新所有 hub skills
python "$SKILLHUB_DIR/skills_store_cli.py" update

# 卸载
python "$SKILLHUB_DIR/skills_store_cli.py" uninstall <skill-name> --namespace <namespace>
```

## 6. 网络问题处理

本机 git-bash 的 curl `getaddrinfo()` 线程启动失败（IPv4 DNS 解析问题）。解决方案：

- **下载文件**：用 `python -c "import urllib.request; urllib.request.urlretrieve(url, path)"` 代替 curl
- **API 请求**：用 PowerShell `Invoke-WebRequest` 代替 curl
- **DNS 解析**：直接用 IP 或 IPv6

## 7. 集成到研发流程

在 `01-研发流程.md` 的第 7 阶段（验证）中，增加：

```
7. 验证阶段
  7.1 编译通过
  7.2 单元测试通过
  7.3 代码审核（SkillHub skills）  ← 新增
    - requesting-code-review（每次 commit）
    - security-audit + quality-gates（每次发布前）
  7.4 真机验证
  7.5 文档同步
```
