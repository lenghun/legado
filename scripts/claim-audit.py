#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""claim-audit.py — 对抗幻觉：把文档里声称的数字/路径/用例名逐条撞真实仓库。

为什么单独成脚本：doc-consistency 只核对 CLAIM_RULES 白名单里的少数声明，
散落在正文里的"610 条""11930 规则""881 行"没有任何机器检查（见 conventions §9.3-2 检查盲区）。
本脚本把已声明的可核对事实逐条实测，任何一条不符即 FAIL。

用法：python scripts/claim-audit.py        # 退出码 0 = 全部成立
"""
import json, os, re, subprocess, sys, io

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
    nums = [int(x) for x in re.findall(r"node UT \*{0,2}(\d{3})", read(f))]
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
    real = lines("entry/src/main/ets/" + rel)
    checked_rows += 1
    if int(stated) != real:
        bad_rows.append("%s 文档=%s 实测=%d" % (rel, stated, real))
ok("line-counts 全部 %d 行与实测一致" % checked_rows, not bad_rows, "; ".join(bad_rows[:3]))

# 4) 索引 ↔ 文件
idx = read("docs/README.md")
listed = [l.split("|")[1].strip() for l in idx.split("\n")
          if l.startswith("| ") and l.count("|") >= 6]
listed = [p for p in listed if p.startswith(("docs/", "_briefs/", "scripts/", "tests/", "AGENTS", "README", "PRIVACY", "SECURITY"))]
missing = [p for p in listed if not os.path.exists(os.path.join(ROOT, p))]
ok("索引列出 %d 个路径全部存在" % len(listed), not missing, ",".join(missing[:3]))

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

print("\n结果：%d/%d 通过，%d 失败" % (len(checks) - len(fails), len(checks), len(fails)))
sys.exit(1 if fails else 0)
