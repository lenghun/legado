#!/usr/bin/env bash
# ci-step.sh <check> — 跑一项检查，失败时只把「错误行 + 末尾」打到 stdout。
#
# 为什么：托管 Runner（AtomGit Action）单个 step 的日志只能取回第一段，{has_more} 恒真、
# 换 offset 无效；把整份输出打出来时，真正的错误行落在窗口之外，等于看不见。
# 所以 step 里包一层：成功打印末 2 行，失败打印 [ERROR]/[FAIL] 行 + 末 6 行，保证关键信息在最前面。
#
# 用法（流水线每个 step 调一项）：
#   bash scripts/ci-step.sh lint
#   bash scripts/ci-step.sh node-ut
# 退出码 = 该项检查的退出码。

set -u
cd "$(dirname "$0")/.." || exit 2

CHECK="${1:-}"
if [ -z "$CHECK" ]; then
  echo "[ci-step] FATAL: 用法: bash scripts/ci-step.sh <check>（--list 见 scripts/ci.sh）"
  exit 2
fi

LOG="$(mktemp -t ci-step-XXXXXX.log)"
bash scripts/ci.sh --only "$CHECK" >"$LOG" 2>&1
RC=$?

if [ "$RC" -ne 0 ]; then
  echo "[FAIL] $CHECK (exit=$RC)"
  echo "--- 错误行 ---"
  grep -E '\[ERROR\]|\[FAIL\]|错误|Traceback|Error' "$LOG" | grep -vE '^[[:space:]]*PASS' | head -12
  echo "--- 末尾 6 行 ---"
  tail -6 "$LOG"
else
  echo "[OK] $CHECK"
  tail -2 "$LOG"
fi

rm -f "$LOG"
exit "$RC"
