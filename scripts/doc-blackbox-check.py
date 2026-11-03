#!/bin/sh
""":"
# ── 这一小块是 sh 引导：让 `bash scripts/doc-blackbox-check.py` 与
#    `python scripts/doc-blackbox-check.py` 两种调用方式都能跑（本文件同时也是合法 Python）。
for p in python python3 py; do command -v "$p" >/dev/null 2>&1 && exec "$p" "$0" "$@"; done
echo "doc-blackbox-check: 找不到 Python 3" >&2
exit 2
":"""

# -*- coding: utf-8 -*-
"""doc-blackbox-check.py — 黑盒能力图谱（docs/architecture/blackbox-capabilities.md）证据核验

来历：本脚本是编排工作区 `.expert-plans/T3-证据核验.sh` 的正式化移植（评审 R-1：`
conventions.md` 的硬约束不能依赖未跟踪文件）。**断言集与原脚本逐条一致（106 条）**，
零第三方依赖（仅标准库），只读：不写任何文件、不改任何源码，只做存在性/命中/行数断言。

语义：报警含义是「图谱中该条结论可能已过期、需人工复核」，**不是**「文档写错了」。

用法：
    cd /e/workspace/read-listen
    python scripts/doc-blackbox-check.py      # 或 bash scripts/doc-blackbox-check.py
    echo $?                                   # 0 = 全部 PASS；1 = 有 FAIL

断言构成（合计 106）：
    0. 图谱本体 4（文件存在 / 条目数 / 8 字段区块 / 失效信号）
    1. 证据路径可达性 35
    2~8. 黑盒正文断言 BB-01..BB-07 共 43 + TCP loopback 探针 1
    9. 代码触点命中数 16
    10. 勘误表反例 6
    11. 全量 node UT 1
"""

import os
import re
import shutil
import socket
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOC = "docs/architecture/blackbox-capabilities.md"
ETS = "entry/src/main/ets"

PASS = 0
FAIL = 0
FAILED = []


def _out(msg):
    sys.stdout.write(msg + "\n")
    sys.stdout.flush()


def ok(desc):
    global PASS
    PASS += 1
    _out(f"  PASS  {desc}")


def bad(desc):
    global FAIL
    FAIL += 1
    FAILED.append(desc)
    _out(f"  FAIL  {desc}")


def read(rel):
    try:
        return (ROOT / rel).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None


def wc_l(rel):
    t = read(rel)
    return None if t is None else t.count("\n")


def unescape_bre(pattern):
    """原脚本用 `grep -q -- "$pat"`（BRE）。这里把 BRE 转义还原成字面量，
    再按固定串匹配——本脚本用到的 pattern 全部是字面量，语义等价且不引入正则歧义。"""
    for a, b in (("\\*", "*"), ("\\.", "."), ("\\(", "("), ("\\)", ")"),
                 ("\\[", "["), ("\\]", "]"), ("\\|", "|"), ("\\\\", "\\")):
        pattern = pattern.replace(a, b)
    return pattern


def file_exists(rel):
    if (ROOT / rel).is_file():
        ok(f"file: {rel}")
    else:
        bad(f"file: {rel}（证据路径不存在）")


def grep_q(desc, pattern, *files):
    needle = unescape_bre(pattern)
    for rel in files:
        text = read(rel)
        if text is not None and needle in text:
            ok(desc)
            return
    bad(f"{desc}（pattern={pattern}）")


def grep_count(rel, sym):
    text = read(rel)
    return 0 if text is None else text.count(sym)


def tcp_loopback_probe():
    """BB-06 判据：TCP loopback 能否 bind+connect（原脚本调 venv python 跑探针，这里用标准库原生做）。"""
    try:
        srv = socket.socket()
        srv.bind(("127.0.0.1", 0))
        srv.listen(1)
        port = srv.getsockname()[1]
        cli = socket.socket()
        cli.connect(("127.0.0.1", port))
        cli.close()
        srv.close()
        ok("TCP loopback 探针成功（图谱结论：当前未复现阻断）")
    except OSError as e:
        bad(f"TCP loopback 探针失败 → BB-06 历史缺陷可能复现，需人工复核（{e}）")


def main():
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except Exception:
            pass

    _out("=== 0. 图谱本体 ===")
    file_exists(DOC)
    if (ROOT / DOC).is_file():
        text = read(DOC) or ""
        n_entry = len(re.findall(r"^### BB-", text, re.MULTILINE))
        ok(f"条目数 = {n_entry} (>=7)") if n_entry >= 7 else bad(f"条目数 = {n_entry} (<7)")
        n_field = len(re.findall(r"^\*\*(①|②|③|④|⑤|⑥|⑦|⑧)", text, re.MULTILINE))
        ok(f"8 字段区块 = {n_field} (>=7×8=56)") if n_field >= 56 else bad(f"8 字段区块 = {n_field} (<56)")
        n_sig = len(re.findall(r"^- `S[0-9]`", text, re.MULTILINE))
        ok(f"失效信号断言 = {n_sig} (>=7×3=21)") if n_sig >= 21 else bad(f"失效信号断言 = {n_sig} (<21)")

    _out("\n=== 1. 证据文档路径可达性（每条黑盒 ⑥）===")
    evidence = [
        "docs/analysis/06-TTS锁屏问题架构分析.md",
        "docs/analysis/08-loopback被VPN驱动阻断.md",
        "docs/analysis/09-harmonyos音频知识归档.md",
        "docs/analysis/27-书源系统摸底报告.md",
        "docs/design/11-语音听书引擎.md",
        "docs/design/12-书源引擎.md",
        "docs/design/15-媒体会话与后台播放.md",
        "docs/design/16-本地书籍与TXT解析.md",
        "docs/design/22-TTS播放状态机设计.md",
        "docs/design/23-TTS调用路径清单.md",
        "docs/design/26-TTS引擎哑死自动重建设计.md",
        "docs/design/27-字号调节设计-2026-10-26.md",
        "docs/design/09-书源管理.md",
        "docs/reports/13-v2.3.12-四类问题审计与加固报告.md",
        "_briefs/6_searchflow.md",
        "_briefs/7_switchsource.md",
        "_briefs/14_tts_rebuild.md",
        "_briefs/17_bgrebuild.md",
        "_briefs/21_crashforensics.md",
        "_briefs/22_deep_audit_audio_continuity_bg_mem.md",
        "_briefs/24_storage_hygiene.md",
        "_briefs/25_webview_lazy.md",
        "tests/node/ttsmanager.test.mjs",
        "tests/node/webviewflow.test.mjs",
        "tests/node/txtstream.test.mjs",
        "tests/node/crashforensics.test.mjs",
        "tests/node/protocol.test.mjs",
        "tests/node/validation.test.mjs",
        "tests/node/blocks/ttsmanager.ets",
        "tests/node/blocks/webviewflow.ets",
        "tests/node/blocks/crashforensics.ets",
        "entry/src/main/resources/rawfile/bridge.html",
        "install.ps1",
        "run-all-tests.ps1",
        "scripts/emulator-verify.py",
    ]
    for rel in evidence:
        file_exists(rel)

    _out("\n=== 2. BB-01 系统 TTS 引擎 ===")
    grep_q("S1 playType:1", "'playType': 1", f"{ETS}/common/TTSChunker.ets")
    grep_q("S2 哑死守护 4000ms", "START_WATCHDOG_MS = 4000", f"{ETS}/common/TTSManager.ets")
    grep_q("S3 停稳窗口 300ms", "STOP_SETTLE_MS = 300", f"{ETS}/common/TTSManager.ets")
    grep_q("S4 onComplete type=0 语义", "response.type === 0", f"{ETS}/common/TTSManager.ets")
    grep_q("S6 推进看门狗", "this.checkProgress()", f"{ETS}/common/TTSManager.ets")
    grep_q("触点 createSystemEngine(online:1)", "online: 1", f"{ETS}/common/TTSManager.ets")
    grep_q("触点 两级看门狗 arm", "armProgressWatchdog()", f"{ETS}/common/TTSManager.ets")
    grep_q("触点 chunk 上限 8000", "MAX_CHUNK_LENGTH = 8000", f"{ETS}/common/TTSManager.ets")

    _out("\n=== 3. BB-02 WebView/Chromium ===")
    grep_q("S1 空闲释放 60s", "WEBVIEW_IDLE_RELEASE_MS: number = 60 * 1000",
           f"{ETS}/common/WebviewLifecycleFlow.ets")
    grep_q("S2 在飞请求保护", "inflight > 0", f"{ETS}/common/WebviewLifecycleFlow.ets")
    grep_q("S3 条件渲染挂载态", "this.webviewMounted", f"{ETS}/pages/MainPage.ets")
    grep_q("S4 熔断", "idle-release CIRCUIT BREAKER", f"{ETS}/common/BookSourceEngine.ets")
    grep_q("触点 ensureMounted", "ensureMounted", f"{ETS}/common/BookSourceEngine.ets")
    grep_q("触点 执行超时 30s", "EXEC_TIMEOUT_MS = 30000", "entry/src/main/resources/rawfile/bridge.html")

    _out("\n=== 4. BB-03 AVSession/音频焦点/长时任务 ===")
    grep_q("S1 心跳 15s", "HEARTBEAT_INTERVAL_MS: number = 15000", f"{ETS}/common/AVSessionManager.ets")
    grep_q("S2 保活音 40Hz", "KEEPALIVE_TONE_HZ: number = 40", f"{ETS}/common/MaintenanceFlow.ets")
    grep_q("S3 半周期按采样率反推", "keepaliveHalfPeriod(44100", f"{ETS}/common/AVSessionManager.ets")
    grep_q("S4 UNDUCK 只取证", "count-only", f"{ETS}/common/AudioInterruptHandler.ets")
    grep_q("S5 配额释放 10 分钟", "BG_RELEASE_IDLE_MS: number = 10 * 60 * 1000", f"{ETS}/common/AVSessionManager.ets")
    grep_q("触点 0.001 音量保活", "setVolume(0.001)", f"{ETS}/common/AVSessionManager.ets")
    grep_q("触点 continuousTaskSuspend", "continuousTaskSuspend", f"{ETS}/common/AVSessionBg.ets")

    _out("\n=== 5. BB-04 Legado 书源运行时 ===")
    grep_q("S1 格式分流", "startsWith('{')", f"{ETS}/common/BookSourceEngine.ets")
    grep_q("S2 目录分页上限 50", "MAX_TOC_PAGES = 50", "entry/src/main/resources/rawfile/bridge.html")
    grep_q("S3 执行超时 30s", "EXEC_TIMEOUT_MS = 30000", "entry/src/main/resources/rawfile/bridge.html")
    grep_q("S4 搜索并发 20", "SEARCH_CONCURRENCY = 20", f"{ETS}/pages/BookshelfActions.ets")
    grep_q("触点 结果容错 extractArray", "export function extractArray", f"{ETS}/common/SourceFormatCompat.ets")
    grep_q("触点 合并章拆分", "export function splitMergedChapters", f"{ETS}/common/SourceFormatCompat.ets")
    grep_q("触点 源导入解析", "export function parseSourceCode", f"{ETS}/common/SourceParser.ets")

    _out("\n=== 6. BB-05 文件编码 ===")
    grep_q("S1 GBK 探测函数", "looksLikeGbk", f"{ETS}/common/TxtStreamFlow.ets")
    grep_q("S2 分块 64KB", "LOCAL_TXT_READ_CHUNK = 64 * 1024", f"{ETS}/pages/BookshelfActions.ets")
    grep_q("S3 导入上限 50MB", "LOCAL_TXT_MAX_BYTES = 50 * 1024 * 1024", f"{ETS}/pages/BookshelfActions.ets")
    grep_q("S5 流式解码器接线", "new ChunkedTextDecoder", f"{ETS}/pages/BookshelfActions.ets")
    grep_q("触点 探测窗口 4KB", "LOCAL_TXT_PROBE_BYTES = 4096", f"{ETS}/pages/BookshelfActions.ets")
    grep_q("触点 BOM 判定", "0xEF", f"{ETS}/pages/BookshelfActions.ets")

    _out("\n=== 7. BB-07 后台管理/内存回收 ===")
    grep_q("S1 AbilityStage 存在", "class MyAbilityStage", f"{ETS}/abilitystage/MyAbilityStage.ets")
    grep_q("S2 内存分级处置", "MEMORY_LEVEL_CRITICAL", f"{ETS}/abilitystage/MyAbilityStage.ets")
    grep_q("S3 80% 配额预警", "isRssOverThreshold", f"{ETS}/common/MemWatermark.ets")
    grep_q("S4 冻结留证", "errorManager.on('freeze'", f"{ETS}/entryability/EntryAbility.ets")
    grep_q("S5 缓存自约束 40", "CHAPTER_CACHE_MAX: number = 40", f"{ETS}/common/CacheTrimFlow.ets")
    grep_q("触点 四路 errorManager", "errorManager.on('loopObserver'", f"{ETS}/entryability/EntryAbility.ets")
    grep_q("触点 水位心跳 15s", "MEM_MONITOR_INTERVAL_MS: number = 15000", f"{ETS}/common/AVSessionManager.ets")

    _out("\n=== 8. BB-06 开发环境 loopback（TCP 为唯一判据）===")
    grep_q("S2 模拟器端点 install.ps1", "127.0.0.1:5555", "install.ps1")
    grep_q("S3 探测脚本地址", "127.0.0.1", "scripts/emulator-verify.py")
    tcp_loopback_probe()

    _out("\n=== 9. 代码触点 grep 命中数 > 0（验收④）===")
    touchpoints = [
        (f"{ETS}/common/TTSManager.ets", "recreateEngine"),
        (f"{ETS}/common/TTSManager.ets", "createSystemEngine"),
        (f"{ETS}/common/TTSChunker.ets", "buildSpeakParams"),
        (f"{ETS}/common/WebviewLifecycleFlow.ets", "decideWebviewAction"),
        (f"{ETS}/common/BookSourceEngine.ets", "disableReleaseForever"),
        (f"{ETS}/pages/MainPage.ets", "setMountHooks"),
        (f"{ETS}/common/AVSessionManager.ets", "holdFocus"),
        (f"{ETS}/common/AVSessionManager.ets", "recoverFromSuspend"),
        (f"{ETS}/common/AudioInterruptHandler.ets", "handleInterrupt"),
        (f"{ETS}/common/AVSessionBg.ets", "registerSuspendListener"),
        (f"{ETS}/common/TxtStreamFlow.ets", "lineStartBack"),
        (f"{ETS}/common/TxtParser.ets", "parseChapters"),
        (f"{ETS}/common/MemWatermark.ets", "buildMemLimitReport"),
        (f"{ETS}/common/CacheTrimFlow.ets", "keysToTrim"),
        (f"{ETS}/common/ReaderPageHelper.ets", "stepFontSize"),
        (f"{ETS}/pages/components/ReaderControls.ets", "onFontSizeChange"),
    ]
    for rel, sym in touchpoints:
        n = grep_count(rel, sym)
        if n > 0:
            ok(f"触点 {sym} @ {rel} ({n} 命中)")
        else:
            bad(f"触点 {sym} @ {rel} (0 命中)")

    _out("\n=== 10. §4 勘误表的事实基础（反例校验）===")
    n_font = 0
    for f in (ROOT / ETS).rglob("*.ets"):
        if "FontSizePanel" in (read(str(f.relative_to(ROOT))) or ""):
            n_font += 1
    ok("E1 FontSizePanel.ets 零命中（勘误成立）") if n_font == 0 else bad(f"E1 FontSizePanel 命中 {n_font} 次（勘误需更新）")
    bad("E2 run-tests.ps1 竟然存在（勘误需更新）") if (ROOT / "run-tests.ps1").is_file() else ok("E2 run-tests.ps1 不存在（勘误成立）")
    bad("E4 Logger.ets 存在（勘误需更新）") if (ROOT / ETS / "common/Logger.ets").is_file() else ok("E4 common/Logger.ets 不存在（勘误成立）")
    bad("E5 SourceQuality.ets 存在（勘误需更新）") if (ROOT / ETS / "common/SourceQuality.ets").is_file() else ok("E5 common/SourceQuality.ets 不存在（勘误成立）")
    n_bridge = wc_l("entry/src/main/resources/rawfile/bridge.html")
    ok(f"E6 bridge.html 行数 {n_bridge}（与勘误一致）") if n_bridge == 563 else bad(f"E6 bridge.html 实为 {n_bridge} 行（勘误需更新）")
    ok("E8 代码仍有 startWatchdog（三态机口径成立）") if "startWatchdog" in (read(f"{ETS}/common/TTSManager.ets") or "") else bad("E8 看门狗改名（E8 需复核）")

    _out("\n=== 11. 全量 node UT（BB-05 行为锁定，约 10s）===")
    # shutil.which 才是跨平台存在性探测（os.system 在 Windows 走 cmd.exe，`command -v` 必然失败 → 误 SKIP）
    if not shutil.which("node"):
        _out("  SKIP  node 不可用")
    else:
        try:
            npm = shutil.which("npm")
            if npm and os.name == "nt":
                # Windows 下 npm 是 npm.cmd，必须经 shell 调起
                proc = subprocess.run(f'"{npm}" run --silent test:node', shell=True, cwd=str(ROOT),
                                      capture_output=True, text=True, encoding="utf-8",
                                      errors="replace", timeout=300)
            else:
                proc = subprocess.run([npm or "npm", "run", "--silent", "test:node"], cwd=str(ROOT),
                                      capture_output=True, text=True, encoding="utf-8",
                                      errors="replace", timeout=300)
            lines = [ln.strip() for ln in (proc.stdout or "").splitlines() if ln.strip()]
            line = lines[-1] if lines else ""
            if "FAIL: 0" in line:
                ok(f"npm run test:node: {line}")
            else:
                bad(f"node UT 有 FAIL: {line}")
        except Exception as e:
            bad(f"node UT 执行异常: {e}")

    if FAILED:
        _out("\n失败明细：")
        for d in FAILED:
            _out(f"  - {d}")

    _out("\n================ 汇总 ================")
    _out(f"PASS={PASS}  FAIL={FAIL}")
    if FAIL > 0:
        return 1
    _out("全部通过：7 条黑盒的失效信号与证据路径在当前 HEAD 上成立。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
