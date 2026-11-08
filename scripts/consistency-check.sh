#!/bin/bash
# consistency-check.sh — 文档-代码一致性校验（门禁入口）
#
# 被 .git/hooks/pre-commit（77-88 行）调用。本文件只做「找 Python + 传参」，
# 全部解析交给 scripts/doc-consistency-check.py。
#
# 为什么改：旧版本体用 `grep -P`，在 MSYS / C locale 下 grep 直接报
#     grep: -P supports only unibyte and UTF-8 locales
# 而脚本吞掉失败退出码，三项检查全部空转仍输出「✓ 一致性校验通过」exit 0（假绿）。
# 现在没有任何 grep -P 依赖，因此不受 locale 影响；且数据源解析为 0 条即判 FAIL。
#
# Usage: bash scripts/consistency-check.sh
# Exit 0 = 全部一致；Exit 非0 = 有不一致 / 检查空转 / 无法取证

cd "$(dirname "$0")/../" || {
  echo "[consistency-check] FAIL: 无法定位仓库根目录"
  exit 1
}

# 输出统一 UTF-8（Windows 控制台默认 cp936 会让中文/符号输出炸）
export PYTHONUTF8=1
export PYTHONIOENCODING=utf-8

SCRIPT="scripts/doc-consistency-check.py"
if [ ! -f "$SCRIPT" ]; then
  echo "[consistency-check] FAIL: 解析器缺失: $SCRIPT（拒绝静默通过）"
  exit 1
fi

# 找可用 Python：$DOC_GATE_PYTHON → python → python3 → py
# （git-bash 的 python3 常是 Microsoft Store 占位符：无输出、exit 49，故必须探活）
PY=""
for cand in "${DOC_GATE_PYTHON:-}" python python3 py; do
  [ -n "$cand" ] || continue
  if "$cand" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 6) else 1)' >/dev/null 2>&1; then
    PY="$cand"
    break
  fi
done

if [ -z "$PY" ]; then
  echo "[consistency-check] FAIL: 找不到可用的 Python 3（拒绝静默通过）"
  echo "[consistency-check] 提示: DOC_GATE_PYTHON=/path/to/python bash scripts/consistency-check.sh"
  exit 1
fi

echo "[consistency-check] python: $PY ($("$PY" -V 2>&1))"
"$PY" "$SCRIPT" "$@"
RC=$?
if [ "$RC" -ne 0 ]; then
  exit "$RC"
fi

# --- 反幻觉审计（2026-11-05 新增）：文档声称的数字/路径/用例名 vs 仓库实测 ---
# 为什么并入本入口：doc-consistency 只核对 CLAIM_RULES 白名单内的少数声明，
# 散落正文里的数字/路径没有机器检查（conventions §9.3-2 已知盲区）。
if [ -f scripts/claim-audit.py ]; then
  echo
  echo "[consistency-check] claim audit (anti-hallucination)..."
  CLAIM_SKIP_UT="${CLAIM_SKIP_UT:-0}" CLAIM_UT_OUTPUT="${CLAIM_UT_OUTPUT:-}" "$PY" scripts/claim-audit.py
  RC=$?
  if [ "$RC" -ne 0 ]; then
    echo "[consistency-check] FAIL: claim audit 发现文档与实测不符"
    exit "$RC"
  fi
fi
exit 0
