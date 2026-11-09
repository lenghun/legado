#!/usr/bin/env bash
# scripts/second-opinion.sh — 用 super-agent 对指定范围的改动做「第二意见」审查（只读）
#
# 为什么需要：主流程审查用 DSH 自己的模型；换一个模型（GLM-5.3-flash）重看同一批改动，
# 能暴露单一模型的口径盲区。它只做只读分析，不落盘、不改文件、不进 pre-commit。
#
# 用法：
#   bash scripts/second-opinion.sh                 # 默认看 HEAD~1..HEAD
#   bash scripts/second-opinion.sh main..HEAD      # 指定范围
#   bash scripts/second-opinion.sh --staged        # 看暂存区
#
# 依赖：@involvex/super-agent-cli（隔离安装示例：npm i --prefix E:/workspace/tmp/sa @involvex/super-agent-cli）
#      凭证复用 ~/.dsh/.credentials.yaml 的 VOLCENGINE_API_KEY + 网关 baseURL（不新配 key）
set -euo pipefail

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
AGENT="${SUPER_AGENT_BIN:-/e/workspace/tmp/sa/node_modules/.bin/super-agent}"
MODEL="${SUPER_AGENT_MODEL:-glm-5.3-flash}"
BASE_URL="${SUPER_AGENT_BASE_URL:-https://st8tp3ajl0df3n8b8l8qu.apigateway-cn-beijing.volceapi.com/v1}"

if [ ! -x "$AGENT" ]; then
  echo "[second-opinion] 未安装 super-agent：npm i --prefix E:/workspace/tmp/sa @involvex/super-agent-cli" >&2
  exit 127
fi

# 从 DSH 凭证库取 key（不打印）
if [ -z "${SUPER_AGENT_API_KEY:-}" ]; then
  SUPER_AGENT_API_KEY="$(python - <<'PY'
import io, os, yaml
try:
    d = yaml.safe_load(io.open(os.path.expanduser('~/.dsh/.credentials.yaml'), encoding='utf-8'))
    print(d['refs']['VOLCENGINE_API_KEY'])
except Exception:
    print('')
PY
)"
fi
if [ -z "$SUPER_AGENT_API_KEY" ]; then
  echo "[second-opinion] 缺少 SUPER_AGENT_API_KEY（也未在 ~/.dsh/.credentials.yaml 找到 VOLCENGINE_API_KEY）" >&2
  exit 2
fi
export SUPER_AGENT_API_KEY SUPER_AGENT_BASE_URL="$BASE_URL"

cd "$REPO_ROOT"

if [ "${1:-}" = "--staged" ]; then
  RANGE_DESC="暂存区（git diff --cached）"
  DIFF="$(git diff --cached --stat; git diff --cached)"
else
  RANGE="${1:-HEAD~1..HEAD}"
  RANGE_DESC="$RANGE"
  DIFF="$(git diff --stat "$RANGE"; git diff "$RANGE")"
fi

if [ -z "$(printf '%s' "$DIFF" | tr -d '[:space:]')" ]; then
  echo "[second-opinion] $RANGE_DESC 没有改动，跳过"
  exit 0
fi

PROMPT="你是第二位代码审查者，只读，禁止修改/创建/删除任何文件。

审查范围：$RANGE_DESC（仓库 $REPO_ROOT）

要求：
1. 先用 git diff 看改动，必要时读相关文件确认上下文；
2. 只报告**有具体证据**的问题（缺陷/风险/回归），按严重度排序；
3. 每条给出 文件:行 + 为什么是问题 + 建议怎么改；
4. 没有问题就明确说「未发现实质问题」，不要凑数；
5. 末尾列出你**没能确认**的点（例如需要真机验证的）。

改动摘要：
$(printf '%s' "$DIFF" | head -120)"

echo "[second-opinion] model=$MODEL range=$RANGE_DESC"
"$AGENT" -m "$MODEL" -p "$PROMPT" -d "$REPO_ROOT" --max-tool-rounds 12
