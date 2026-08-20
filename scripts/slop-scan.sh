#!/bin/bash
# slop-scan.sh — scan 9 categories of AI code slop in entry/src/main/ets/.
# Exit 1 if any finding. Exit 0 if clean.
# Usage: bash scripts/slop-scan.sh

set -u
SCAN_DIR="entry/src/main/ets"
TOTAL=0

if [ ! -d "$SCAN_DIR" ]; then
  echo "FAIL: $SCAN_DIR not found (run from repo root)"
  exit 2
fi

scan_category() {
  local label="$1"
  local pattern="$2"
  local opts="${3:-}"
  local count
  count=$(grep -rnE $opts "$pattern" "$SCAN_DIR" --include="*.ets" 2>/dev/null | wc -l)
  if [ "$count" -gt 0 ]; then
    echo "[$label] $count finding(s):"
    grep -rnE $opts "$pattern" "$SCAN_DIR" --include="*.ets" 2>/dev/null | head -20
    echo ""
    TOTAL=$((TOTAL + count))
  fi
}

echo "=== Slop Scan: $SCAN_DIR ==="
echo ""

# 1. Empty catch blocks: catch(...){ on its own line, next line is } or /* ignore */
echo "[1/9] Empty catch blocks..."
EMPTY_CATCH=$(grep -rnE -A1 'catch\s*\([^)]*\)\s*\{\s*$' "$SCAN_DIR" --include="*.ets" 2>/dev/null | grep -E '^\S+-\s*\}\s*$|^\S+-\s*/\* ignore \*/' | head -20)
if [ -n "$EMPTY_CATCH" ]; then
  EC_COUNT=$(echo "$EMPTY_CATCH" | wc -l)
  echo "  $EC_COUNT finding(s):"
  echo "$EMPTY_CATCH"
  echo ""
  TOTAL=$((TOTAL + EC_COUNT))
fi

# 2. any/unknown usage (exclude type defs, hilog, comments, string literals)
echo "[2/9] any/unknown usage..."
ANY_FIND=$(grep -rnE '\b(any|unknown)\b' "$SCAN_DIR" --include="*.ets" 2>/dev/null \
  | grep -vE 'interface |type |enum |hilog\.|// |/\* |/\*\*| \* ' \
  | grep -vE 'import |export (interface|type|enum)' \
  | grep -vE "'[^']*(any|unknown)[^']*'" \
  | head -20)
if [ -n "$ANY_FIND" ]; then
  ANY_COUNT=$(echo "$ANY_FIND" | wc -l)
  echo "  $ANY_COUNT finding(s):"
  echo "$ANY_FIND"
  echo ""
  TOTAL=$((TOTAL + ANY_COUNT))
fi

# 3. new Set usage
echo "[3/9] new Set usage..."
scan_category "new Set" 'new\s+Set\b'

# 4. Destructuring: const { x } = obj (ArkTS strict mode forbids)
echo "[4/9] Destructuring declarations..."
scan_category "destructuring" 'const\s*\{[^}]+\}\s*='

# 5. @ts-ignore (exclude comments)
echo "[5/9] @ts-ignore..."
TS_IGNORE=$(grep -rnE '@ts-ignore' "$SCAN_DIR" --include="*.ets" 2>/dev/null | grep -vE '^\S+:\s*\*|^\S+:\s*//|^\S+:\s*/\*' | head -20)
if [ -n "$TS_IGNORE" ]; then
  TI_COUNT=$(echo "$TS_IGNORE" | wc -l)
  echo "  $TI_COUNT finding(s):"
  echo "$TS_IGNORE"
  echo ""
  TOTAL=$((TOTAL + TI_COUNT))
fi

# 6. as any (exclude comments)
echo "[6/9] as any..."
AS_ANY=$(grep -rnE 'as\s+any\b' "$SCAN_DIR" --include="*.ets" 2>/dev/null | grep -vE '^\S+:\s*\*|^\S+:\s*//|^\S+:\s*/\*' | head -20)
if [ -n "$AS_ANY" ]; then
  AA_COUNT=$(echo "$AS_ANY" | wc -l)
  echo "  $AA_COUNT finding(s):"
  echo "$AS_ANY"
  echo ""
  TOTAL=$((TOTAL + AA_COUNT))
fi

# 7. Unused imports — per-file: imported symbol not referenced elsewhere
echo "[7/9] Unused imports..."
UNUSED_COUNT=0
UNUSED_OUTPUT=""
while IFS= read -r -d '' file; do
  # Extract imported symbols from `import { A, B, C } from ...`
  imports=$(grep -oE 'import\s*\{[^}]+\}' "$file" 2>/dev/null | sed 's/import\s*{//;s/}//' | tr ',' '\n' | sed 's/^ *//;s/ *$//')
  for sym in $imports; do
    [ -z "$sym" ] && continue
    # Count occurrences in file (excluding import lines)
    uses=$(grep -vE '^\s*import ' "$file" | grep -c "\b$sym\b" 2>/dev/null)
    if [ "$uses" -eq 0 ]; then
      UNUSED_COUNT=$((UNUSED_COUNT + 1))
      UNUSED_OUTPUT="$UNUSED_OUTPUT$file: unused import '$sym'\n"
    fi
  done
done < <(find "$SCAN_DIR" -name "*.ets" -print0 2>/dev/null)
if [ "$UNUSED_COUNT" -gt 0 ]; then
  echo "  $UNUSED_COUNT finding(s):"
  printf '%b' "$UNUSED_OUTPUT" | head -20
  echo ""
  TOTAL=$((TOTAL + UNUSED_COUNT))
fi

# 8. Comment restating code: // 设置X = or // 返回return
echo "[8/9] Comment restating code..."
scan_category "restating comment" '//\s*(设置|返回|赋值|调用)\s*\w*\s*[:=]' ''

# 9. console.log / console.error residue (exclude string literals)
echo "[9/9] console.log residue..."
CONSOLE_FIND=$(grep -rnE 'console\.(log|error|warn|debug)' "$SCAN_DIR" --include="*.ets" 2>/dev/null \
  | grep -vE "'[^']*console\.[^']*'" \
  | head -20)
if [ -n "$CONSOLE_FIND" ]; then
  CONSOLE_COUNT=$(echo "$CONSOLE_FIND" | wc -l)
  echo "  $CONSOLE_COUNT finding(s):"
  echo "$CONSOLE_FIND"
  echo ""
  TOTAL=$((TOTAL + CONSOLE_COUNT))
fi

echo "=== Summary: $TOTAL total finding(s) ==="
if [ "$TOTAL" -gt 0 ]; then
  exit 1
fi
exit 0
