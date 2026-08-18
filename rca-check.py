#!/usr/bin/env python3
"""
rca-check.py — RCA（根因分析）完整性检查脚本

功能:
  1. 扫描 docs/reports/ 下的RCA报告，检查每个BUG是否都有完整RCA（5个字段齐全）
  2. 扫描测试文件，检查每个BUG是否有对应的防护UT
  3. 输出检查结果：每个BUG的RCA状态（PASS/FAIL）
  4. 如果有FAIL，退出码非0，阻止发布
  5. 支持参数 --bug-id 查看单个BUG的RCA详情

用法:
  python rca-check.py                  # 检查所有BUG
  python rca-check.py --bug-id BUG-001 # 查看单个BUG详情
  python rca-check.py --json           # JSON格式输出（供CI集成）

退出码:
  0 — 所有BUG RCA完整，防护UT齐全
  1 — 存在FAIL项（RCA不完整或缺防护UT）
  2 — 脚本错误（文件缺失等）
"""

import sys
import os
import re
import json
import argparse
from pathlib import Path

# ─── 配置 ───────────────────────────────────────────────

PROJECT_ROOT = Path(__file__).parent.resolve()
RCA_REPORT_DIR = PROJECT_ROOT / "docs" / "reports"
TEST_DIR = PROJECT_ROOT / "entry" / "src" / "ohosTest"
MAIN_SRC_DIR = PROJECT_ROOT / "entry" / "src" / "main" / "ets"

# RCA报告文件模式（匹配所有RCA回溯报告）
RCA_REPORT_PATTERN = re.compile(r".*RCA.*\.md$", re.IGNORECASE)

# BUG条目模式：匹配 "### BUG-XXX:" 或 "### HIST-XXX:" 开头的标题
BUG_HEADER_PATTERN = re.compile(
    r"^###\s+((?:BUG|HIST)-\d{3})\s*[:：]\s*(.+)$",
    re.MULTILINE
)

# RCA 5个必须字段
RCA_REQUIRED_FIELDS = [
    "问题描述",
    "问题根因",
    "解决方案",
    "防护UT",
    "RCA结论",
]

# BUG-ID → 测试用例关键词映射
# rca-check.py 通过扫描测试文件中的关键词来判断是否有防护UT
BUG_TEST_KEYWORDS = {
    "BUG-001": {
        "keywords": ["BUG1_", "parseSourceCode", "parseSourceCode_emptyString",
                      "parseSourceCode_nameOnlyNoUrl", "parseSourceCode_tauriEmptyName"],
        "test_file": "Ability.test.ets",
        "description": "书源显示unknown/负数计数",
    },
    "BUG-002": {
        "keywords": ["BUG2_statusBarInset", "BUG2_expandSafeArea",
                      "statusBarInset_defaultValue", "statusBarInset_zeroIsBugCondition"],
        "test_file": "Ability.test.ets",
        "description": "换源页状态栏重叠",
    },
    "BUG-003": {
        "keywords": ["BUG2b_childView", "BUG2b_doublePadding", "BUG2b_singleLayerPadding",
                      "BUG2b_readerPage"],
        "test_file": "Ability.test.ets",
        "description": "顶部双重间距",
    },
    "BUG-004": {
        "keywords": ["shouldIgnoreStopEvent", "avsession_stopEvent_ignored",
                      "avsession_stopEvent_processed", "AVSessionStopSync"],
        "test_file": "Ability.test.ets",
        "description": "朗读没声音",
    },
    "BUG-005": {
        "keywords": ["isValidImportUrl", "importFromUrl_valid", "importFromUrl_invalid",
                      "url_validation"],
        "test_file": "Ability.test.ets",
        "description": "非法URL被接受",
    },
    "BUG-006": {
        "keywords": ["BUG2_expandSafeArea", "expandSafeArea_eliminatesTopBlankSpace"],
        "test_file": "Ability.test.ets",
        "description": "ReaderPage缺expandSafeArea",
    },
    "HIST-001": {
        "keywords": ["SelfTest", "selfTest"],
        "test_file": "Ability.test.ets",
        "description": "改代码后必须运行SelfTest",
    },
    "HIST-002": {
        "keywords": ["TTSManagerTest", "splitTextShort", "setSpeedClamp",
                      "hasContentAfterClear", "getCurrentChunkAfterClear"],
        "test_file": "Ability.test.ets",
        "description": "TTS engine.stop()→speak()时序问题",
    },
    "HIST-003": {
        "keywords": ["BookshelfManagerTest", "currentPageParas", "ForEach"],
        "test_file": "Ability.test.ets",
        "description": "ArkTS ForEach需要@State数据源",
    },
    "HIST-004": {
        "keywords": ["fileWriteReadRoundtrip", "StorageTest"],
        "test_file": "Ability.test.ets",
        "description": "fileIo API不兼容picker URI",
    },
    "HIST-005": {
        "keywords": ["BUG2_statusBarInset", "statusBarInset"],
        "test_file": "Ability.test.ets",
        "description": "状态栏高度硬编码",
    },
    "HIST-006": {
        "keywords": ["cacheFlushPersistsData", "cacheLRUEviction", "ContentCacheTest"],
        "test_file": "Ability.test.ets",
        "description": "ContentCache大数据存preferences",
    },
    "HIST-007": {
        "keywords": ["BookshelfManagerTest", "searchResults"],
        "test_file": "Ability.test.ets",
        "description": "修改后检查兄弟路径",
    },
    "HIST-008": {
        "keywords": ["ArkTS", "严格模式"],
        "test_file": "Ability.test.ets",
        "description": "ArkTS严格模式约束",
    },
    "HIST-009": {
        "keywords": ["shouldAdvanceOnComplete", "TTSStateMachine", "onComplete"],
        "test_file": "Ability.test.ets",
        "description": "平台API回调语义必须先文档化",
    },
    "HIST-010": {
        "keywords": ["aboutToAppear", "BookshelfManagerTest", "refreshTrigger"],
        "test_file": "Ability.test.ets",
        "description": "子组件数据加载不能依赖父组件异步回调",
    },
    "HIST-011": {
        "keywords": ["shouldAdvanceOnComplete", "onComplete", "TTSStateMachine"],
        "test_file": "Ability.test.ets",
        "description": "有实际回调时不估算",
    },
    "HIST-012": {
        "keywords": ["positionSaveRestore", "setPage", "currentPage"],
        "test_file": "Ability.test.ets",
        "description": "currentPage变更后UI渲染不同步",
    },
    "HIST-013": {
        "keywords": ["hasContentAfterClear", "getCurrentChunkAfterClear", "TTSManagerTest"],
        "test_file": "Ability.test.ets",
        "description": "TTS历史声音未清空",
    },
    "HIST-014": {
        "keywords": ["shouldStopBackground", "shouldRollbackToPause", "stopButtonAction",
                      "AVSessionFlow"],
        "test_file": "Ability.test.ets",
        "description": "AVSession被其他音频应用占住",
    },
    "HIST-015": {
        "keywords": ["extractArray", "splitMergedChapters", "BookSourceEngineTest"],
        "test_file": "Ability.test.ets",
        "description": "书源返回值格式多样化导致章节列表为空",
    },
    "HIST-016": {
        "keywords": ["HTML", "html", "cleanHtml", "stripTags"],
        "test_file": "Ability.test.ets",
        "description": "HTML实体和标签未清理",
    },
    "HIST-017": {
        "keywords": ["onSearchOverlayChanged", "searchResults", "keyword"],
        "test_file": "Ability.test.ets",
        "description": "onSearchOverlayChanged @Watch清空输入",
    },
    "HIST-018": {
        "keywords": ["checkAllSources", "串行"],
        "test_file": "Ability.test.ets",
        "description": "启动时checkAllSources并行阻塞主线程",
    },
    "HIST-019": {
        "keywords": ["preloadNextChunks", "speakPreloaded", "splitText"],
        "test_file": "Ability.test.ets",
        "description": "段落跨页时TTS听书卡顿",
    },
    "HIST-020": {
        "keywords": ["shouldIgnoreStopEvent", "pendingComplete", "AVSessionStopSync"],
        "test_file": "Ability.test.ets",
        "description": "锁屏后TTS跳段",
    },
    "HIST-021": {
        "keywords": ["paginate", "PaginationTest", "PAGE_INDICATOR"],
        "test_file": "Ability.test.ets",
        "description": "页面底部文字溢出到页码区域",
    },
    "HIST-022": {
        "keywords": ["positionSaveRestore", "updatePage", "switchSourceResetsPosition"],
        "test_file": "Ability.test.ets",
        "description": "阅读页码返回书架后丢失",
    },
    "HIST-023": {
        "keywords": ["paginate", "indentChars", "charsPerLine", "PaginationTest"],
        "test_file": "Ability.test.ets",
        "description": "paginate indentChars >= charsPerLine死循环",
    },
    "HIST-024": {
        "keywords": ["validateChapterResult", "ChapterListLoader", "JSON.parse"],
        "test_file": "Ability.test.ets",
        "description": "ChapterListLoader JSON.parse缓存损坏崩溃",
    },
    "HIST-025": {
        "keywords": ["BUG3_buildSpeakParams", "buildSpeakParams", "clamp"],
        "test_file": "Ability.test.ets",
        "description": "buildSpeakParams无防御性speed clamp",
    },
    "HIST-026": {
        "keywords": ["switchSourceResetsPosition", "setChapter", "currentIdx"],
        "test_file": "Ability.test.ets",
        "description": "currentIdx变更后savedPage未重置",
    },
    "BUG-007": {
        "keywords": ["extractBookNameFromUri", "LocalBookImportNameTest", "decodeURI"],
        "test_file": "Ability.test.ets",
        "description": "文件名URL编码乱码",
    },
    "BUG-008": {
        "keywords": ["ADV_e2e_emptyChapterList", "ADV_e2e_emptyChapterContent",
                      "clampChapterIndex_totalChaptersZero", "e2e_flow2_empty_toc",
                      "e2e_flow3_empty_content"],
        "test_file": "Ability.test.ets",
        "description": "章节加载验证过于严格（空目录/空章节崩溃）",
    },
    "BUG-009": {
        "keywords": ["ADV_checkSource_legadoJSON_notRejectedByFormat", "checkSource",
                      "legadoJSON"],
        "test_file": "Ability.test.ets",
        "description": "checkSource误判Legado JSON书源",
    },
    "BUG-010": {
        "keywords": ["parseBridgeData", "classifyBridgeUrl", "bridge"],
        "test_file": "Ability.test.ets",
        "description": "bridge.html JSON响应解析不完整",
    },
    "BUG-011": {
        "keywords": ["isChapterListStyleConsistent", "StyleSpec", "BUTTON_RADIUS"],
        "test_file": "Ability.test.ets",
        "description": "章节目录界面风格不统一",
    },
    "BUG-012": {
        "keywords": ["无书源", "emptyChapter", "clampChapterIndex_totalChaptersZero",
                      "totalChapters"],
        "test_file": "Ability.test.ets",
        "description": "页面框架不固定（无书源/无目录时菜单消失）",
    },
}


# ─── 核心逻辑 ───────────────────────────────────────────

def find_rca_reports() -> list[Path]:
    """查找所有RCA报告文件"""
    if not RCA_REPORT_DIR.exists():
        return []
    reports = []
    for f in RCA_REPORT_DIR.iterdir():
        if f.is_file() and RCA_REPORT_PATTERN.match(f.name):
            reports.append(f)
    return sorted(reports)


def parse_bug_sections(content: str) -> dict[str, dict]:
    """
    从RCA报告内容中解析每个BUG的RCA信息。
    返回 {bug_id: {title, fields: {field_name: content}, rca_result: str}}
    """
    bugs = {}
    # 找到所有BUG标题位置
    headers = list(BUG_HEADER_PATTERN.finditer(content))
    for i, match in enumerate(headers):
        bug_id = match.group(1)
        title = match.group(2).strip()
        # 截取该BUG到下一个BUG之间的内容
        start = match.end()
        end = headers[i + 1].start() if i + 1 < len(headers) else len(content)
        section = content[start:end]

        # 检查5个必须字段是否存在
        fields_found = {}
        for field in RCA_REQUIRED_FIELDS:
            # 匹配 **字段名** 或 | **字段名** 或 字段名 |
            pattern = rf"\*?\*?{re.escape(field)}\*?\*?\s*[|：:]"
            if re.search(pattern, section):
                fields_found[field] = True
            else:
                fields_found[field] = False

        # 提取RCA结论 — 支持多种格式
        rca_result = "UNKNOWN"

        # 格式1: 表格行 "| **RCA结论** | ✅ **PASS** |"
        table_match = re.search(
            r"\|\s*\*?\*?RCA结论\*?\*?\s*\|\s*(✅|❌|⚠️)[^|]*?(PASS|FAIL)",
            section
        )
        if table_match:
            verdict = table_match.group(2)
            rca_result = "FAIL" if "FAIL" in verdict else "PASS"

        # 格式2: 行内 "**RCA结论**: ✅ **PASS**"
        if rca_result == "UNKNOWN":
            inline_match = re.search(
                r"RCA结论[^\n]*?[:：]\s*\n*\s*(✅|❌|⚠️)[^\n]*?(PASS|FAIL)",
                section
            )
            if inline_match:
                verdict = inline_match.group(2)
                rca_result = "FAIL" if "FAIL" in verdict else "PASS"

        # 格式3: 简单搜索 "PASS" 或 "FAIL" 在RCA结论附近
        if rca_result == "UNKNOWN":
            rca_section = re.search(r"RCA结论[^\n]*", section)
            if rca_section:
                line = rca_section.group(0)
                if "FAIL" in line:
                    rca_result = "FAIL"
                elif "PASS" in line:
                    rca_result = "PASS"

        all_fields_present = all(fields_found.values())
        bugs[bug_id] = {
            "title": title,
            "fields": fields_found,
            "all_fields_present": all_fields_present,
            "rca_result": rca_result,
            "section_text": section.strip(),
        }
    return bugs


def check_test_coverage(bug_id: str) -> dict:
    """检查某个BUG是否有对应的防护UT"""
    if bug_id not in BUG_TEST_KEYWORDS:
        return {
            "has_ut": False,
            "reason": f"BUG-ID {bug_id} 未在rca-check.py的BUG_TEST_KEYWORDS中注册",
            "matched_keywords": [],
            "test_file": "",
        }

    info = BUG_TEST_KEYWORDS[bug_id]
    test_file_path = TEST_DIR / "ets" / "test" / info["test_file"]

    if not test_file_path.exists():
        return {
            "has_ut": False,
            "reason": f"测试文件不存在: {test_file_path}",
            "matched_keywords": [],
            "test_file": info["test_file"],
        }

    try:
        test_content = test_file_path.read_text(encoding="utf-8")
    except Exception as e:
        return {
            "has_ut": False,
            "reason": f"读取测试文件失败: {e}",
            "matched_keywords": [],
            "test_file": info["test_file"],
        }

    matched = []
    for kw in info["keywords"]:
        if kw in test_content:
            matched.append(kw)

    # 至少匹配1个关键词才算有防护UT
    has_ut = len(matched) > 0
    return {
        "has_ut": has_ut,
        "reason": "" if has_ut else f"测试文件中未找到任何关联关键词: {info['keywords']}",
        "matched_keywords": matched,
        "test_file": info["test_file"],
    }


def run_check() -> list[dict]:
    """执行完整RCA检查，返回每个BUG的检查结果"""
    reports = find_rca_reports()
    if not reports:
        print("❌ 未找到RCA报告文件（docs/reports/*RCA*.md）")
        sys.exit(2)

    # 合并所有报告中的BUG信息
    all_bugs = {}
    for report_path in reports:
        content = report_path.read_text(encoding="utf-8")
        bugs = parse_bug_sections(content)
        for bug_id, bug_info in bugs.items():
            if bug_id not in all_bugs:
                all_bugs[bug_id] = {**bug_info, "source_report": report_path.name}

    results = []
    for bug_id in sorted(all_bugs.keys()):
        bug_info = all_bugs[bug_id]
        test_info = check_test_coverage(bug_id)

        # 判断最终状态
        rca_result = bug_info["rca_result"]
        fields_ok = bug_info["all_fields_present"]
        ut_ok = test_info["has_ut"]

        if rca_result == "FAIL" or not fields_ok or not ut_ok:
            final_status = "FAIL"
        else:
            final_status = "PASS"

        results.append({
            "bug_id": bug_id,
            "title": bug_info["title"],
            "rca_result": rca_result,
            "fields_complete": fields_ok,
            "missing_fields": [f for f, v in bug_info["fields"].items() if not v],
            "has_ut": ut_ok,
            "ut_reason": test_info["reason"],
            "ut_matched_keywords": test_info["matched_keywords"],
            "ut_test_file": test_info["test_file"],
            "source_report": bug_info["source_report"],
            "final_status": final_status,
        })

    return results


def print_single_bug_detail(bug_id: str):
    """打印单个BUG的RCA详情"""
    reports = find_rca_reports()
    if not reports:
        print("❌ 未找到RCA报告文件")
        sys.exit(2)

    all_bugs = {}
    for report_path in reports:
        content = report_path.read_text(encoding="utf-8")
        bugs = parse_bug_sections(content)
        for bid, binfo in bugs.items():
            if bid not in all_bugs:
                all_bugs[bid] = {**binfo, "source_report": report_path.name}

    if bug_id not in all_bugs:
        print(f"❌ BUG-ID {bug_id} 未在RCA报告中找到")
        print(f"   可用BUG-ID: {', '.join(sorted(all_bugs.keys()))}")
        sys.exit(2)

    bug = all_bugs[bug_id]
    test_info = check_test_coverage(bug_id)

    print(f"{'='*60}")
    print(f"BUG-ID: {bug_id}")
    print(f"标题: {bug['title']}")
    print(f"来源报告: {bug['source_report']}")
    print(f"{'='*60}")
    print()
    print("── RCA字段完整性 ──")
    for field in RCA_REQUIRED_FIELDS:
        status = "✅" if bug["fields"].get(field) else "❌"
        print(f"  {status} {field}")
    print()
    print(f"── RCA结论: {bug['rca_result']} ──")
    print()
    print("── 防护UT检查 ──")
    if test_info["has_ut"]:
        print(f"  ✅ 有防护UT")
        print(f"  测试文件: {test_info['test_file']}")
        print(f"  匹配关键词: {', '.join(test_info['matched_keywords'])}")
    else:
        print(f"  ❌ 无防护UT")
        print(f"  原因: {test_info['reason']}")
    print()
    print("── RCA详情 ──")
    print(bug["section_text"][:2000])
    if len(bug["section_text"]) > 2000:
        print("... (截断，完整内容请查看报告文件)")


def print_results_table(results: list[dict]):
    """以表格形式打印检查结果"""
    print()
    print("╔" + "═"*78 + "╗")
    print("║" + " RCA完整性检查报告".center(76) + "║")
    print("╠" + "═"*78 + "╣")
    print(f"║ {'BUG-ID':<12} {'RCA结论':<10} {'字段完整':<10} {'防护UT':<8} {'最终状态':<10} {'描述':<24} ║")
    print("╠" + "═"*78 + "╣")

    pass_count = 0
    fail_count = 0
    for r in results:
        rca = r["rca_result"]
        fields = "✅" if r["fields_complete"] else "❌"
        ut = "✅" if r["has_ut"] else "❌"
        final = r["final_status"]
        icon = "✅" if final == "PASS" else "❌"

        if final == "PASS":
            pass_count += 1
        else:
            fail_count += 1

        title_short = r["title"][:22] + ".." if len(r["title"]) > 24 else r["title"]
        print(f"║ {r['bug_id']:<12} {rca:<10} {fields:<10} {ut:<8} {icon} {final:<7} {title_short:<24} ║")

    print("╠" + "═"*78 + "╣")
    total = len(results)
    print(f"║ 总计: {total}  ✅ PASS: {pass_count}  ❌ FAIL: {fail_count}".ljust(78) + "║")
    print("╚" + "═"*78 + "╝")

    # 打印FAIL详情
    fails = [r for r in results if r["final_status"] == "FAIL"]
    if fails:
        print()
        print("── FAIL详情 ──")
        for r in fails:
            print(f"\n  ❌ {r['bug_id']}: {r['title']}")
            if not r["fields_complete"]:
                print(f"     缺失字段: {', '.join(r['missing_fields'])}")
            if not r["has_ut"]:
                print(f"     缺防护UT: {r['ut_reason']}")
            if r["rca_result"] == "FAIL":
                print(f"     RCA结论为FAIL（防护UT不够，需补）")


def main():
    parser = argparse.ArgumentParser(description="RCA完整性检查脚本")
    parser.add_argument("--bug-id", type=str, default=None,
                        help="查看单个BUG的RCA详情（如 BUG-001）")
    parser.add_argument("--json", action="store_true",
                        help="以JSON格式输出（供CI集成）")
    args = parser.parse_args()

    if args.bug_id:
        print_single_bug_detail(args.bug_id)
        return

    results = run_check()

    if args.json:
        print(json.dumps(results, ensure_ascii=False, indent=2))
    else:
        print_results_table(results)

    # 有FAIL则退出码非0
    has_fail = any(r["final_status"] == "FAIL" for r in results)
    if has_fail:
        print("\n❌ 存在FAIL项，阻止发布！请补全RCA或防护UT后重试。")
        sys.exit(1)
    else:
        print("\n✅ 所有BUG RCA完整，防护UT齐全，可以发布。")
        sys.exit(0)


if __name__ == "__main__":
    main()
