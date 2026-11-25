#!/usr/bin/env bash
# graph.sh — 本仓访问代码图谱（GitNexus）的唯一入口
#
# 为什么需要包装：
#   1) FTS 扩展依赖 OpenSSL 3；Windows 上 Git 自带的 mingw64/bin 里就有这两个 DLL，
#      但 Node 只在 PATH 里找依赖 → 不把该目录加进 PATH，FTS 永远 "Failed to load library"，
#      中文 query 直接返回空（实测 2026-11-25）。
#   2) 中文检索必须在 analyze 与 query 两侧使用同一分词模式（bigram），否则结果不全，
#      或把已经可用的索引重建回 none。
#   3) analyze 会把「当前工作区」当基线：边编辑边 analyze 之后，detect-changes 会报
#      "No changes detected"，给人已检查的错觉。因此 analyze 默认拒绝脏工作区。
#
# 用法：
#   bash scripts/graph.sh status
#   bash scripts/graph.sh analyze            # 工作区必须干净
#   bash scripts/graph.sh analyze --force --allow-dirty
#   bash scripts/graph.sh query "TTS状态机"
#   bash scripts/graph.sh impact readChapterText
#   bash scripts/graph.sh context TtsMachine
#   bash scripts/graph.sh detect             # 工作区有改动时才看
#
# 退出码：0 = 命令成功；2 = 缺 node / 索引缺失；3 = 工作区脏且未加 --allow-dirty。
set -u
cd "$(dirname "$0")/.." || exit 2

[ -f .gitnexus/run.cjs ] || {
  echo "[graph] 索引入口不存在：.gitnexus/run.cjs（先运行 npx gitnexus@latest analyze）" >&2
  exit 2
}
command -v node >/dev/null 2>&1 || { echo "[graph] 找不到 node" >&2; exit 2; }

# OpenSSL 3（libcrypto-3-x64.dll / libssl-3-x64.dll）随 Git for Windows 分发；
# 放进 PATH 后 FTS 扩展才能加载。
GIT_MINGW="/c/Program Files/Git/mingw64/bin"
if [ -d "$GIT_MINGW" ]; then
  case ":$PATH:" in
    *":$GIT_MINGW:"*) ;;
    *) PATH="$GIT_MINGW:$PATH" ;;
  esac
fi
export PATH

# analyze 与 query 必须同模式；默认 bigram，允许调用方显式覆盖（覆盖后需 --force 重建）
export GITNEXUS_FTS_CJK_SEGMENTATION="${GITNEXUS_FTS_CJK_SEGMENTATION:-bigram}"

CMD="${1:-status}"
[ $# -gt 0 ] && shift

if [ "$CMD" = "analyze" ]; then
  ALLOW_DIRTY=0
  ARGS=()
  for a in "$@"; do
    if [ "$a" = "--allow-dirty" ]; then ALLOW_DIRTY=1; else ARGS+=("$a"); fi
  done
  if [ -n "$(git status --porcelain --untracked-files=no 2>/dev/null)" ] && [ "$ALLOW_DIRTY" -eq 0 ]; then
    echo "[graph] 拒绝在脏工作区 analyze：索引会把未提交改动当基线，detect-changes 之后会漏报。" >&2
    echo "[graph] 先提交，或显式加 --allow-dirty（只用于临时探查）。" >&2
    exit 3
  fi
  # 不自动改写 AGENTS.md/CLAUDE.md 的图谱区块：本仓该区块是手写口径，不是工具生成物
  if [[ " ${ARGS[*]:-} " != *" --skip-agents-md "* ]]; then ARGS+=(--skip-agents-md); fi
  node .gitnexus/run.cjs analyze "${ARGS[@]+"${ARGS[@]}"}"
  exit $?
fi

node .gitnexus/run.cjs "$CMD" "$@"
RC=$?
if [ "$RC" -eq 0 ] && [ "$CMD" = "impact" ]; then
  # impact 的 0/UNKNOWN 在本仓是常态（ETS 接收者类型解析不出），别把它当安全信号
  echo "[graph] 提示：impact=0 或 risk=UNKNOWN 时，用 grep 复核调用方后再改（见 docs/adr/ADR-003）" >&2
fi
exit "$RC"
