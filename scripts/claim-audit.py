#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""claim-audit.py — 对抗幻觉：把文档里声称的数字/路径/用例名逐条撞真实仓库。

为什么单独成脚本：doc-consistency 只核对 CLAIM_RULES 白名单里的少数声明，
散落在正文里的"610 条""11930 规则""881 行"没有任何机器检查（见 conventions §9.3-2 检查盲区）。
本脚本把已声明的可核对事实逐条实测，任何一条不符即 FAIL。

用法：python scripts/claim-audit.py        # 退出码 0 = 全部成立
"""
import json, os, re, subprocess, sys, io

# Windows 控制台默认 cp936 会把中文/符号输出打成乱码（门禁日志不可读）→ 强制 UTF-8
try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fails = []
checks = []


def ok(name, cond, detail=""):
    checks.append(name)
    if cond:
        print("  OK   " + name)
    else:
        fails.append(name)
        print("  FAIL " + name + ("  <" + str(detail) + ">"))


def read(rel):
    with io.open(os.path.join(ROOT, rel), encoding="utf-8", errors="replace") as f:
        return f.read()


def lines(rel):
    return read(rel).count("\n")


# 1) node UT 实测数 vs 文档
# 2026-11-08 优化：pre-commit 里 UT 已跑过一次，传 CLAIM_SKIP_UT=1 复用其结果（省 ~7.7s）
skip_ut = os.environ.get("CLAIM_SKIP_UT") == "1"
if skip_ut:
    out = os.environ.get("CLAIM_UT_OUTPUT", "")
else:
    out = subprocess.run([sys.executable and "node", "tests/node/misc.test.mjs"], cwd=ROOT,
                         capture_output=True, text=True, encoding="utf-8", errors="replace").stdout
m = re.search(r"Total: (\d+)\s+PASS: (\d+)\s+FAIL: (\d+)", out)
total = int(m.group(1)) if m else -1
ok("node UT 全绿（FAIL=0）", bool(m) and m.group(3) == "0", m.group(0) if m else "no match")
for f in ("README.md", "docs/architecture/overview.md"):
    nums = [int(x) for x in re.findall(r"node UT \*{0,2}(\d+)", read(f))]
    ok("%s 的 node UT 数字=实测 %d" % (f, total), all(n == total for n in nums), nums)

# 2) 设备 UT 口径
abil = read("entry/src/ohosTest/ets/test/Ability.test.ets")
its = len(re.findall(r"(?m)^\s*it\(", abil))
desc = len(re.findall(r"(?m)^\s*describe\(", abil))
ov = read("docs/architecture/overview.md")
ok("overview 设备 it 数=%d" % its, ("**%d** 个 `it()`" % its) in ov)
ok("overview 设备 describe 数=%d" % desc, ("**%d** 个 `describe()`" % desc) in ov)

# 3) 行数表 vs 实测（逐个 .ets）
lc = read("docs/architecture/line-counts.md")
bad_rows = []
checked_rows = 0
for line in lc.split("\n"):
    if not line.startswith("| `"):
        continue
    cells = [c.strip() for c in line.split("|")]
    rel = cells[1].strip("`")
    if not rel.endswith(".ets") or len(cells) < 5:
        continue
    stated = re.sub(r"[^0-9]", "", cells[-2])
    if not stated:
        continue
    real = lines(rel if rel.startswith("modules/") else "entry/src/main/ets/" + rel)
    checked_rows += 1
    if int(stated) != real:
        bad_rows.append("%s 文档=%s 实测=%d" % (rel, stated, real))
ok("line-counts 全部 %d 行与实测一致" % checked_rows, not bad_rows, "; ".join(bad_rows[:3]))

# 3.5) 规模事实：文件数 / 总行数（2026-11-25 新增；此前靠人手同步，忘改不会红）
def count_ets():
    n, total = 0, 0
    bases = [os.path.join(ROOT, "entry/src/main/ets")]
    modules_dir = os.path.join(ROOT, "modules")
    if os.path.isdir(modules_dir):
        for name in os.listdir(modules_dir):
            base = os.path.join(modules_dir, name, "src/main/ets")
            if os.path.isdir(base):
                bases.append(base)
            idx = os.path.join(modules_dir, name, "Index.ets")
            if os.path.isfile(idx):
                n += 1
                total += read(idx).count("\n")
    for base in bases:
        for dirpath, _dirs, files in os.walk(base):
            for name in files:
                if not name.endswith(".ets"):
                    continue
                n += 1
                total += read(os.path.join(dirpath, name)).count("\n")
    return n, total

ets_files, ets_lines = count_ets()
ov = read("docs/architecture/overview.md")
m = re.search(r"源码文件 \| \*\*(\d+)\*\*", ov)
ok("overview 源码文件数=%d" % ets_files, bool(m) and int(m.group(1)) == ets_files,
   m.group(0) if m else "未解析到「源码文件 | **N**」")
m = re.search(r"源码行数 \| \*\*(\d+)\*\*", ov)
ok("overview 源码行数=%d" % ets_lines, bool(m) and int(m.group(1)) == ets_lines,
   m.group(0) if m else "未解析到「源码行数 | **N**」")
m = re.search(r"\*\*合计\*\*：(\d+) 个 `\.ets` / (\d+) 行", lc)
ok("line-counts 合计=%d 文件/%d 行" % (ets_files, ets_lines),
   bool(m) and int(m.group(1)) == ets_files and int(m.group(2)) == ets_lines,
   m.group(0) if m else "未解析到「N 个 .ets / M 行」")

# 3.6) depcruise 实测汇总 vs 文档（2026-11-25 新增：modules/dependencies 也是可腐坏数字）
try:
    proc = subprocess.run(
        ["node", "node_modules/dependency-cruiser/bin/dependency-cruiser.mjs",
         "entry/src/main/ets/**/*.ets", "modules/*/src/main/ets/**/*.ets", "--config", ".dependency-cruiser.cjs"],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=180)
    dc_out = (proc.stdout or "") + (proc.stderr or "")
    m = re.search(r"\((\d+) modules, (\d+) dependencies cruised\)", dc_out)
    violations = "no dependency violations found" in dc_out
    if not m:
        ok("depcruise 实测可解析汇总行", False, dc_out.strip().splitlines()[-1] if dc_out.strip() else "no output")
    else:
        mods, deps = int(m.group(1)), int(m.group(2))
        ok("depcruise 无违规", violations)
        ok("dependencies.md depcruise 数字=实测 %d/%d" % (mods, deps),
           f"({mods} modules, {deps} dependencies cruised)" in read("docs/architecture/dependencies.md"))
        ok("overview depcruise modules=实测 %d" % mods, f"({mods} modules" in ov)
except Exception as e:
    ok("depcruise 可执行", False, str(e))

# 4) 索引 ↔ 文件
# 2026-11-25 修：旧解析要求一行里 >=6 个竖线，而索引是 3 列表（4 个竖线）→ 永远解析 0 条、
# 于是这条检查一直"通过"（空转假绿）。现在按单元格取第一列，并要求至少解析到 1 条。
idx = read("docs/README.md")
listed = []
for line in idx.split("\n"):
    if not line.lstrip().startswith("|"):
        continue
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if len(cells) < 2:
        continue
    p = cells[0].strip("`").strip()
    if p.startswith(("docs/", "_briefs/", "scripts/", "tests/", "AGENTS", "README", "PRIVACY", "SECURITY")):
        listed.append(p)
missing = [p for p in listed if not os.path.exists(os.path.join(ROOT, p))]
ok("索引列出 %d 个路径全部存在" % len(listed), len(listed) > 0 and not missing,
   ("解析到 0 条（空转）" if not listed else ",".join(missing[:3])))

# 4.5) 文档篇数：docs/README 的「文档 N 篇」必须等于 docs/**/*.md 实测（2026-11-25 新增）
def count_docs_md():
    base = os.path.join(ROOT, "docs")
    n = 0
    for dirpath, _dirs, files in os.walk(base):
        for name in files:
            if name.endswith(".md"):
                n += 1
    return n

docs_md = count_docs_md()
m = re.search(r"文档 (\d+) 篇", idx)
ok("docs/README 文档篇数=%d" % docs_md, bool(m) and int(m.group(1)) == docs_md,
   m.group(0) if m else "未解析到「文档 N 篇」")

# 4.6) ADR 索引完整性：每个 ADR 文件都要在 adr/README.md 里有条目，反之亦然（2026-11-25 新增）
adr_dir = os.path.join(ROOT, "docs/adr")
adr_files = sorted(f for f in os.listdir(adr_dir) if f.startswith("ADR-") and f.endswith(".md"))
adr_index = read("docs/adr/README.md")
adr_missing = [f for f in adr_files if f not in adr_index]
adr_indexed = re.findall(r"\((ADR-[^)]+\.md)\)", adr_index)
adr_ghosts = [f for f in adr_indexed if not os.path.exists(os.path.join(adr_dir, f))]
ok("ADR 索引覆盖全部 %d 个文件" % len(adr_files), bool(adr_files) and not adr_missing,
   ",".join(adr_missing[:3]))
ok("ADR 索引无失效链接", not adr_ghosts, ",".join(adr_ghosts[:3]))

# 5) 用例文档引用的 UT 用例名真实存在
m11 = read("docs/usecases/M11-规则引擎.md")
tests = "".join(read(p) for p in ("tests/node/blocks/ruleengine.ets",
                                  "tests/node/blocks/arksource.ets",
                                  "tests/node/blocks/readingflow.ets"))
cited = set(re.findall(r"`([a-z][A-Za-z0-9_]{8,})`", m11))
bogus = [n for n in cited if "_" in n and n not in tests]
ok("M11 引用的用例名都存在", not bogus, ",".join(bogus))

# 6) 不夸大：逐字节 parity 不得写 100%
d34 = read("docs/adr/ADR-001-rule-engine-arkts.md")
ok("ADR-001 未把逐字节 parity 写成 100%", "逐字节 **100.0%**" not in d34)

# 7) 旧引擎原文行数（黑盒 E6 断言锚点）
bridge = lines("docs/reference/bridge-engine.html")
ok("bridge-engine.html=%d 行（E6 断言 881）" % bridge, bridge == 881)

# 8) "无 WebView" 声明 vs 源码
ets = []
for base, _dirs, files in os.walk(os.path.join(ROOT, "entry/src/main/ets")):
    for f in files:
        if f.endswith(".ets"):
            ets.append(os.path.join(base, f))
hits = [f for f in ets if re.search(r"@kit\.ArkWeb|WebviewController|Web\(\{", read(os.path.relpath(f, ROOT)))]
ok("源码零 WebView 引用（%d 个 .ets）" % len(ets), not hits, ",".join(hits[:3]))

# 9) 阈值断言：代码常量 ↔ 约束文档（2026-12-01 新增；此前阈值漂移不会被任何门禁发现）
constraints = read("docs/architecture/constraints.md")
thresholds = [
    ("MAX_CHUNK_LENGTH", "modules/playback-core/src/main/ets/AudioTunables.ets", 8000, "8000"),
    ("START_WATCHDOG_MS", "modules/playback-core/src/main/ets/AudioTunables.ets", 4000, "4000"),
    ("STOP_SETTLE_MS", "modules/playback-core/src/main/ets/AudioTunables.ets", 300, "300"),
    ("MIN_CHUNK_CHARS", "modules/playback-core/src/main/ets/AudioTunables.ets", 60, "60"),
    ("MIN_MERGE_TEXT_CHARS", "modules/playback-core/src/main/ets/AudioTunables.ets", 300, "300"),
    ("NET_WAIT_RECHECK_MS", "modules/playback-adapter/src/main/ets/TTSManager.ets", 15000, "15000"),
    ("ENDPOINT_FAILOVER_THRESHOLD", "modules/playback-core/src/main/ets/OnlineTtsFlow.ets", 3, "3"),
]
for name, rel, expect, token in thresholds:
    m = re.search(name + r"(?::\s*[A-Za-z0-9_<>\[\]| ]+)?\s*=\s*(\d+)", read(rel))
    got = int(m.group(1)) if m else -1
    ok("%s 代码值=%d（期望 %d）" % (name, got, expect), got == expect, got)
    ok("constraints 写明 %s（%s）" % (name, token), token in constraints, token)

# 保活音量与淡入淡出：数值散在代码里，文档必须同时提到
ok("constraints 写明保活音量 0.001", "setVolume(0.001)" in constraints)
ok("line-counts 写明 5ms 淡入淡出", "5ms" in read("docs/architecture/line-counts.md"))

print("\n结果：%d/%d 通过，%d 失败" % (len(checks) - len(fails), len(checks), len(fails)))
sys.exit(1 if fails else 0)
