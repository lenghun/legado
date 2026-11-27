#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""doc-consistency-check.py — 文档-代码一致性校验（纯 Python 解析）

由 scripts/consistency-check.sh 调用（pre-commit 门禁入口，.git/hooks/pre-commit 77-88 行）。

为什么要重写
------------
旧版 consistency-check.sh 全程依赖 `grep -P`。在 MSYS / C locale 下 `grep -P` 直接报
    grep: -P supports only unibyte and UTF-8 locales
且脚本用 `if ! echo ... | grep -qP ...` 吞掉了失败退出码，导致 [1/3] 一条都没解析、
[2/3] 取不到文档数、却仍然输出「✓ 一致性校验通过」并 exit 0 —— 假绿。
本脚本用 Python 解析替代 grep -P，并为每项检查加「空转自检」：
任一检查的解析结果为 0 条 → FAIL（不再 PASS）。

口径（计划 D4 决策 b：双口径并列，永不混称）
--------------------------------------------
- node UT：`node tests/node/run.mjs` 末行 `Total: N` 为**唯一权威数字**。
- 设备 UT：entry/src/ohosTest/ets/test/Ability.test.ets 的 it() 计数，**单列**，只用于和
  明确标注 ohosTest / 设备 UT 的文档声明对账，**永不与 node UT 混称**。

退出码
------
0 = 全部一致；1 = 有不一致 / 有检查空转 / 无法取证（node 未装、UT 跑不起来等）。
本脚本不存在「跳过检查」的开关：拿不到数据一律判 FAIL。

演练用数据源覆盖（只换数据源，不能关检查；见 docs/reports/文档门禁演练记录-2026-11-03.md）
--------------------------------------------------------------------------------
DOC_GATE_CONSTRAINTS_FILE  行数表 md 路径
DOC_GATE_DEVICE_UT_FILE    设备 UT 源文件路径
DOC_GATE_USECASES_DIR      用例文档目录
"""

import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

RED = "\033[0;31m"
GREEN = "\033[0;32m"
YELLOW = "\033[0;33m"
NC = "\033[0m"

# 行数表候选数据源（按顺序找「第一个存在且**真能解析出行数表行**的」）
# T2 已把唯一权威迁到 docs/architecture/line-counts.md；docs/analysis/02-架构约束.md 被指针化，
# 行数表已清空 —— 只按「文件存在」选源会选到空表，误判空转 FAIL。故：空表不算选中，继续往后找，
# 只有「全部候选都解析 0 条」才判空转 FAIL（防假绿的核心不放松）。
CONSTRAINTS_CANDIDATES = [
    "docs/architecture/line-counts.md",
    "docs/architecture/modules.md",
    "docs/analysis/02-架构约束.md",
]

DEVICE_UT_FILE = "entry/src/ohosTest/ets/test/Ability.test.ets"
USECASE_DIR = "docs/usecases"

NODE_UT_CMD = ["node", "tests/node/run.mjs"]
NODE_UT_TIMEOUT = 300

ETS_PREFIXES = [
    "entry/src/main/ets/",
    "entry/src/main/ets/common/",
    "entry/src/main/ets/pages/",
    "entry/src/main/ets/pages/components/",
    "entry/src/main/ets/entryability/",
]

# 用例文档 ↔ 源码 抽查的纯函数（沿用旧脚本清单，覆盖被重命名/拆分的高风险项）
CHECK_FUNCTIONS = [
    "paginate",
    "shouldAdvanceOnComplete",
    "getNextReadingTarget",
    "sleepTimerNextState",
    "findChapterByName",
    "getMatchType",
    "sortResults",
    "makeSearchKey",
    "parseChapters",
    "findChapterHeadings",
    "splitTextIntoChunks",
    "hardSplit",
    "parseSourceCode",
    "verifyAndLoadChapters",
    "createAudiobookRenderer",
    "shouldStopBackground",
    "stopButtonAction",
    "applyRule",
    "selectNodes",
    "decideEmptyChapterAction",
    "fullUrl",
]

# 文档测试数声明的解析规则：(文件, 正则, 口径, 说明)
# 口径取值：node = node UT（对 node 实测）/ device = 设备 UT（对 it() 实测）/ ambiguous = 未标注口径
CLAIM_RULES = [
    ("README.md", r"(\d+)\s*用例全绿", "node", "「N用例全绿」写作 node UT"),
    ("README.md", r"Node UT[^\n]*?(\d+)\s*用例", "node", "「Node UT ... N用例」"),
    ("README.md", r"(\d+)\s*项\s*ohosTest", "device", "「N 项 ohosTest」"),
    ("README.md", r"ohosTest[^\n]*?(\d+)\s*项", "device", "「ohosTest ... N 项」"),
    ("AGENTS.md", r"UT\W{0,3}[：:]\s*(\d+)\s*/\s*(\d+)", "node", "「UT: N/N 全绿」"),
    ("AGENTS.md", r"(\d+)\s*项\s*ohosTest", "device", "「N 项 ohosTest」"),
    ("PROGRESS.md", r"ohosTest\s*自动化测试\s*[（(]\s*(\d+)\s*项", "device", "「ohosTest 自动化测试 (N 项」"),
    ("PROGRESS.md", r"(\d+)\s*项全绿", "ambiguous", "「N 项全绿」未标注口径"),
]


class Report:
    def __init__(self):
        self.errors = []
        self.warnings = []
        self.counters = {}

    def error(self, section, msg):
        self.errors.append(f"[{section}] {msg}")

    def warn(self, section, msg):
        self.warnings.append(f"[{section}] {msg}")

    def count(self, key, n):
        self.counters[key] = n


def read_text(path):
    """按 UTF-8 读取；读不到返回 None（由调用方判 FAIL，不静默跳过）。"""
    try:
        return Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None


def rel(path):
    try:
        return str(Path(path).resolve().relative_to(ROOT)).replace("\\", "/")
    except ValueError:
        return str(path).replace("\\", "/")


def wc_lines(text):
    """与 `wc -l` 同语义：只数换行符（文档行数表的口径来源就是 wc -l）。
    文件末尾无换行时不多算 1，否则会与既有文档数字系统性差 1。"""
    if not text:
        return 0
    return text.count("\n")


def strip_cell(cell):
    cell = cell.strip()
    cell = cell.replace("**", "").replace("`", "")
    for mark in ("✅", "⚠️", "⚠", "❌", "🟡"):
        cell = cell.replace(mark, "")
    return cell.strip()


def build_ets_index():
    """basename -> [相对路径]，兜底用（前缀命中优先）。entry 与 HAR 都纳入。"""
    index = {}
    bases = [ROOT / "entry" / "src" / "main" / "ets"]
    modules_dir = ROOT / "modules"
    if modules_dir.is_dir():
        bases.extend(sorted(modules_dir.glob("*/src/main/ets")))
        for idx in sorted(modules_dir.glob("*/Index.ets")):
            index.setdefault(idx.name, []).append(str(idx))
    for base in bases:
        if not base.is_dir():
            continue
        for dirpath, _dirnames, filenames in os.walk(base):
            for name in filenames:
                if name.endswith(".ets"):
                    index.setdefault(name, []).append(str(Path(dirpath) / name))
    return index


def resolve_ets(filename, ets_index):
    direct = ROOT / filename
    if direct.is_file():
        return direct
    for prefix in ETS_PREFIXES:
        cand = ROOT / (prefix + filename)
        if cand.is_file():
            return cand
    hits = ets_index.get(Path(filename).name, [])
    if len(hits) == 1:
        return Path(hits[0])
    if len(hits) > 1:
        return Path(hits[0])
    return None


# ─── 1. 行数表 vs 实际行数 ─────────────────────────────────────────────

def collect_line_rows(text):
    """从一份文档里收集「| 文件 | 说明 | 上限 | 实际 |」行。

    返回 [{lineno, filename, raw, doc_lines, damage}]；damage 非 None 表示该行损坏。
    「有行」= 有 .ets 文件名出现在第一列，但行数缺失/不可解析 —— 这类行算「存在」，
    这样选源时不会把一个只有坏表的文件误判成「空表」。
    """
    rows = []
    for lineno, line in enumerate(text.splitlines(), 1):
        if ".ets" not in line or not line.lstrip().startswith("|"):
            continue
        cells = line.strip().strip("|").split("|")
        if not cells:
            continue
        filename = strip_cell(cells[0])
        if not filename.endswith(".ets"):
            continue
        if len(cells) < 4:
            rows.append({
                "lineno": lineno,
                "filename": filename,
                "raw": line.strip(),
                "doc_lines": None,
                "damage": f"表行结构损坏（期望 4 列: 文件|说明|上限|实际，实得 {len(cells)} 列）",
            })
            continue
        actual_cell = strip_cell(cells[-1])
        m = re.fullmatch(r"(\d+)", actual_cell.replace(" ", ""))
        if not m:
            rows.append({
                "lineno": lineno,
                "filename": filename,
                "raw": line.strip(),
                "doc_lines": None,
                "damage": f"行数不可解析（末列={actual_cell!r}）",
            })
            continue
        rows.append({
            "lineno": lineno,
            "filename": filename,
            "raw": line.strip(),
            "doc_lines": int(m.group(1)),
            "damage": None,
        })
    return rows


def check_line_table(rep):
    section = "1/3"
    override = os.environ.get("DOC_GATE_CONSTRAINTS_FILE")
    if override:
        candidates = [(override, Path(override))]
    else:
        candidates = [(c, ROOT / c) for c in CONSTRAINTS_CANDIDATES]

    # 选源：第一个「存在且真能解析出表行」的候选（空表不算选中，继续往后找）
    chosen = None
    skipped = []
    for label, path in candidates:
        shown = rel(path) if path.is_absolute() else label
        if not path.is_file():
            skipped.append(f"{shown}（不存在）")
            continue
        text = read_text(path)
        if text is None:
            skipped.append(f"{shown}（不可读）")
            continue
        rows = collect_line_rows(text)
        if not rows:
            skipped.append(f"{shown}（0 条行数表行）")
            continue
        chosen = (shown, path, rows)
        break

    if chosen is None:
        rep.error(
            section,
            "空转自检：行数表解析结果为 0 条 —— 所有候选数据源都没有 | 文件 | 说明 | 上限 | 实际 | 行。"
            "候选: " + "；".join(skipped),
        )
        rep.count("rows_checked", 0)
        return

    shown, source, rows = chosen
    print(f"  数据源: {shown}")
    for s in skipped:
        print(f"  （跳过）{s}")

    ets_index = build_ets_index()
    checked = matched = damaged = 0
    for row in rows:
        if row["damage"]:
            damaged += 1
            rep.error(section, f"{shown}:{row['lineno']} {row['damage']}: {row['raw']}")
            continue
        doc_lines = row["doc_lines"]
        filename = row["filename"]
        matched += 1

        filepath = resolve_ets(filename, ets_index)
        if filepath is None:
            # 2026-11-25：从 warning 改为 error。行数表登记了不存在的文件 = 文档落后于代码，
            # 必须与删文件同一次提交修掉（否则行数门禁对该文件永远失效）。
            rep.error(section, f"文件不存在（文档登记 {doc_lines} 行）: {filename}  ← {shown}:{row['lineno']}")
            continue

        actual_text = read_text(filepath)
        if actual_text is None:
            rep.error(section, f"源码不可读: {rel(filepath)}")
            continue
        actual_lines = wc_lines(actual_text)
        checked += 1
        if doc_lines == actual_lines:
            print(f"  {GREEN}✓{NC} {filename}: {actual_lines}行")
        else:
            rep.error(section, f"{filename}: 文档={doc_lines} 实际={actual_lines} 差={actual_lines - doc_lines:+d}")

    print(f"  解析: 命中表行 {matched + damaged} 条（可对账 {matched} / 损坏 {damaged}）")
    rep.count("rows_checked", checked)
    if matched + damaged == 0:
        rep.error(section, "空转自检：行数表解析结果为 0 条 —— 没有解析到任何 | 文件 | 说明 | 上限 | 实际 | 行")
    elif checked == 0:
        rep.error(section, "空转自检：行数表命中但 0 条能与真实文件对账（全部文件不存在或不可读）")


# ─── 2. 测试数（node UT 权威 + 设备 UT 单列）────────────────────────────

def measure_node_ut(rep, section):
    """跑 node tests/node/run.mjs，取末行 Total: N。拿不到 → FAIL。"""
    try:
        proc = subprocess.run(
            NODE_UT_CMD,
            cwd=str(ROOT),
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=NODE_UT_TIMEOUT,
        )
    except FileNotFoundError:
        rep.error(section, "无法运行 node（命令不存在）——无法取得 node UT 权威数字")
        return None
    except subprocess.TimeoutExpired:
        rep.error(section, f"node UT 超时（>{NODE_UT_TIMEOUT}s）——无法取得权威数字")
        return None

    out = (proc.stdout or "") + "\n" + (proc.stderr or "")
    hits = re.findall(r"Total:\s*(\d+)\s+PASS:\s*(\d+)\s+FAIL:\s*(\d+)", out)
    if not hits:
        rep.error(
            section,
            f"node UT 输出中未找到 Total 行（exit={proc.returncode}）——无法取得权威数字",
        )
        return None
    total, passed, failed = (int(x) for x in hits[-1])
    print(f"  node UT 实测（唯一权威）: Total={total} PASS={passed} FAIL={failed}")
    if proc.returncode != 0 or failed != 0:
        rep.error(section, f"node UT 未全绿: exit={proc.returncode} FAIL={failed}")
    if total != passed:
        rep.error(section, f"node UT 口径异常: Total={total} ≠ PASS={passed}")
    return total


def measure_device_ut(rep, section):
    """ohosTest 静态 it() 计数，单列，永不作权威。"""
    path = ROOT / os.environ.get("DOC_GATE_DEVICE_UT_FILE", DEVICE_UT_FILE)
    text = read_text(path)
    if text is None:
        rep.error(section, f"设备 UT 源文件不存在/不可读: {rel(path)}")
        return None, None
    its = len(re.findall(r"^\s*it\(", text, re.MULTILINE))
    descs = len(re.findall(r"describe\(", text))
    print(
        f"  设备 UT（单列，仅用于对账，不作权威）: {rel(path)} it()={its} describe={descs}"
    )
    if its == 0:
        rep.error(section, f"空转自检：设备 UT 解析结果为 0 条 it() —— {rel(path)}")
    return its, descs


def check_test_counts(rep):
    section = "2/3"
    node_ut = measure_node_ut(rep, section)
    device_ut, _descs = measure_device_ut(rep, section)

    claims = 0
    by_caliber = {"node": 0, "device": 0, "ambiguous": 0}
    seen = set()
    for fname, pattern, caliber, note in CLAIM_RULES:
        text = read_text(ROOT / fname)
        if text is None:
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            for m in re.finditer(pattern, line):
                groups = [g for g in m.groups() if g]
                if not groups:
                    continue
                value = int(groups[0])
                key = (fname, lineno, value, caliber)
                if key in seen:  # 同一行被多条规则命中，只对账一次
                    continue
                seen.add(key)
                claims += 1
                by_caliber[caliber] += 1
                if len(groups) > 1 and int(groups[1]) != value:
                    rep.warn(
                        section,
                        f"{fname}:{lineno} 文档自相矛盾: {m.group(0).strip()}（左 {value} ≠ 右 {groups[1]}）",
                    )
                if caliber == "node":
                    if node_ut is None:
                        rep.error(section, f"{fname}:{lineno} 文档声明 node UT={value}，但无法取得实测数")
                    elif value != node_ut:
                        rep.error(
                            section,
                            f"{fname}:{lineno} node UT 口径不一致: 文档={value} 实测={node_ut}（{note}）",
                        )
                    else:
                        print(f"  {GREEN}✓{NC} {fname}:{lineno} node UT={value}")
                elif caliber == "device":
                    if device_ut is None:
                        rep.error(section, f"{fname}:{lineno} 文档声明设备 UT={value}，但无法取得实测数")
                    elif value != device_ut:
                        rep.error(
                            section,
                            f"{fname}:{lineno} 设备 UT 口径不一致: 文档={value} 实测={device_ut}（{note}）",
                        )
                    else:
                        print(f"  {GREEN}✓{NC} {fname}:{lineno} 设备 UT={value}")
                else:
                    hint = f"（node 实测={node_ut}, 设备实测={device_ut}）" if node_ut is not None else ""
                    rep.warn(section, f"{fname}:{lineno} 「{m.group(0).strip()}」未标注口径（node UT / 设备 UT）{hint}")

    print(
        f"  解析: 文档测试数声明 {claims} 条（node 口径 {by_caliber['node']} / 设备口径 {by_caliber['device']} / 未标注 {by_caliber['ambiguous']}）"
    )
    rep.count("claims_checked", claims)
    if claims == 0:
        rep.error(section, "空转自检：文档测试数声明解析结果为 0 条 —— 正则与文档现状不匹配")


# ─── 3. 用例代码追溯 vs 实际函数（抽查）────────────────────────────────

def check_code_trace(rep):
    section = "3/3"
    usecase_dir = ROOT / os.environ.get("DOC_GATE_USECASES_DIR", USECASE_DIR)
    source_dir = ROOT / "entry" / "src" / "main" / "ets"
    if not usecase_dir.is_dir():
        rep.error(section, f"用例目录不存在: {rel(usecase_dir)}")
        rep.count("funcs_checked", 0)
        return
    if not source_dir.is_dir():
        rep.error(section, f"源码目录不存在: {rel(source_dir)}")
        rep.count("funcs_checked", 0)
        return

    doc_files = [p for p in usecase_dir.glob("*.md")]
    src_files = [p for p in source_dir.rglob("*.ets")]
    modules_dir = ROOT / "modules"
    if modules_dir.is_dir():
        for base in sorted(modules_dir.glob("*/src/main/ets")):
            src_files.extend(base.rglob("*.ets"))
    doc_blobs = {}
    for p in doc_files:
        t = read_text(p)
        if t:
            doc_blobs[p] = t
    src_blobs = {}
    for p in src_files:
        t = read_text(p)
        if t:
            src_blobs[p] = t

    checked = 0
    code_only = []
    for func in CHECK_FUNCTIONS:
        in_docs = [p.name for p, t in doc_blobs.items() if func in t]
        in_code = [p.name for p, t in src_blobs.items() if f"function {func}" in t or f"{func}(" in t]
        if in_docs and not in_code:
            rep.error(section, f"{func}: 用例文档引用但源码中不存在")
            checked += 1
        elif in_docs and in_code:
            print(f"  {GREEN}✓{NC} {func}: 用例({len(in_docs)}文件) ↔ 源码({len(in_code)}文件)")
            checked += 1
        elif in_code and not in_docs:
            code_only.append(func)

    if code_only:
        rep.warn(
            section,
            f"源码存在但无用例文档引用（{len(code_only)}/{len(CHECK_FUNCTIONS)}）: " + ", ".join(code_only),
        )

    print(f"  解析: 抽查 {len(CHECK_FUNCTIONS)} 个函数，{len(doc_files)} 份用例文档 / {len(src_files)} 个 .ets")
    rep.count("funcs_checked", checked)
    if checked == 0:
        rep.error(
            section,
            "空转自检：20 个抽查函数在用例文档中命中 0 个 —— 用例文档与抽查清单脱钩（疑似工具自身失效）",
        )


def main():
    # Windows 控制台默认 cp936 打不出 ✓/✗ 会直接 UnicodeEncodeError 崩掉门禁
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

    print("=== 文档-代码一致性校验（Python 解析，无 grep -P 依赖）===")
    print("")

    rep = Report()

    print("[1/3] 行数表 vs 实际行数")
    check_line_table(rep)
    print("")

    print("[2/3] 测试数（权威口径 = node UT 实测；设备 UT 单列）")
    check_test_counts(rep)
    print("")

    print("[3/3] 用例代码追溯 vs 实际函数（抽查）")
    check_code_trace(rep)
    print("")

    print("=== 汇总 ===")
    if rep.warnings:
        print(f"警告 ({len(rep.warnings)}):")
        for w in rep.warnings:
            print(f"  {YELLOW}⚠{NC} {w}")
    if rep.errors:
        print(f"错误 ({len(rep.errors)}):")
        for e in rep.errors:
            print(f"  {RED}✗{NC} {e}")

    for key in ("rows_checked", "claims_checked", "funcs_checked"):
        print(f"  自检[{key}] = {rep.counters.get(key, 0)}")

    print(f"错误: {len(rep.errors)}  警告: {len(rep.warnings)}")
    if rep.errors:
        print(f"{RED}✗ 一致性校验失败 — 修复不一致项后重试{NC}")
        return 1
    print(f"{GREEN}✓ 一致性校验通过{NC}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
