#!/usr/bin/env python3
"""
第0层自动化检查脚本 — 开源听书项目
每次改完代码必须跑，不通过不允许提交。

使用：python scripts/lint-check.py
"""

import os
import re
import sys
import subprocess
from pathlib import Path

# ============ 配置 ============

PROJECT_ROOT = Path("E:/workspace/read-listen")
ETS_DIR = PROJECT_ROOT / "entry/src/main/ets"
MAX_LINES = 500  # 统一所有文件 500 行限制

errors = []
warnings = []
passes = []

def error(file, line, msg):
    errors.append(f"  [ERROR] {file}:{line} — {msg}")

def warn(file, line, msg):
    warnings.append(f"  [WARN]  {file}:{line} — {msg}")

def ok(msg):
    passes.append(f"  [OK]    {msg}")

# ============ 检查项 ============

def check_file_lines():
    """1. 所有 .ets 文件 ≤ 500 行"""
    for f in ETS_DIR.rglob("*.ets"):
        if "ohosTest" in str(f) or "node_modules" in str(f) or "build" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            lines = sum(1 for _ in fh)
        if lines > MAX_LINES:
            rel = f.relative_to(PROJECT_ROOT)
            error(str(rel), lines, f"文件 {lines} 行，超过 {MAX_LINES} 行限制")
    ok(f"文件行数检查完成（限制 {MAX_LINES}）")

def check_arkts_strict():
    """2. ArkTS 严格模式违规（catch(e) 不检查 — ArkTS 不支持 catch 类型标注）"""
    patterns = [
        (r'\bany\b(?!.*兼容)', "禁止 any 类型"),
        (r'\bunknown\b(?!.*兼容)', "禁止 unknown 类型"),
        (r"^\s*delete\s+\w", "禁止 delete 操作符"),  # 仅匹配语句级delete x;操作符。排除: deleteSync(API)、'delete failed'(字符串)、delete(key)(方法名)
        (r'@ts-ignore', "禁止 @ts-ignore"),
        (r'as\s+any', "禁止 as any"),
    ]
    for f in ETS_DIR.rglob("*.ets"):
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
    for f in ETS_DIR.rglob("*.ets"):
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
    """4. setTimeout 必须有对应 clearTimeout"""
    for f in ETS_DIR.rglob("*.ets"):
        if "ohosTest" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            content = fh.read()
        set_count = len(re.findall(r'setTimeout', content))
        clear_count = len(re.findall(r'clearTimeout', content))
        # 组件销毁时 TTS/shutdown 自动清理的不算
        # 允许 set > clear，但差值大于 2 时告警
        if set_count > clear_count + 2:
            rel = f.relative_to(PROJECT_ROOT)
            warn(str(rel), 0, f"setTimeout({set_count}) 比 clearTimeout({clear_count}) 多 {set_count - clear_count} 个")
    ok("setTimeout/clearTimeout 配对检查完成")

def check_hardcoded_urls():
    """5. 硬编码 URL 检查"""
    safe_urls = ['test.example', 'test.com', 'tauri.test', 'example.com', 'atomgit.com']
    for f in ETS_DIR.rglob("*.ets"):
        if "ohosTest" in str(f) or "SelfTest" in f.name:
            continue
        with open(f, encoding='utf-8') as fh:
            for i, line in enumerate(fh, 1):
                urls = re.findall(r'https?://[^\s\'"]+', line)
                for url in urls:
                    if not any(s in url for s in safe_urls):
                        rel = f.relative_to(PROJECT_ROOT)
                        warn(str(rel), i, f"硬编码 URL: {url}")
    ok("硬编码 URL 检查完成")

def check_url_protocol():
    """6. HTTP 请求必须校验 URL 协议"""
    for f in ETS_DIR.rglob("*.ets"):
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
    for f in ETS_DIR.rglob("*.ets"):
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
    """9. 检查未使用的 import（简化版）"""
    for f in ETS_DIR.rglob("*.ets"):
        if "ohosTest" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            lines = fh.readlines()
        for i, line in enumerate(lines, 1):
            m = re.match(r'^import\s+\{([^}]+)\}\s+from', line)
            if m:
                imports = [x.strip() for x in m.group(1).split(',')]
                content = ''.join(lines[i:])  # import 之后的代码
                for imp in imports:
                    if imp and imp not in content:
                        rel = f.relative_to(PROJECT_ROOT)
                        warn(str(rel), i, f"import '{imp}' 可能未使用")
    ok("import 使用检查完成")

def check_method_consistency():
    """10. 同类调用方一致性检查 — 改了方法定义后检查所有调用点"""
    # 检查 updatePositionAndPage 是否完全替代了 updatePosition+updatePage
    # 如果存在 updatePositionAndPage 定义，但还有裸 updatePosition+updatePage 连续调用
    all_content = ""
    for f in ETS_DIR.rglob("*.ets"):
        if "ohosTest" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            all_content += fh.read()
    
    if 'updatePositionAndPage' in all_content:
        # 检查是否还有连续的 updatePosition + updatePage 调用
        for f in ETS_DIR.rglob("*.ets"):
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
    for f in ETS_DIR.rglob("*.ets"):
        if "ohosTest" in str(f):
            continue
        with open(f, encoding='utf-8') as fh:
            for i, line in enumerate(fh, 1):
                if re.search(r'console\.(log|warn|error|info)\(', line):
                    rel = f.relative_to(PROJECT_ROOT)
                    error(str(rel), i, "残留 console.log")
    ok("console.log 残留检查完成")

def check_dead_code():
    """12. 死代码检查 — 已知未使用的文件"""
    known_dead = {
        "Logger.ets": "Logger 类完全未使用",
        "TTSAudioHelper.ets": "v2 废弃，AVSessionManager 内联了实现",
        "BridgeObject.ets": "bridge 使用 URL 拦截而非 javaScriptProxy",
    }
    for f in ETS_DIR.rglob("*.ets"):
        if "ohosTest" in str(f):
            continue
        for dead_file, reason in known_dead.items():
            if f.name == dead_file:
                rel = f.relative_to(PROJECT_ROOT)
                warn(str(rel), 0, f"死代码: {reason}")
    ok("死代码检查完成")

def check_version_consistency():
    """13. 版本号一致性 — app.json5 和 SettingsView 必须一致"""
    app_json5 = PROJECT_ROOT / "AppScope/app.json5"
    settings = ETS_DIR / "pages/SettingsView.ets"
    
    version_app = None
    version_settings = None
    
    with open(app_json5, encoding='utf-8') as fh:
        for line in fh:
            m = re.search(r'"versionName"\s*:\s*"([^"]+)"', line)
            if m:
                version_app = m.group(1)
    
    with open(settings, encoding='utf-8') as fh:
        settings_content = fh.read()

    # SettingsView 引用 APP_VERSION 常量 → 实际值从 StyleSpec.ets 读取
    m = re.search(r"SettingRow\('版本',\s*(?:APP_VERSION|'([^']+)')", settings_content)
    if m:
        if m.group(1):
            version_settings = m.group(1)
        else:
            style_spec = ETS_DIR / "common/StyleSpec.ets"
            with open(style_spec, encoding='utf-8') as sf:
                ms = re.search(r"APP_VERSION(?::\s*string)?\s*=\s*'([^']+)'", sf.read())
            version_settings = ms.group(1) if ms else 'APP_VERSION'
    
    if version_app and version_settings:
        if version_app != version_settings:
            error("version", 0, f"版本号不一致: app.json5={version_app} SettingsView={version_settings}")
    ok(f"版本号一致性检查（app.json5={version_app}, SettingsView={version_settings}）")

def check_permissions_consistency():
    """14. module.json5 权限与代码使用一致性"""
    module_json = PROJECT_ROOT / "entry/src/main/module.json5"
    with open(module_json, encoding='utf-8') as fh:
        content = fh.read()
    
    declared_perms = re.findall(r'"name"\s*:\s*"(ohos\.permission\.[A-Z_]+)"', content)
    
    # 检查代码中实际使用的权限
    all_code = ""
    for f in ETS_DIR.rglob("*.ets"):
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
                              capture_output=True, text=True, timeout=30,
                              shell=True)
        if 'Not initialized' in result.stdout:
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
    """17. 文档与代码一致性 — 检查设计文档中提到的文件/方法是否还存在"""
    docs_dir = PROJECT_ROOT / "docs"
    if not docs_dir.exists():
        warn("docs", 0, "docs 目录不存在")
        return
    
    # 收集代码中所有公开方法名
    code_methods = set()
    for f in ETS_DIR.rglob("*.ets"):
        with open(f, encoding='utf-8') as fh:
            content = fh.read()
        # 提取 export function 和 类方法
        methods = re.findall(r'(?:export\s+)?(?:async\s+)?function\s+(\w+)', content)
        methods += re.findall(r'(?:public|private|static)?\s*(?:async\s+)?(\w+)\s*\([^)]*\)\s*:', content)
        code_methods.update(methods)
    
    # 检查文档中引用的方法名
    for f in docs_dir.rglob("*.md"):
        with open(f, encoding='utf-8') as fh:
            doc_content = fh.read()
        # 找反引号中的方法调用（如 `setPage()` `speakPreloaded()`）
        doc_methods = re.findall(r'`(\w+)\(\)`', doc_content)
        for m in doc_methods:
            if m not in code_methods and m not in ['console.log', 'print', 'setTimeout', 'clearTimeout']:
                # 只告警，不报错
                rel = f.relative_to(PROJECT_ROOT)
                warn(str(rel), 0, f"文档引用方法 `{m}()` 但代码中可能不存在")
    ok("文档与代码一致性检查完成")

# ============ 执行 ============

def main():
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
        check_dead_code,
        check_version_consistency,
        check_permissions_consistency,
        check_string_json_consistency,
        check_doc_code_consistency,
        check_codegraph_status,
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
        print(f"❌ 检查未通过：{len(errors)} 个错误，{len(warnings)} 个警告")
        sys.exit(1)
    else:
        print(f"\n{'='*60}")
        print(f"✅ 检查通过：{len(passes)} 项通过，{len(warnings)} 个警告")
        sys.exit(0)

if __name__ == '__main__':
    main()
