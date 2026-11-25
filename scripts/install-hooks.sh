#!/usr/bin/env bash
# install-hooks.sh — 安装本仓库的 git hooks（幂等，可重复跑）
#
# 为什么不再 `cp`：旧文档让人 `cp scripts/pre-commit .git/hooks/pre-commit`，
# 结果每台机器一份会过期的副本（本仓 2026-11-25 实测：.git/hooks 里那份落后 91 行）。
# 现在 hooks 源文件入库在 scripts/hooks/，用 core.hooksPath 指过去，换机只需跑本脚本。
set -euo pipefail
cd "$(dirname "$0")/.."

git config core.hooksPath scripts/hooks
chmod +x scripts/hooks/pre-commit scripts/hooks/pre-push scripts/hooks/commit-msg 2>/dev/null || true

echo "[install-hooks] core.hooksPath = $(git config core.hooksPath)"
echo "[install-hooks] hooks: $(ls scripts/hooks | tr '\n' ' ')"
