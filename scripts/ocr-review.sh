#!/usr/bin/env bash
# scripts/ocr-review.sh — Open Code Review（阿里开源，CLI 名 ocr）代理模式封装
#
# 用途：把"哪些文件要审 / 该文件适用什么规则"交给 ocr 的确定性工程产出，
#      真正的代码审查由当前 Agent 用自己的模型完成（delegate 模式，**不需要 API Key**）。
#
# 用法：
#   bash scripts/ocr-review.sh preview                  # 工作区改动
#   bash scripts/ocr-review.sh preview --from main --to HEAD
#   bash scripts/ocr-review.sh rules entry/src/main/ets/common/TTSManager.ets
#
# 依赖：npm i -g @alibaba-group/open-code-review（已验证 v1.13.6）；git >= 2.41
set -euo pipefail

if ! command -v ocr >/dev/null 2>&1; then
  echo "[ocr-review] 未安装 ocr：npm i -g @alibaba-group/open-code-review" >&2
  exit 127
fi

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$REPO_ROOT"

cmd="${1:-preview}"; shift || true
case "$cmd" in
  preview)
    ocr delegate preview "$@"
    ;;
  rules)
    if [ $# -eq 0 ]; then
      echo "[ocr-review] 用法: $0 rules <file...>" >&2; exit 2
    fi
    ocr delegate rule "$@"
    ;;
  *)
    echo "[ocr-review] 未知子命令: $cmd（可用: preview / rules）" >&2
    exit 2
    ;;
esac
