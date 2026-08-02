#!/bin/bash
# consistency-check.sh — 文档-代码一致性校验
# 检查：1.行数表 vs 实际行数 2.测试数 vs 实际测试数 3.代码追溯 vs 实际函数
# Usage: bash scripts/consistency-check.sh
# Exit 0 = 全部一致，Exit 非0 = 有不一致

set -e
cd "$(dirname "$0")/../"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
NC='\033[0m'

ERRORS=0
WARNINGS=0

echo "=== 文档-代码一致性校验 ==="
echo ""

# ─── 1. 行数表 vs 实际行数 ───
echo "[1/3] 行数表 vs 实际行数"

# 从 02-architecture-constraints.md 提取行数表中的文件和行数
# 格式: | xxx.ets | ... | N ✅ |
CONSTRAINTS_FILE="docs/analysis/02-architecture-constraints.md"
if [ ! -f "$CONSTRAINTS_FILE" ]; then
  echo -e "  ${RED}✗ 架构约束文件不存在: $CONSTRAINTS_FILE${NC}"
  ERRORS=$((ERRORS + 1))
else
  # 提取 .ets 文件名和文档中的行数
  # 格式: | filename.ets | desc | limit | actual ✅ |
  while IFS='|' read -r _ col2 col3 col4 col5 _; do
    # col2 = filename, col3 = desc, col4 = limit, col5 = actual
    filename=$(echo "$col2" | sed 's/\*\*//g; s/^ *//; s/ *$//; s/^`//; s/`$//')
    doclines=$(echo "$col5" | sed 's/ //g; s/✅//g; s/⚠️//g; s/❌//g')
    
    # 只处理 .ets 文件且 doclines 是数字
    case "$filename" in
      *.ets)
        # 验证 doclines 是数字
        if ! echo "$doclines" | grep -qP '^\d+$'; then
          continue
        fi
        # 查找实际文件
        filepath=""
        for prefix in "entry/src/main/ets/" "entry/src/main/ets/common/" "entry/src/main/ets/pages/" "entry/src/main/ets/pages/components/" "entry/src/main/ets/entryability/"; do
          if [ -f "${prefix}${filename}" ]; then
            filepath="${prefix}${filename}"
            break
          fi
        done
        
        if [ -z "$filepath" ]; then
          echo -e "  ${YELLOW}⚠  文件不存在: ${filename}${NC}"
          WARNINGS=$((WARNINGS + 1))
          continue
        fi
        
        actuallines=$(wc -l < "$filepath" | tr -d ' ')
        
        if [ "$doclines" = "$actuallines" ]; then
          echo -e "  ${GREEN}✓ ${filename}: ${actuallines}行${NC}"
        else
          echo -e "  ${RED}✗ ${filename}: 文档=${doclines} 实际=${actuallines}${NC}"
          ERRORS=$((ERRORS + 1))
        fi
        ;;
    esac
  done < <(grep '| .*\.ets' "$CONSTRAINTS_FILE" | grep -v '^| ---' | grep -v '文件')
fi

echo ""

# ─── 2. 测试数 vs 实际测试数 ───
echo "[2/3] 测试数 vs 实际测试数"

TEST_FILE="entry/src/ohosTest/ets/test/Ability.test.ets"
if [ ! -f "$TEST_FILE" ]; then
  echo -e "  ${RED}✗ 测试文件不存在: $TEST_FILE${NC}"
  ERRORS=$((ERRORS + 1))
else
  actual_tests=$(grep -c "^\s*it(" "$TEST_FILE")
  
  # 从 PROGRESS.md 提取测试数
  progress_tests=$(grep -oP 'ohosTest 自动化测试 \(\d+ 项' PROGRESS.md 2>/dev/null | grep -oP '\d+' | head -1)
  
  if [ -z "$progress_tests" ]; then
    progress_tests=$(grep -oP '\d+ 项全绿' PROGRESS.md 2>/dev/null | grep -oP '\d+' | head -1)
  fi
  
  if [ -z "$progress_tests" ]; then
    echo -e "  ${YELLOW}⚠ PROGRESS.md 未找到测试数${NC}"
    WARNINGS=$((WARNINGS + 1))
  elif [ "$progress_tests" = "$actual_tests" ]; then
    echo -e "  ${GREEN}✓ 测试数一致: ${actual_tests} 项${NC}"
  else
    echo -e "  ${RED}✗ 测试数不一致: PROGRESS.md=${progress_tests} 实际=${actual_tests}${NC}"
    ERRORS=$((ERRORS + 1))
  fi
  
  # 检查 README.md 中的测试数
  readme_tests=$(grep -oP '\d+ 项' README.md 2>/dev/null | grep -oP '\d+' | head -1)
  if [ -n "$readme_tests" ] && [ "$readme_tests" != "$actual_tests" ]; then
    echo -e "  ${RED}✗ README.md 测试数不一致: README=${readme_tests} 实际=${actual_tests}${NC}"
    ERRORS=$((ERRORS + 1))
  elif [ -n "$readme_tests" ]; then
    echo -e "  ${GREEN}✓ README.md 测试数一致: ${readme_tests} 项${NC}"
  fi
  
  # 检查测试套件数
  actual_suites=$(grep -c "describe(" "$TEST_FILE")
  echo -e "  ${GREEN}✓ 测试套件数: ${actual_suites}${NC}"
fi

echo ""

# ─── 3. 代码追溯 vs 实际函数 ───
echo "[3/3] 用例代码追溯 vs 实际函数 (抽查)"

# 从用例文档中提取代码追溯字段中的函数名
# 格式: `函数名()` 或 `ClassName.方法名()`
USECASE_DIR="docs/usecases"
if [ ! -d "$USECASE_DIR" ]; then
  echo -e "  ${YELLOW}⚠ 用例目录不存在: $USECASE_DIR${NC}"
  WARNINGS=$((WARNINGS + 1))
else
  # 提取所有用例文档中的函数引用
  # 只抽查关键函数（被重命名/拆分的高风险项）
  CHECK_FUNCTIONS=(
    "paginate"
    "shouldAdvanceOnComplete"
    "getNextReadingTarget"
    "sleepTimerNextState"
    "findChapterByName"
    "getMatchType"
    "sortResults"
    "makeSearchKey"
    "parseChapters"
    "findChapterHeadings"
    "splitTextIntoChunks"
    "hardSplit"
    "parseSourceCode"
    "classifyBridgeUrl"
    "parseBridgeId"
    "parseBridgeData"
    "verifyAndLoadChapters"
    "createAudiobookRenderer"
    "shouldStopBackground"
    "stopButtonAction"
  )
  
  SOURCE_DIR="entry/src/main/ets"
  
  for func in "${CHECK_FUNCTIONS[@]}"; do
    # 在用例文档中查找
    in_docs=$(grep -rl "$func" "$USECASE_DIR" 2>/dev/null | wc -l)
    # 在源代码中查找
    in_code=$(grep -rl "function $func\|$func(" "$SOURCE_DIR" --include="*.ets" 2>/dev/null | wc -l)
    
    if [ "$in_docs" -gt 0 ] && [ "$in_code" -eq 0 ]; then
      echo -e "  ${RED}✗ ${func}: 用例文档引用但源码中不存在${NC}"
      ERRORS=$((ERRORS + 1))
    elif [ "$in_docs" -gt 0 ] && [ "$in_code" -gt 0 ]; then
      echo -e "  ${GREEN}✓ ${func}: 用例(${in_docs}文件) ↔ 源码(${in_code}文件)${NC}"
    fi
  done
fi

echo ""
echo "=== 汇总 ==="
echo -e "错误: ${ERRORS}"
echo -e "警告: ${WARNINGS}"

if [ "$ERRORS" -gt 0 ]; then
  echo -e "${RED}✗ 一致性校验失败 — 修复不一致项后重试${NC}"
  exit 1
else
  echo -e "${GREEN}✓ 一致性校验通过${NC}"
  exit 0
fi
