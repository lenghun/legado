#!/usr/bin/env bash
# ci.sh — 全量门禁（CI runner 与本地发布前使用）
#
# 与 pre-commit 的区别：**不做改动域裁剪**，每次都跑全部检查。
# 为什么：pre-commit 为了提交速度会按改动域跳过（见 docs/workflow/12 §2），
# CI 的职责正好相反——它是"无论改了什么，这套断言都必须成立"的地方。
#
# 用法：
#   bash scripts/ci.sh                 # 全量（含编译，需要 DevEco SDK）
#   SKIP_COMPILE=1 bash scripts/ci.sh  # 无 DevEco 的 runner（仅静态检查 + UT）
#
# 退出码：0 = 全绿；1 = 有检查失败；2 = 环境缺依赖（node/python）。
# 远端入口：`.gitcode/workflows/ci.yml`（AtomGit Action，托管 Runner 无 DevEco SDK，故远端固定 SKIP_COMPILE=1）。

set -u
cd "$(dirname "$0")/.." || exit 2

export PYTHONUTF8=1
export PYTHONIOENCODING=utf-8

FAIL=0

# 远端流水线入口必须存在且仍调用本脚本：两者任一被改名/搬家，就等于「本地绿、远端从没跑」。
# 只做文本断言，不引 YAML 解析依赖（托管 Runner 与开发机都没保证装 pyyaml）。
WF=".gitcode/workflows/ci.yml"
if [ ! -f "$WF" ]; then
  echo "[FAIL] 缺少远端流水线入口 $WF"
  FAIL=1
elif ! grep -q "bash scripts/ci.sh" "$WF"; then
  echo "[FAIL] $WF 不再调用 bash scripts/ci.sh"
  FAIL=1
else
  echo "[OK] 远端流水线入口 $WF → bash scripts/ci.sh"
fi

run() {
  local name="$1"; shift
  echo ""
  echo "=== ${name} ==="
  if "$@"; then
    echo "[OK] ${name}"
  else
    echo "[FAIL] ${name}"
    FAIL=1
  fi
}

command -v node >/dev/null 2>&1 || { echo "[ci] FATAL: node 未安装"; exit 2; }
PY=""
for cand in "${DOC_GATE_PYTHON:-}" python python3 py; do
  [ -n "$cand" ] || continue
  if "$cand" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 6) else 1)' >/dev/null 2>&1; then
    PY="$cand"; break
  fi
done
[ -n "$PY" ] || { echo "[ci] FATAL: 找不到 Python 3"; exit 2; }

run "dependency-cruiser" npx dependency-cruiser "entry/src/main/ets/**/*.ets" --config .dependency-cruiser.cjs
run "node UT" node tests/node/run.mjs
run "lint-check" "$PY" scripts/lint-check.py
run "slop-scan" bash scripts/slop-scan.sh
run "arkui-audit" "$PY" scripts/arkui-audit.py
run "doc-blackbox" "$PY" scripts/doc-blackbox-check.py
run "consistency + claim-audit" bash scripts/consistency-check.sh

if [ "${SKIP_COMPILE:-0}" = "1" ]; then
  echo ""
  echo "=== compile (skipped: SKIP_COMPILE=1) ==="
else
  echo ""
  echo "=== CompileArkTS ==="
  if [ -z "${DEVECO_SDK_HOME:-}" ]; then
    export DEVECO_SDK_HOME="E:/soft/DevEco Studio/sdk"
  fi
  if [ -z "${JAVA_HOME:-}" ]; then
    export JAVA_HOME="E:/soft/DevEco Studio/jbr"
  fi
  HVIGORW="${HVIGORW:-E:/soft/DevEco Studio/tools/hvigor/bin/hvigorw.bat}"
  # Git Bash 直接认 E:/...；WSL 的 bash 认 /mnt/e/...。两种入口都要能跑，否则门禁在 WSL 下假失败。
  if [ ! -f "$HVIGORW" ]; then
    HVIGORW_WSL="/mnt/$(printf '%s' "$HVIGORW" | sed -E 's#^([A-Za-z]):#\L\1#' | tr '\\' '/')"
    [ -f "$HVIGORW_WSL" ] && HVIGORW="$HVIGORW_WSL"
  fi
  if [ ! -f "$HVIGORW" ]; then
    echo "[FAIL] 找不到 hvigorw：$HVIGORW（无 DevEco 的机器请用 SKIP_COMPILE=1）"
    FAIL=1
  else
    if command -v timeout >/dev/null 2>&1; then
      timeout 300s "$HVIGORW" --mode module -p product=default -p buildMode=debug default@CompileArkTS --no-daemon
      RC=$?
    else
      echo "[ci] WARN: 无 timeout 命令，编译不设上限"
      "$HVIGORW" --mode module -p product=default -p buildMode=debug default@CompileArkTS --no-daemon
      RC=$?
    fi
    if [ "$RC" -eq 0 ]; then
      echo "[OK] CompileArkTS"
    else
      echo "[FAIL] CompileArkTS (exit=$RC)"
      FAIL=1
    fi
  fi
fi

echo ""
if [ "$FAIL" -ne 0 ]; then
  echo "[ci] FAILED"
  exit 1
fi
echo "[ci] ALL GREEN"
exit 0
