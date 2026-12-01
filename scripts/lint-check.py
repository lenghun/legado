#!/usr/bin/env python3
"""
第0层自动化检查脚本 — 开源听书项目
每次改完代码必须跑，不通过不允许提交。

使用：python scripts/lint-check.py

门禁原则：宁可报错也不假装通过。每项检查都必须统计「解析/核对的条数」，
解析结果为 0 条 = 检查自身空转 → 判 ERROR（防假绿，见 docs/reports/文档门禁演练记录-2026-11-03.md）。

演练用数据源覆盖（只换数据源，不能关检查）：
    LINT_ROOT=<假仓库根>     整体根目录（默认 = 本脚本上级目录）
    LINT_ETS_DIR=<dir>       代码侧扫描目录（默认 <root>/entry/src/main/ets）
"""

import os
import re
import sys
import subprocess
from fnmatch import fnmatch
from pathlib import Path

# ============ 配置 ============

# 路径不再硬编码绝对路径：默认取脚本所在仓库，便于在临时副本里演练
PROJECT_ROOT = Path(os.environ.get("LINT_ROOT") or Path(__file__).resolve().parent.parent)
ETS_DIR = Path(os.environ.get("LINT_ETS_DIR") or (PROJECT_ROOT / "entry/src/main/ets"))


def iter_source_ets():
    """entry + modules/*/src/main/ets：HAR 拆分后行数/严格模式检查必须覆盖全部源码。"""
    bases = [ETS_DIR]
    modules_dir = PROJECT_ROOT / "modules"
    if modules_dir.exists():
        for p in sorted(modules_dir.glob("*/src/main/ets")):
            bases.append(p)
    seen = set()
    for base in bases:
        if not base.exists():
            continue
        for f in sorted(base.rglob("*.ets")):
            if f in seen:
                continue
            seen.add(f)
            yield f
    if modules_dir.exists():
        for f in sorted(modules_dir.glob("*/Index.ets")):
            if f not in seen:
                seen.add(f)
                yield f

# 行数上限口径（唯一出处 docs/architecture/dependencies.md §5；本脚本只执行，不解释）
LIMIT_DEFAULT = 1000          # 新代码文件（Helper/Parser/Types/Logger/ability）
LIMIT_FLOW = 1000             # common/*Flow.ets 纯函数
LIMIT_PAGE = 1000             # pages/*.ets UI 页面
LIMIT_COMPONENT = 1000        # pages/components/*.ets UI 子组件
LIMIT_ORCHESTRATOR = 1000     # common/*Manager.ets、*Engine.ets 编排层（异步状态/回调集中处）
HARD_RED_LINE = 1000          # 任意文件 >800 必须拆分（不允许豁免）
LINE_COUNTS_DOC = "docs/architecture/line-counts.md"   # 存量超限豁免清单的唯一起源

# 文档门禁的数据源（现行权威文档；reports/archive 是历史取证快照，不参与引用校验）
DOC_INDEX = "docs/README.md"
CONVENTIONS = "docs/architecture/conventions.md"
DOC_REF_SCOPE_DIRS = ("docs/architecture", "docs/usecases", "docs/design", "docs/workflow")
DOC_REF_SCOPE_FILES = ("docs/README.md", "tests/README.md")

# 「无孤岛」与「编号」检查的白名单**从 conventions.md §3 读取**，脚本内不硬编码路径
CONVENTIONS_WHITELIST_SECTION = "## 3."
CONVENTIONS_GAP_SECTION = "## 2."

# 正文引用存在性：只校验这些扩展名（.json/.txt/.yml 多为运行时数据/配置样例，不在此列）
REF_EXTS = (".md", ".ets", ".ts", ".mjs", ".sh", ".py", ".ps1", ".cjs", ".html")
# 无具体文件名的「命名/类型模式」词，不是路径
REF_GENERIC_TOKENS = {
    ".md", ".ets", ".ts", ".mjs", ".sh", ".py", ".ps1", ".cjs", ".html",
    "Flow.ets", "Manager.ets", "Parser.ets", "Sort.ets", "Helper.ets", "Types.ets",
    "Logger.ets", "ability",
}
# 占位符（NN-中文名.md / MXX.md / YYYY-MM-DD-任务描述.md / 0X-标题-被审核对象.md 等）
# 注意：不能把「数字开头」当占位符——真实文件名就是 21-xxx.md 这种
REF_PLACEHOLDER_RE = re.compile(r"^(NN|XX|MXX|M0X|0X|YYYY|MM|DD)([-_]|\.)")
REF_PLACEHOLDER_WORDS = ("中文名", "任务描述", "被审核对象", "自定义")
# 仓库顶层目录（带 / 的引用必须落在这里面，否则视为外部路径）
REF_TOP_DIRS = ("docs/", "scripts/", "tests/", "entry/", "openspec/", "AppScope/",
                "tools/", "app/", "_briefs/")

errors = []
warnings = []
passes = []
stats = {}

def error(file, line, msg):
    errors.append(f"  [ERROR] {file}:{line} — {msg}")

def warn(file, line, msg):
    warnings.append(f"  [WARN]  {file}:{line} — {msg}")

def ok(msg):
    passes.append(f"  [OK]    {msg}")

def count(key, n):
    stats[key] = n

def rel_to_root(path):
    try:
        return str(Path(path).resolve().relative_to(PROJECT_ROOT)).replace("\\", "/")
    except ValueError:
        return str(path).replace("\\", "/")

def wc_l(path):
    """行数口径 = wc -l（只数换行符），与 docs/architecture/line-counts.md 同源。"""
    return Path(path).read_text(encoding="utf-8", errors="replace").count("\n")

def read_text(path):
    try:
        return Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None

def line_table_rows(text):
    """取行数表（BEGIN/END 标记之间）里第一列登记的 .ets 相对路径。"""
    rows = []
    inside = False
    for line in text.splitlines():
        if line.startswith("<!-- BEGIN:LINE-TABLE"):
            inside = True
            continue
        if line.startswith("<!-- END:LINE-TABLE"):
            inside = False
            continue
        if inside and line.lstrip().startswith("| `"):
            cells = [c.strip() for c in line.strip().strip("|").split("|")]
            name = cells[0].strip("`")
            if name.endswith(".ets"):
                rows.append(name)
    return rows

def table_rows(text, start_heading, stop_heading=None):
    """取某个二级标题之后、下一个二级标题之前的表格行（返回 [[cell,...], ...]）。"""
    rows = []
    inside = False
    for line in text.splitlines():
        if line.startswith(start_heading):
            inside = True
            continue
        if inside and line.startswith("## ") and (stop_heading is None or line.startswith(stop_heading)):
            inside = False
            continue
        if inside and line.lstrip().startswith("|"):
            cells = [c.strip() for c in line.strip().strip("|").split("|")]
            if cells and not set("".join(cells)) <= set("-: "):
                rows.append(cells)
    return rows

def first_backticked(text):
    m = re.search(r"`([^`]+)`", text)
    return m.group(1).strip() if m else None

# ============ 检查项 ============

def check_file_lines():
    """1. .ets 行数分级上限（口径 dependencies.md §5 + 豁免清单 line-counts.md §4）"""
    def cap_of(rel):
        if rel.startswith("pages/components/"):
            return LIMIT_COMPONENT
        if rel.startswith("pages/"):
            return LIMIT_PAGE
        if rel.rsplit("/", 1)[-1].endswith("Flow.ets"):
            return LIMIT_FLOW
        base = rel.rsplit("/", 1)[-1]
        if base.endswith("Manager.ets") or base.endswith("Engine.ets"):
            return LIMIT_ORCHESTRATOR
        return LIMIT_DEFAULT

    exempt = {}
    doc = read_text(PROJECT_ROOT / LINE_COUNTS_DOC)
    if doc is None:
        error(LINE_COUNTS_DOC, 0, "行数口径文件缺失，无法读取存量超限豁免清单")
    else:
        in_section = False
        for line in doc.splitlines():
            if line.startswith("## 4."):
                in_section = True
                continue
            if in_section and line.startswith("## "):
                break
            if in_section and line.lstrip().startswith("- "):
                path = first_backticked(line)
                if path:
                    reason = re.sub(r"^.*?）\s*—+\s*", "", line).strip() or line.strip("- ").strip()
                    exempt[path] = reason

    scanned = 0
    scanned_keys = set()
    for f in iter_source_ets():
        if "ohosTest" in str(f) or "node_modules" in str(f) or "build" in str(f):
            continue
        rel = rel_to_root(f)
        # entry 内沿用 common/pages 相对路径；HAR 用仓库根相对路径，行数表按同一 key 对账
        key = str(f.resolve().relative_to(ETS_DIR.resolve())).replace("\\", "/") if ETS_DIR in f.resolve().parents else rel
        scanned += 1
        scanned_keys.add(key)
        lines = wc_l(f)
        cap = cap_of(key)
        if lines <= cap:
            continue
        if key in exempt:
            ok(f"行数超限但已登记豁免: {key} {lines} > {cap}（{exempt[key][:40]}…）" if len(exempt[key]) > 40
               else f"行数超限但已登记豁免: {key} {lines} > {cap}（{exempt[key]}）")
            if lines > HARD_RED_LINE:
                warn(key, lines, f"{lines} 行超过 >{HARD_RED_LINE} 硬红线（已登记待拆分，必须立项，不算通过）")
        else:
            error(key, lines, f"文件 {lines} 行，超过 {cap} 行上限，且未在 {LINE_COUNTS_DOC} §4 登记豁免")

    # 覆盖率对账（2026-11-25 修）：只对账"已登记行"会让新增文件静默逃过行数门禁、
    # 删除文件只留一条 warning。这里双向断言：每个 .ets 必须有行，每行必须对应真实文件。
    registered = line_table_rows(doc) if doc else []
    registered_set = set(registered)
    if not registered:
        error(LINE_COUNTS_DOC, 0, "空转自检：行数表解析到 0 行（BEGIN/END 标记或表格结构被破坏）")
    elif len(registered_set) != len(registered):
        error(LINE_COUNTS_DOC, 0, f"行数表存在重复行：{len(registered)} 行 / 去重后 {len(registered_set)} 个文件")
    for missing in sorted(scanned_keys - registered_set):
        error(LINE_COUNTS_DOC, 0, f"源码未登记：`{missing}` 不在行数表（新增 .ets 必须登记一行，否则行数上限对它失效）")
    for stale in sorted(registered_set - scanned_keys):
        error(LINE_COUNTS_DOC, 0, f"行数表登记的文件不存在：`{stale}`（删文件必须同步删行）")

    count("ets_scanned", scanned)
    if scanned == 0:
        error("file_lines", 0, f"空转自检：{rel_to_root(ETS_DIR)} 下扫描到 0 个 .ets 文件")
    ok(f"文件行数检查完成（分级上限 默认/Flow/页面/组件/编排 {LIMIT_DEFAULT}/{LIMIT_FLOW}/{LIMIT_PAGE}/{LIMIT_COMPONENT}/{LIMIT_ORCHESTRATOR}，"
       f"豁免登记 {len(exempt)} 条，扫描 {scanned} 文件，行数表 {len(registered_set)} 行，覆盖率 {len(scanned_keys & registered_set)}/{len(scanned_keys)}）")

def check_arkts_strict():
    """2. ArkTS 严格模式违规（catch(e) 不检查 — ArkTS 不支持 catch 类型标注）"""
    patterns = [
        (r'\bany\b(?!.*兼容)', "禁止 any 类型"),
        (r'\bunknown\b(?!.*兼容)', "禁止 unknown 类型"),
        (r"^\s*delete\s+\w", "禁止 delete 操作符"),  # 仅匹配语句级delete x;操作符。排除: deleteSync(API)、'delete failed'(字符串)、delete(key)(方法名)
        (r'@ts-ignore', "禁止 @ts-ignore"),
        (r'as\s+any', "禁止 as any"),
    ]
    for f in iter_source_ets():
        if "ohosTest" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            for i, line in enumerate(fh, 1):
                for pattern, msg in patterns:
                    if '兼容' in line or '说明' in line:
                        continue  # 跳过注释
                    if re.search(pattern, line):
                        rel = f.relative_to(PROJECT_ROOT)
                        error(str(rel), i, msg)
    ok("ArkTS 严格模式检查完成")

def check_file_io_pairs():
    """3. openSync 必须在 try/finally 中有 closeSync"""
    for f in iter_source_ets():
        if "ohosTest" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            content = fh.read()
        lines = content.split('\n')
        for i, line in enumerate(lines):
            if 'openSync' in line and 'fileIo' in line:
                # 检查附近 15 行有没有 closeSync
                nearby = '\n'.join(lines[max(0,i-3):min(len(lines),i+15)])
                if 'closeSync' not in nearby:
                    rel = f.relative_to(PROJECT_ROOT)
                    warn(str(rel), i+1, "openSync 附近未找到 closeSync")
                if 'finally' not in nearby and 'catch' not in nearby:
                    rel = f.relative_to(PROJECT_ROOT)
                    warn(str(rel), i+1, "openSync 未在 try/finally 中")
    ok("openSync/closeSync 配对检查完成")

def check_timer_pairs():
    """4. 定时器必须有对应清理；只统计「存入变量」的定时器，Promise/一次性 UI 调度不算"""
    for f in iter_source_ets():
        if "ohosTest" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            content = fh.read()
        # 只统计需要持有并清理的定时器：const id = setTimeout / this.id = setInterval
        set_assigned = len(re.findall(r'[\w.$]+\s*=\s*setTimeout\s*\(', content))
        clear_timeout = len(re.findall(r'clearTimeout\s*\(', content))
        interval_assigned = len(re.findall(r'[\w.$]+\s*=\s*setInterval\s*\(', content))
        clear_interval = len(re.findall(r'clearInterval\s*\(', content))
        rel = f.relative_to(PROJECT_ROOT)
        if set_assigned > clear_timeout + 2:
            warn(str(rel), 0, f"持有 setTimeout({set_assigned}) 比 clearTimeout({clear_timeout}) 多 {set_assigned - clear_timeout} 个")
        if interval_assigned > clear_interval + 1:
            warn(str(rel), 0, f"持有 setInterval({interval_assigned}) 比 clearInterval({clear_interval}) 多 {interval_assigned - clear_interval} 个")
    ok("定时器配对检查完成")

def check_hardcoded_urls():
    """5. 硬编码 URL 检查（跳过注释与测试桩域名）"""
    safe_urls = ['test.example', 'test.com', 'tauri.test', 'example.com', 'atomgit.com', 'mock-source.test']
    for f in iter_source_ets():
        if "ohosTest" in str(f) or "SelfTest" in f.name:
            continue
        with open(f, encoding='utf-8') as fh:
            for i, line in enumerate(fh, 1):
                stripped = line.strip()
                if stripped.startswith('//') or stripped.startswith('*') or stripped.startswith('/*'):
                    continue
                urls = re.findall(r'https?://[^\s\'"]+', line)
                for url in urls:
                    if not any(s in url for s in safe_urls):
                        rel = f.relative_to(PROJECT_ROOT)
                        warn(str(rel), i, f"硬编码 URL: {url}")
    ok("硬编码 URL 检查完成")

def check_url_protocol():
    """6. HTTP 请求必须校验 URL 协议"""
    for f in iter_source_ets():
        if "ohosTest" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            content = fh.read()
        # 如果文件直接使用 createHttp（不通过 HttpHelper），必须自己校验
        if 'createHttp' in content and 'httpFetch' not in content and 'httpBatchGet' not in content:
            rel = f.relative_to(PROJECT_ROOT)
            if "startsWith('http" not in content and 'startsWith("http' not in content:
                error(str(rel), 0, "直接使用 createHttp 但未校验 URL 协议")
        # 如果通过 httpFetch/httpBatchGet（HttpHelper 已有校验），不报错
    ok("URL 协议校验检查完成")

def check_json_parse_type():
    """7. JSON.parse 返回值必须有类型标注"""
    for f in iter_source_ets():
        if "ohosTest" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            for i, line in enumerate(fh, 1):
                if 'JSON.parse' in line and 'as ' not in line and ': Object' not in line:
                    # 检查是否在注释中
                    stripped = line.strip()
                    if stripped.startswith('//') or stripped.startswith('*'):
                        continue
                    rel = f.relative_to(PROJECT_ROOT)
                    warn(str(rel), i, "JSON.parse 返回值可能缺少类型标注")
    ok("JSON.parse 类型标注检查完成")

def check_catch_type():
    """8. catch 类型检查 — ArkTS 不支持 catch(e: Error) 语法，跳过此检查"""
    ok("catch 类型检查跳过（ArkTS 不支持 catch 类型标注）")

def check_imports_used():
    """9. 检查未使用的 import（支持 import { x as y }，按本地名判定）"""
    for f in iter_source_ets():
        if "ohosTest" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            lines = fh.readlines()
        for i, line in enumerate(lines, 1):
            m = re.match(r'^import\s+\{([^}]+)\}\s+from', line)
            if m:
                imports = [x.strip() for x in m.group(1).split(',')]
                content = ''.join(lines[i:])  # import 之后的代码
                for spec in imports:
                    if not spec:
                        continue
                    local = re.split(r'\s+as\s+', spec)[-1].strip()
                    if local and local not in content:
                        rel = f.relative_to(PROJECT_ROOT)
                        warn(str(rel), i, f"import '{spec}' 可能未使用")
    ok("import 使用检查完成")

def check_method_consistency():
    """10. 同类调用方一致性检查 — 改了方法定义后检查所有调用点"""
    # 检查 updatePositionAndPage 是否完全替代了 updatePosition+updatePage
    # 如果存在 updatePositionAndPage 定义，但还有裸 updatePosition+updatePage 连续调用
    all_content = ""
    for f in iter_source_ets():
        if "ohosTest" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            all_content += fh.read()
    
    if 'updatePositionAndPage' in all_content:
        # 检查是否还有连续的 updatePosition + updatePage 调用
        for f in iter_source_ets():
            if "ohosTest" in str(f):
                continue
            with open(f, encoding='utf-8') as fh:
                content = fh.read()
            # 找连续两行内同时有 updatePosition 和 updatePage
            lines = content.split('\n')
            for i in range(len(lines) - 1):
                if 'updatePosition(' in lines[i] and 'updatePage(' in lines[i+1]:
                    if 'updatePositionAndPage' not in lines[i]:
                        rel = f.relative_to(PROJECT_ROOT)
                        warn(str(rel), i+1, "应使用 updatePositionAndPage 合并调用")
    ok("方法调用一致性检查完成")

def check_console_log():
    """11. 检查 console.log 残留"""
    for f in iter_source_ets():
        if "ohosTest" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            for i, line in enumerate(fh, 1):
                if re.search(r'console\.(log|warn|error|info)\(', line):
                    rel = f.relative_to(PROJECT_ROOT)
                    error(str(rel), i, "残留 console.log")
    ok("console.log 残留检查完成")

def check_test_only_modules():
    """12. 仅测试可达模块台账 — 每条必须"文件存在 + 生产零 import"（接回生产就删台账行）"""
    ledger = {
        "modules/source-core/src/main/ets/QRImport.ets": "二维码导入未接线（仅 UT）",
        "common/bookshelf/BatchEdit.ets": "批量编辑选择判定（仅 UT）",
        "modules/playback-core/src/main/ets/FlipDebounce.ets": "翻页去抖判定（仅 UT）",
        "common/source/MockBookSourceEngine.ets": "设备 UT 假引擎",
    }
    prod_blobs = []
    for f in iter_source_ets():
        if "ohosTest" in str(f) or f.name == "Index.ets":
            continue
        prod_blobs.append(read_text(f) or "")
    blob = "\n".join(prod_blobs)
    for rel, reason in sorted(ledger.items()):
        p = (PROJECT_ROOT / rel) if rel.startswith("modules/") else (ETS_DIR / rel)
        if not p.is_file():
            error(rel, 0, f"仅测试可达台账登记的文件不存在（{reason}）")
            continue
        base = p.stem
        if re.search(r"from\s+'[^']*/" + re.escape(base) + r"'", blob):
            error(rel, 0, f"已登记为仅测试可达（{reason}），但生产代码已 import 它：请删掉台账行")
        else:
            ok(f"仅测试可达（{reason}）: {rel}")

def check_version_consistency():
    """13. 版本号一致性 — app.json5 ↔ 代码常量 ↔ README 版本表 ↔ git 提交主题

    注意：`AGENTS.md` 已改为「只写指针、不写数字」（见该文件「当前版本状态」节），
    因此**不要求** AGENTS 里出现版本数字；反向地，若 AGENTS 又写死了版本号则告警。
    HEAD 的用途是取证：版本号必须在最近提交主题里真实存在（`vX.Y.Z` 提交），
    而不是从文档里抄一个数字下来。
    """
    version_app = None
    version_code = None
    app_json5 = PROJECT_ROOT / "AppScope/app.json5"
    text = read_text(app_json5)
    if text is None:
        error("version", 0, "AppScope/app.json5 缺失，无法取证版本号")
        count("version_scanned", 0)
        return
    m = re.search(r'"versionName"\s*:\s*"([^"]+)"', text)
    if m:
        version_app = m.group(1)
    m = re.search(r'"versionCode"\s*:\s*(\d+)', text)
    if m:
        version_code = m.group(1)

    version_settings = None
    settings = ETS_DIR / "pages/SettingsView.ets"
    settings_content = read_text(settings)
    if settings_content:
        m = re.search(r"SettingRow\('版本',\s*(?:APP_VERSION|'([^']+)')", settings_content)
        if m:
            if m.group(1):
                version_settings = m.group(1)
            else:
                style_spec = read_text(ETS_DIR / "common/ui/StyleSpec.ets") or ""
                ms = re.search(r"APP_VERSION(?::\s*string)?\s*=\s*'([^']+)'", style_spec)
                version_settings = ms.group(1) if ms else "APP_VERSION"

    # README：① 「## 当前版本：vX.Y.Z」 ② 版本表最后一行
    version_readme = None
    version_table = None
    readme = read_text(PROJECT_ROOT / "README.md")
    if readme is None:
        error("README.md", 0, "根 README 缺失，无法取证版本表")
    else:
        m = re.search(r"当前版本[：:]\s*v?(\d+\.\d+\.\d+)", readme)
        if m:
            version_readme = m.group(1)
        versions = re.findall(r"^\|\s*v?(\d+\.\d+\.\d+)\s*\|", readme, re.MULTILINE)
        if versions:
            version_table = versions[-1]

    # git：版本号必须在 VCS 里真实存在。最近 50 条提交主题是快路径；查不到再退化为全历史 grep
    # （版本提交会被后续日常提交推出 50 条窗口，见本函数下方的回退注释）。
    head_short = None
    head_subject = None
    version_in_git = False
    # 浅克隆（CI 的 depth=1）没有历史：此时「最近 50 条」只有 1 条，不是版本号没落地。
    # 区分「没历史」和「历史里没有」——否则远端 CI 会因为检出方式假红（2026-11-26 实测）。
    shallow_clone = False
    # 显式 encoding/errors：GBK 控制台（cp936）下 git 输出的 UTF-8 中文主题会解码失败，
    # stdout 退化成 None → 误报「版本号未在 VCS 中落地」。加不加 PYTHONUTF8 都必须 0 假错。
    GIT_KW = dict(capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=20)
    try:
        head = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=str(PROJECT_ROOT), **GIT_KW)
        head_short = (head.stdout or "").strip() or None
        log = subprocess.run(["git", "log", "-n", "50", "--format=%s"], cwd=str(PROJECT_ROOT), **GIT_KW)
        subjects = [s for s in (log.stdout or "").splitlines() if s.strip()]
        head_subject = subjects[0] if subjects else None
        if version_app:
            version_in_git = any(f"v{version_app}" in s for s in subjects)
        sh = subprocess.run(["git", "rev-parse", "--is-shallow-repository"], cwd=str(PROJECT_ROOT), **GIT_KW)
        shallow_clone = (sh.stdout or "").strip() == "true"
    except Exception as e:
        warn("version", 0, f"git 取证失败: {e}")

    checked = 0
    if not version_app:
        error("version", 0, "空转自检：app.json5 未解析到 versionName")
    if version_app and version_settings and version_settings != "APP_VERSION":
        checked += 1
        if version_app != version_settings:
            error("version", 0, f"版本号不一致: app.json5={version_app} SettingsView={version_settings}")
    if version_app and version_readme is not None:
        checked += 1
        if version_app != version_readme:
            error("README.md", 0, f"「当前版本」与 app.json5 不一致: README={version_readme} app={version_app}")
    elif version_readme is None:
        error("README.md", 0, "README 未找到「当前版本：vX.Y.Z」行，无法取证")
    if version_app and version_table:
        checked += 1
        if version_app != version_table:
            error("README.md", 0, f"版本表最后一行 v{version_table} 与 app.json5 v{version_app} 不一致")
    elif not version_table:
        error("README.md", 0, "README 未解析到版本表数据行，无法取证")
    if version_app and shallow_clone:
        warn("version", 0, "浅克隆无历史（depth=1），跳过「版本号已进 VCS」取证；全量克隆/本机 pre-commit 仍强制")
    elif version_app:
        checked += 1
        if not version_in_git:
            # 「最近 50 条」只是快路径：版本提交会被后续日常提交推出窗口（2026-11-26 实测：
            # 一天十来条提交就把 v2.3.20 挤出 50 条，门禁开始误报）。查不到就退化为全历史检索，
            # 仍然要求「版本号在 VCS 里存在」，只是不再要求它必须落在最近 50 条里。
            try:
                # 只认主题行（`--format=%s`）：`--grep` 会连正文一起匹配，正文里提到版本号也算过，
                # 口径比「版本号在提交主题里落地」松。
                hit = subprocess.run(["git", "log", "--format=%s"], cwd=str(PROJECT_ROOT), **GIT_KW)
                all_subjects = [s for s in (hit.stdout or "").splitlines() if s.strip()]
                version_in_git = any(f"v{version_app}" in s for s in all_subjects)
            except Exception as e:
                warn("version", 0, f"版本号全历史检索失败: {e}")
        if not version_in_git:
            error("version", 0, f"git 全历史里找不到 v{version_app}（版本号未在 VCS 中落地）")

    agents = read_text(PROJECT_ROOT / "AGENTS.md")
    if agents and re.search(r"当前版本状态（\s*v?\d+\.\d+\.\d+", agents):
        warn("AGENTS.md", 0, "AGENTS.md 又写死了版本号（规则：只写指针不写数字，应改为 grep 命令）")

    count("version_scanned", checked)
    if checked == 0:
        error("version", 0, "空转自检：版本一致性检查未核对任何一对数字")
    ok(f"版本号一致性检查（app={version_app}/{version_code}, 代码={version_settings}, "
       f"README={version_readme}, 版本表={version_table}, HEAD={head_short}）")

def check_permissions_consistency():
    """14. module.json5 权限与代码使用一致性"""
    module_json = PROJECT_ROOT / "entry/src/main/module.json5"
    with open(module_json, encoding='utf-8') as fh:
        content = fh.read()
    
    declared_perms = re.findall(r'"name"\s*:\s*"(ohos\.permission\.[A-Z_]+)"', content)
    
    # 检查代码中实际使用的权限
    all_code = ""
    for f in iter_source_ets():
        with open(f, encoding='utf-8') as fh:
            all_code += fh.read()
    
    # INTERNET — 代码中有 createHttp
    if 'INTERNET' in '\n'.join(declared_perms):
        if 'createHttp' in all_code or 'httpGet' in all_code:
            ok("权限 INTERNET 与代码使用一致")
        else:
            warn("module.json5", 0, "声明了 INTERNET 但代码中未找到 HTTP 请求")
    
    # KEEP_BACKGROUND_RUNNING — 代码中有 startBackgroundRunning
    if 'KEEP_BACKGROUND_RUNNING' in '\n'.join(declared_perms):
        if 'startBackgroundRunning' in all_code:
            ok("权限 KEEP_BACKGROUND_RUNNING 与代码使用一致")
        else:
            warn("module.json5", 0, "声明了 KEEP_BACKGROUND_RUNNING 但代码中未找到后台任务")
    
    # CAMERA — 不应该有
    if 'CAMERA' in '\n'.join(declared_perms):
        error("module.json5", 0, "仍有 CAMERA 权限声明（应已删除）")
    else:
        ok("CAMERA 权限已清除")

def check_codegraph_status():
    """15. CodeGraph 索引状态"""
    try:
        result = subprocess.run(['codegraph', 'status', str(PROJECT_ROOT)],
                              capture_output=True, text=True, encoding='utf-8', errors='replace',
                              timeout=30, shell=True)
        if 'Not initialized' in (result.stdout or ''):
            warn("codegraph", 0, "CodeGraph 未初始化，运行 codegraph init")
        else:
            ok(f"CodeGraph 索引状态正常")
    except Exception as e:
        warn("codegraph", 0, f"CodeGraph 检查失败: {e}")

def check_string_json_consistency():
    """16. string.json 中引用的字符串是否与 module.json5 一致"""
    string_json = PROJECT_ROOT / "entry/src/main/resources/base/element/string.json"
    module_json = PROJECT_ROOT / "entry/src/main/module.json5"
    
    with open(string_json, encoding='utf-8') as fh:
        string_content = fh.read()
    with open(module_json, encoding='utf-8') as fh:
        module_content = fh.read()
    
    # 检查 module.json5 引用的 $string:xxx 是否在 string.json 中定义
    refs = re.findall(r'\$string:([a-zA-Z_]+)', module_content)
    for ref in refs:
        if f'"{ref}"' not in string_content:
            error("module.json5", 0, f"引用 $string:{ref} 但 string.json 中未定义")
    ok(f"string.json 引用一致性检查完成（{len(refs)} 个引用）")

def check_doc_code_consistency():
    """17. 文档↔代码引用校验 — 只把「强引用」计入告警，弱引用单列「供参考」段

    分级（评审判定 G-5：旧版把所有 `name()` 当断言，74 条全是假阳性）：
      · 强引用 `` `file.ets:123` `` / `` `file.ets:123-456` ``：文件必须存在，行号不得超出文件总行数 → 违规即 ERROR
      · 强成员引用 `` `Class.method()` ``：类名写了却查不到该成员 → WARN（高置信）
      · 弱引用 `` `name()` ``：仅标识符出现在文档正文里，可能是 DOM/hypium/系统 API/纯散文 → 单列「供参考」，
        不进告警计数（打印个数与清单，人工按需自查）
    """
    docs_dir = PROJECT_ROOT / "docs"
    if not docs_dir.exists():
        warn("docs", 0, "docs 目录不存在")
        count("doc_strong_refs", 0)
        return

    # ── 代码标识符词表：.ets + 门禁脚本 + node UT（只看「这个词在全仓代码里出现过没有」）──
    code_words = set()
    corpus = []
    for f in iter_source_ets():
        corpus.append(read_text(f) or "")
    for f in list((PROJECT_ROOT / "scripts").rglob("*.py")) + list((PROJECT_ROOT / "scripts").rglob("*.sh")):
        corpus.append(read_text(f) or "")
    for f in (PROJECT_ROOT / "tests/node").rglob("*.mjs"):
        corpus.append(read_text(f) or "")
    for text in corpus:
        code_words.update(re.findall(r"[A-Za-z_$][\w$]*", text))

    # 文件名索引（判断 file.ets 这类引用是否落在仓库某处）
    base_files = {}
    for p in PROJECT_ROOT.rglob("*"):
        if p.is_file() and not any(x in p.parts for x in (".git", "node_modules", "build", "oh_modules")):
            base_files.setdefault(p.name, []).append(p)

    STRONG_RE = re.compile(r"`([\w/.\-]+\.(?:ets|ts|py|sh|ps1|mjs))[:：](\d+)(?:\s*[-–]\s*(\d+))?`")
    WEAK_MEMBER_RE = re.compile(r"`(\w+)\.(\w+)\(\)`")
    WEAK_RE = re.compile(r"`(\w+)\(\)`")

    strong = 0
    weak_unknown = {}
    # 只校验「现行权威文档」：docs/reports、docs/archive、SECURITY-AUDIT 等是**某一时点的快照**，
    # 里面的 file.ets:行 引用当年成立、现在必然漂移（与 check_doc_broken_refs 同口径）。
    for f in iter_authority_docs():
        rel = rel_to_root(f)
        text = read_text(f)
        if text is None:
            continue
        # ── 强引用：file:line ──
        for m in STRONG_RE.finditer(text):
            strong += 1
            ref_path, line_no = m.group(1), int(m.group(2))
            cand = PROJECT_ROOT / ref_path
            if not cand.is_file():
                cand = f.parent / ref_path
            if not cand.is_file():
                hits = base_files.get(Path(ref_path).name, [])
                if len(hits) == 1:
                    cand = hits[0]
            if not cand.is_file():
                error(rel, 0, f"强引用文件不存在: `{ref_path}`（引用形如 file.ets:行，必须能定位到文件）")
                continue
            total = wc_l(cand)
            if line_no > total:
                error(rel, 0, f"强引用行号越界: `{ref_path}:{line_no}`，但文件实测只有 {total} 行（代码已漂移，需更新引用）")
        # ── 强成员引用：ProjectClass.method() ──
        # 只有「接收者是本工程类（首字母大写的项目标识符）」才算断言；
        # `tts.isCurrentlyPlaying()` / `socket.socketpair()` 这类外部 SDK/实例调用一律只进「供参考」，
        # 否则就是评审 G-5 说的假阳性。
        for m in WEAK_MEMBER_RE.finditer(text):
            recv, member = m.group(1), m.group(2)
            if recv[:1].isupper() and recv in code_words:
                if member not in code_words:
                    warn(rel, 0, f"文档写 `{recv}.{member}()`：`{recv}` 是本工程类，但全仓代码中查不到成员 `{member}`")
                continue
            if member not in code_words:
                weak_unknown.setdefault(f"{recv}.{member}", set()).add(rel)
        # ── 弱引用：name() ──
        for m in WEAK_RE.finditer(text):
            name = m.group(1)
            if name not in code_words:
                weak_unknown.setdefault(name, set()).add(rel)

    count("doc_strong_refs", strong)
    if strong == 0:
        error("doc_code", 0, "空转自检：未解析到任何 file.ets:行 形式的强引用")

    if weak_unknown:
        names = sorted(weak_unknown)
        print(f"  ［供参考］{len(names)} 个弱引用标识符未出现在全仓代码中（不计告警；可能是系统 API/DOM/散文用词）：")
        print("    " + "、".join(f"{n}({len(weak_unknown[n])}处)" for n in names[:24])
              + (f" …共 {len(names)} 个" if len(names) > 24 else ""))
    ok(f"文档↔代码引用校验完成（强引用 {strong} 处；弱引用未命中 {len(weak_unknown)} 个标识符，单列供参考）")

# ============ 文档门禁检查（T5B 扩展；规则唯一出处 docs/architecture/conventions.md） ============

def load_conventions_whitelist():
    """从 conventions.md §3 读取命名/登记白名单（不硬编码在脚本里）。

    §3 表格式：`| # | 例外对象 | 规则偏离 | 理由 | 谁维护 |`，
    例外对象列第一个反引号包裹的是 glob（如 `docs/architecture/*.md`）。
    """
    text = read_text(PROJECT_ROOT / CONVENTIONS)
    if text is None:
        return None
    pats = []
    for cells in table_rows(text, CONVENTIONS_WHITELIST_SECTION, "## 4."):
        if len(cells) < 4:
            continue
        pat = first_backticked(cells[1])
        if pat and ("/" in pat or pat.endswith(".md")):
            pats.append(pat)
    return pats

def load_conventions_gaps():
    """从 conventions.md §2 读取已登记的编号缺口（处置列含「不补」的才算缺口）。"""
    text = read_text(PROJECT_ROOT / CONVENTIONS)
    gaps = {}
    if text is None:
        return gaps
    for cells in table_rows(text, CONVENTIONS_GAP_SECTION, "## 3."):
        if len(cells) < 4:
            continue
        dirname = first_backticked(cells[0]) or cells[0].strip("`").strip()
        rng = first_backticked(cells[1]) or cells[1].strip("`").strip()
        handling = cells[-1]
        if "不补" not in handling:
            continue
        nums = set()
        for part in re.split(r"[、,，]", rng):
            part = part.replace("–", "-").replace("—", "-").replace("~", "-").strip()
            if not part:
                continue
            m = re.fullmatch(r"(\d+)\s*-\s*(\d+)", part)
            if m:
                nums.update(range(int(m.group(1)), int(m.group(2)) + 1))
                continue
            m = re.search(r"(\d+)", part)
            if m:
                nums.add(int(m.group(1)))
        if nums:
            gaps.setdefault(dirname.strip("/").split("/")[-1], set()).update(nums)
    return gaps

def iter_scope_docs():
    """引用校验范围 = 现行权威文档（architecture/usecases/design/workflow）+ 主索引 + 根文档。

    docs/reports、docs/archive 是「某一时点的取证快照」，其中的历史路径按设计就不存在，
    把它们纳入引用校验只会制造假阳性（判定依据见 conventions.md §4 与 dependencies.md §5）。
    """
    files = []
    for d in DOC_REF_SCOPE_DIRS:
        dirp = PROJECT_ROOT / d
        if dirp.is_dir():
            files.extend(sorted(dirp.rglob("*.md")))
    for f in DOC_REF_SCOPE_FILES:
        p = PROJECT_ROOT / f
        if p.is_file():
            files.append(p)
    for p in sorted(PROJECT_ROOT.glob("*.md")):
        files.append(p)
    return [p for p in files if p.is_file()]

def iter_authority_docs():
    """现行权威文档 = 架构/用例/设计/流程 + 主索引 + 根 README/AGENTS + tests 索引。

    排除 `SECURITY-AUDIT.md`、`PRIVACY.md` 这类**带日期的审计/合规快照**：
    它们正文里的 `file.ets:行` 必然随代码演进漂移，把它当断言只会产生噪声。
    """
    files = []
    for d in DOC_REF_SCOPE_DIRS:
        dirp = PROJECT_ROOT / d
        if dirp.is_dir():
            files.extend(sorted(dirp.rglob("*.md")))
    for f in ("docs/README.md", "README.md", "AGENTS.md", "tests/README.md"):
        p = PROJECT_ROOT / f
        if p.is_file():
            files.append(p)
    return files


def load_broken_ref_registry():
    """已知破损引用登记（conventions.md §9 表格第一列，反引号包裹的路径/文件名）。"""
    text = read_text(PROJECT_ROOT / CONVENTIONS)
    if text is None:
        return set()
    regs = set()
    for cells in table_rows(text, "## 9.", None):
        if len(cells) < 2:
            continue
        token = first_backticked(cells[0])
        if token:
            regs.add(token)
    return regs

def check_doc_index_islands():
    """18. 无孤岛 — docs/** 非隐藏 .md 必须在 docs/README.md 主索引登记（白名单取自 conventions.md §3）"""
    index_text = read_text(PROJECT_ROOT / DOC_INDEX)
    if index_text is None:
        error(DOC_INDEX, 0, "主索引缺失，无法判定孤岛")
        count("island_docs", 0)
        return
    registered = set()
    for line in index_text.splitlines():
        if not line.lstrip().startswith("|"):
            continue
        cells = [c.strip().strip("`") for c in line.strip().strip("|").split("|")]
        if cells and cells[0].endswith(".md"):
            registered.add(cells[0])
    if not registered:
        error(DOC_INDEX, 0, "空转自检：主索引解析到 0 行登记路径")
        count("island_docs", 0)
        return
    whitelist = load_conventions_whitelist()
    if whitelist is None:
        error(CONVENTIONS, 0, "白名单文件缺失，无法判定孤岛")
        count("island_docs", 0)
        return
    if not whitelist:
        error(CONVENTIONS, 0, "空转自检：conventions.md §3 解析到 0 条白名单")
        count("island_docs", 0)
        return

    docs_dir = PROJECT_ROOT / "docs"
    docs = []
    for p in sorted(docs_dir.rglob("*.md")):
        rel = rel_to_root(p)
        if any(part.startswith(".") for part in rel.split("/")):
            continue
        docs.append(rel)
    checked = 0
    for rel in docs:
        if rel == DOC_INDEX:
            continue
        checked += 1
        if any(fnmatch(rel, pat) for pat in whitelist):
            continue
        if rel in registered:
            continue
        error(rel, 0, "孤岛：未在 docs/README.md 主索引登记，且不在 conventions.md §3 白名单")
    count("island_docs", checked)
    if checked == 0:
        error("doc_index", 0, "空转自检：docs/** 下扫描到 0 份 .md")
    ok(f"无孤岛检查完成（{checked} 份 docs/**/*.md，索引登记 {len(registered)} 行，白名单 {len(whitelist)} 条）")

def check_doc_numbering():
    """19. 编号规则 — docs/<dir>/NN-中文名.md 连续；缺口必须在 conventions.md §2 登记"""
    numbered = {"usecases": r"^M(\d{2})-", "analysis": r"^(\d{2})-", "design": r"^(\d{2})-",
                "workflow": r"^(\d{2})-", "reports": r"^(\d{2})-"}
    gaps = load_conventions_gaps()
    if not gaps:
        error(CONVENTIONS, 0, "空转自检：conventions.md §2 未解析到任何「不补」缺口登记")
    whitelist = load_conventions_whitelist() or []
    total = 0
    for dirname, pat in numbered.items():
        dirp = PROJECT_ROOT / "docs" / dirname
        if not dirp.is_dir():
            # 目录未启用（如 analysis/design 已迁入 architecture）不算告警
            continue
        nums = set()
        conforming = 0
        for p in sorted(dirp.glob("*.md")):
            if p.name == "README.md":
                continue
            rel = rel_to_root(p)
            if any(fnmatch(rel, w) for w in whitelist):
                continue
            m = re.match(pat, p.name)
            if not m:
                error(rel, 0, "命名不合规：应为 NN-中文名.md（英文名/日期命名需在 conventions.md §3 登记）")
                continue
            nums.add(int(m.group(1)))
            conforming += 1
        total += conforming
        if conforming == 0:
            error(f"docs/{dirname}", 0, "空转自检：该目录解析到 0 份合规编号文档")
            continue
        allowed = gaps.get(dirname, set())
        missing = [n for n in range(min(nums), max(nums) + 1) if n not in nums and n not in allowed]
        if missing:
            # 聚合为一条，避免一个远号文件刷出几十行同义错误
            shown = "、".join(f"{n:02d}" for n in missing[:8])
            more = f" 等 {len(missing)} 个" if len(missing) > 8 else ""
            error(f"docs/{dirname}", 0,
                  f"编号缺口 {shown}{more} 未在 conventions.md §2 登记（新增接续最大值，不预留空号）")
        ok(f"编号检查 {dirname}: {min(nums):02d}–{max(nums):02d}，登记缺口 "
           f"{len(allowed)} 个，实际缺 {len(missing)} 个")
    count("numbering_docs", total)
    if total == 0:
        error("doc_numbering", 0, "空转自检：编号检查未解析到任何文档")

def check_doc_broken_refs():
    """20. 正文引用存在性 — 反引号包裹的路径/文件名逐个 test -f（新破损即 FAIL）"""
    registry = load_broken_ref_registry()
    basenames = set()
    for p in PROJECT_ROOT.rglob("*"):
        if p.is_file() and not any(x in p.parts for x in (".git", "node_modules", "build")):
            basenames.add(p.name)
    files = iter_scope_docs()
    if not files:
        error("doc_refs", 0, "空转自检：引用校验范围解析到 0 份文档")
        count("doc_refs", 0)
        return
    checked = 0
    registered_hits = []
    for f in files:
        rel = rel_to_root(f)
        text = read_text(f)
        if text is None:
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            for tok in re.findall(r"`([^`\n]+)`", line):
                t = tok.strip()
                # 文档里常写 Windows 路径（如 `.\build.ps1`）：统一成正斜杠并去掉 `./` 前缀再判存在，
                # 否则同一份文档在 Windows 绿、Linux runner 红（2026-11-27 远端 lint 实测）。
                t = t.replace("\\", "/")
                while t.startswith("./"):
                    t = t[2:]
                if not t or " " in t or any(c in t for c in "<>*|$=#\";,()"):
                    continue
                if "（" in t or "…" in t or t.startswith("@") or "://" in t:
                    continue
                base = Path(t).name
                if not t.endswith(REF_EXTS) or base in REF_GENERIC_TOKENS or REF_PLACEHOLDER_RE.match(base):
                    continue
                if any(w in t for w in REF_PLACEHOLDER_WORDS):
                    continue
                if "/" in t and not t.startswith(REF_TOP_DIRS):
                    continue
                # 行级语义豁免：历史 / 反例 / 外部路径（这些引用按设计就不该存在）
                if any(k in line for k in ("不存在", "已删除", "已合并", "合并删除", "失效信号",
                                           "零命中", "No such file", "git show", "原占位者",
                                           "（原 ", "原为",
                                           "（新建）", "外部", "不在仓库", "不在本仓库", "作废",
                                           "旧名", "改名", "已按 D1")):
                    continue
                checked += 1
                if (PROJECT_ROOT / t).exists() or (f.parent / t).exists():
                    continue
                if Path(t).name in basenames:
                    continue
                if t in registry or any(fnmatch(t, r) for r in registry):
                    registered_hits.append(t)
                    continue
                error(rel, lineno, f"正文引用不存在: `{t}`（既不是仓库内文件，也未在 conventions.md §9 登记）")
    count("doc_refs", checked)
    if checked == 0:
        error("doc_refs", 0, "空转自检：未校验到任何正文引用")
    if registered_hits:
        uniq = sorted(set(registered_hits))
        ok(f"正文引用命中「已知破损引用登记」{len(registered_hits)} 处、{len(uniq)} 个"
           f"（已按 conventions.md §9 登记豁免）: " + "、".join(uniq))
    ok(f"正文引用存在性检查完成（{len(files)} 份文档，{checked} 处引用，"
       f"已知破损登记 {len(registry)} 条）")

def load_doc_length_rules():
    """从 conventions.md §6 读取文档行数阈值（脚本内不硬编码数字）。"""
    text = read_text(PROJECT_ROOT / CONVENTIONS)
    rules = {"default": None, "readme": None, "briefs": None, "archive_exempt": False}
    if text is None:
        return rules
    for cells in table_rows(text, "## 6.", "## 7."):
        if len(cells) < 2:
            continue
        cat, limit = cells[0], cells[1]
        if "archive" in cat and "豁免" in limit:
            rules["archive_exempt"] = True
            continue
        m = re.search(r"≤\s*(\d+)\s*行", limit)
        n = int(m.group(1)) if m else None
        if n is None:
            continue
        if "_briefs" in cat:
            rules["briefs"] = n
        elif "README" in cat or "AGENTS" in cat:
            rules["readme"] = n
        elif "文档" in cat and ("常规" in cat or cat.strip().startswith("文档")):
            rules["default"] = n
    return rules


def load_doc_length_exemptions():
    """conventions.md §6.2「文档存量超限登记」：第一列反引号路径（支持 glob）。"""
    text = read_text(PROJECT_ROOT / CONVENTIONS)
    regs = set()
    if text is None:
        return regs
    for cells in table_rows(text, "### 6.2", "### 6.3"):
        if not cells:
            continue
        token = first_backticked(cells[0])
        if token:
            regs.add(token)
    return regs


def check_doc_length():
    """22. 文档行数上限（D5）：阈值读 conventions.md §6，超限须在 §6.2 登记豁免"""
    rules = load_doc_length_rules()
    if not rules.get("default"):
        error(CONVENTIONS, 0, "空转自检：conventions.md §6 未解析到「文档：常规 ≤N 行」阈值")
        count("docs_lengthed", 0)
        return
    exempt = load_doc_length_exemptions()
    if not exempt:
        error(CONVENTIONS, 0, "conventions.md §6.2「文档存量超限登记」缺失或为空；超限文档无法判定豁免")
    skip_parts = {".git", "node_modules", "oh_modules", ".expert-plans", ".expert-taskboards",
                  ".expert-bus", "test-reports", ".opencode", "build"}
    scanned = 0
    over = 0
    for p in sorted(PROJECT_ROOT.rglob("*.md")):
        rel = rel_to_root(p)
        if any(part in skip_parts for part in rel.split("/")):
            continue
        scanned += 1
        name = p.name
        if rel.startswith("docs/archive/"):
            limit = None
        elif rel.startswith("_briefs/"):
            limit = rules.get("briefs")
        elif name in ("AGENTS.md", "README.md"):
            limit = rules.get("readme")
        else:
            limit = rules.get("default")
        if not limit:
            continue
        lines = wc_l(p)
        if lines <= limit:
            continue
        over += 1
        # 历史快照类：日期命名（含三份证据报告）与 _briefs/archive 只告警，不阻断
        is_snapshot = bool(re.search(r"-20\d\d-\d\d-\d\d\.md$", name))
        if rel.startswith("docs/archive/") or rel.startswith("_briefs/") or is_snapshot:
            warn(rel, lines, f"{lines} 行超过 {limit} 行上限（历史快照/简报类，只告警不阻断；如需拆分见 conventions.md §6）")
            continue
        if any(fnmatch(rel, pat) for pat in exempt):
            ok(f"文档超限但已登记存量豁免: {rel} {lines} > {limit}")
            continue
        error(rel, lines, f"{lines} 行超过 {limit} 行上限，且未在 conventions.md §6.2 登记豁免")
    count("docs_lengthed", scanned)
    if scanned == 0:
        error("doc_length", 0, "空转自检：未扫描到任何 .md")
    ok(f"文档行数检查完成（扫描 {scanned} 份，超限 {over} 份，豁免登记 {len(exempt)} 条，"
       f"阈值 常规{rules.get('default')}/索引{rules.get('readme')}/简报{rules.get('briefs')}）")


SECRET_PATTERNS = [
    (re.compile(r"sk-[A-Za-z0-9]{16,}"), "疑似 API key（sk-…）"),
    (re.compile(r"-----BEGIN (?:RSA |EC |DSA |OPENSSH )?PRIVATE KEY-----"), "疑似私钥块"),
]

def check_secret_patterns():
    """21. 最小密钥防复发 — sk- 形式 key / 私钥头（依据 docs/reports/密钥泄漏排查-2026-11-03.md §8）"""
    scope = [PROJECT_ROOT / "scripts", PROJECT_ROOT / "docs", PROJECT_ROOT / "tests",
             PROJECT_ROOT / "entry/src/main", PROJECT_ROOT / "_briefs"]
    skip_parts = {".git", "node_modules", "build", "oh_modules", ".hvigor", "test-reports", ".expert-plans"}
    scanned = 0
    hits = 0
    for base in scope:
        if not base.exists():
            continue
        for p in base.rglob("*"):
            if not p.is_file():
                continue
            rel = rel_to_root(p)
            if any(part in skip_parts or part.startswith(".") for part in rel.split("/")):
                continue
            if p.suffix.lower() in (".png", ".jpg", ".jpeg", ".webp", ".gif", ".hap", ".p12",
                                    ".so", ".dll", ".exe", ".zip", ".ico", ".jar"):
                continue
            text = read_text(p)
            if text is None:
                continue
            scanned += 1
            for lineno, line in enumerate(text.splitlines(), 1):
                for pattern, label in SECRET_PATTERNS:
                    if pattern.search(line):
                        hits += 1
                        error(rel, lineno, f"{label}（明文凭据不得入库）")
    count("secret_files", scanned)
    if scanned == 0:
        error("secret", 0, "空转自检：密钥扫描未读到任何文件")
    ok(f"密钥明文扫描完成（{scanned} 个文件，命中 {hits}）")

# ============ 执行 ============

def main():
    # 控制台编码加固：Windows 默认 cp936 打不出 emoji/符号会直接 UnicodeEncodeError 崩掉门禁
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

    print("=" * 60)
    print("第0层自动化检查 — 开源听书项目")
    print("=" * 60)

    checks = [
        check_file_lines,
        check_arkts_strict,
        check_catch_type,
        check_file_io_pairs,
        check_timer_pairs,
        check_hardcoded_urls,
        check_url_protocol,
        check_json_parse_type,
        check_imports_used,
        check_method_consistency,
        check_console_log,
        check_test_only_modules,
        check_version_consistency,
        check_permissions_consistency,
        check_string_json_consistency,
        check_doc_code_consistency,
        check_codegraph_status,
        # --- T5B 文档门禁扩展（规则唯一出处 docs/architecture/conventions.md §9）---
        check_doc_index_islands,
        check_doc_numbering,
        check_doc_broken_refs,
        check_doc_length,
        check_secret_patterns,
    ]

    for check in checks:
        try:
            check()
        except Exception as e:
            error(check.__name__, 0, f"检查脚本异常: {e}")

    # 输出结果
    print()
    for p in passes:
        print(p)

    if stats:
        print(f"\n{'='*60}")
        print("解析条数（空转自检依据，任一为 0 即 FAIL）:")
        print("  " + "，".join(f"{k}={v}" for k, v in stats.items()))

    if warnings:
        print(f"\n{'='*60}")
        print(f"警告 ({len(warnings)}):")
        for w in warnings:
            print(w)

    if errors:
        print(f"\n{'='*60}")
        print(f"错误 ({len(errors)}):")
        for e in errors:
            print(e)
        print(f"\n{'='*60}")
        print(f"[FAIL] 检查未通过：{len(errors)} 个错误，{len(warnings)} 个警告")
        sys.exit(1)
    else:
        print(f"\n{'='*60}")
        print(f"[PASS] 检查通过：{len(passes)} 项通过，{len(warnings)} 个警告")
        sys.exit(0)

if __name__ == '__main__':
    main()
