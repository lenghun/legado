#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""arkui-audit.py — 按 ArkUI/ArkTS 规则做静态审查（吸收自 Open Code Review 内置规则包）。

检查项（均来自 docs/architecture/arkui-review-rules.md）：
  A1 生命周期定时器未释放：aboutToAppear 里有 setTimeout/setInterval，组件内无 clear*
  A2 build() 内副作用：build 方法体里出现网络请求/定时器
  A3 @State 数组原地修改（只查 UI 文件里被 @State 标记的字段）
  A4 ForEach 用于 @State/@Prop 数组（应改 LazyForEach）
  A5 硬编码中文文案（Text('中文')）
  A6 @Prop 字段被直接赋值（@Prop 单向）
  A7 @State 对象属性直接赋值（嵌套更新需 @Observed + @ObjectLink）

用法：
  python scripts/arkui-audit.py            # 有 finding 退出码 1
  python scripts/arkui-audit.py --warn     # 只报告（渐进接入）
  python scripts/arkui-audit.py --baseline # 打印各检查项计数
"""
import json
import os
import re
import sys

SCAN_DIR = 'entry/src/main/ets'
WARN_ONLY = '--warn' in sys.argv
BASELINE = '--baseline' in sys.argv
NL = chr(10)

TIMER_CALLS = ('setTimeout(', 'setInterval(')
CLEANUP_CALLS = ('clearTimeout(', 'clearInterval(')
SIDE_EFFECT_MARKERS = ('httpFetch(', 'setTimeout(', 'setInterval(')
MUTATE_METHODS = ('push(', 'pop(', 'splice(', 'unshift(', 'shift(', 'reverse(', 'sort(')

STATE_FIELD = re.compile(r'@State[^;' + NL + r']*?\b(\w+)\s*[:=]')
PROP_FIELD = re.compile(r'@Prop[^;' + NL + r']*?\b(\w+)\s*[:=]')
PROP_ARRAY = re.compile(r'@(?:State|Prop)[^;' + NL + r']*?\b(\w+)\s*:\s*\w+\[\]')
PROP_ASSIGN = re.compile(r'this\.(\w+)\s*=\s*[^=]')
NESTED_ASSIGN = re.compile(r'this\.(\w+)\.(\w+)\s*=\s*[^=]')
HARDCODED_TEXT = re.compile(r"\bText\(\s*'([^']*[\u4e00-\u9fa5][^']*)'")
STRUCT_DECL = re.compile(r'\bstruct\s+\w+')


def iter_files():
    for root, _, files in os.walk(SCAN_DIR):
        for f in sorted(files):
            if f.endswith('.ets'):
                yield os.path.join(root, f).replace(os.sep, '/')


def method_body(src, name):
    m = re.search(r'\b' + name + r'\s*\([^)]*\)\s*(?::\s*[^{]+)?\{', src)
    if not m:
        return ''
    i = m.end() - 1
    depth = 0
    for j in range(i, len(src)):
        if src[j] == '{':
            depth += 1
        elif src[j] == '}':
            depth -= 1
            if depth == 0:
                return src[i + 1:j]
    return src[i + 1:]


def any_of(text, needles):
    return any(n in text for n in needles)


def find_mutations(src, fields):
    out = []
    for line_no, line in enumerate(src.split(NL), start=1):
        if 'this.' not in line:
            continue
        for m in re.finditer(r'this\.(\w+)\.(\w+)\(', line):
            field, method = m.group(1), m.group(2)
            if field in fields and (method + '(') in MUTATE_METHODS:
                out.append('%d  this.%s.%s(' % (line_no, field, method))
    return out


def find_foreach_on_prop_array(src, arrays):
    out = []
    for line_no, line in enumerate(src.split(NL), start=1):
        idx = line.find('ForEach(')
        if idx < 0:
            continue
        tail = line[idx + len('ForEach('):]
        m = re.match(r'\s*this\.(\w+)', tail)
        if m and m.group(1) in arrays:
            out.append('%d  ForEach this.%s' % (line_no, m.group(1)))
    return out


def find_prop_assign(src, props):
    out = []
    for line_no, line in enumerate(src.split(NL), start=1):
        code = line.split('//')[0]
        for m in PROP_ASSIGN.finditer(code):
            if m.group(1) in props:
                out.append('%d  this.%s = ...' % (line_no, m.group(1)))
    return out


def find_nested_assign(src, states):
    out = []
    for line_no, line in enumerate(src.split(NL), start=1):
        code = line.split('//')[0]
        if '[' in code or '==' in code:
            continue
        for m in NESTED_ASSIGN.finditer(code):
            if m.group(1) in states:
                out.append('%d  this.%s.%s = ...' % (line_no, m.group(1), m.group(2)))
    return out


def load_allowlist():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'arkui-audit-allowlist.json')
    if not os.path.exists(path):
        return []
    with open(path, encoding='utf-8') as fh:
        return json.load(fh).get('allow', [])


def is_allowed(check, item, allow):
    for a in allow:
        if a.get('check') != check:
            continue
        if item.startswith(a.get('path', '')):
            return True
    return False


KEYS = ('A1_timer_leak', 'A2_build_side_effect', 'A3_state_mutation',
        'A4_foreach_biglist', 'A5_hardcoded_text', 'A6_prop_direct_assign',
        'A7_nested_state_assign')


def main():
    findings = {k: [] for k in KEYS}
    scanned = 0
    for path in iter_files():
        scanned += 1
        with open(path, encoding='utf-8', errors='replace') as fh:
            src = fh.read()

        appear = method_body(src, 'aboutToAppear')
        if any_of(appear, TIMER_CALLS) and not any_of(src, CLEANUP_CALLS):
            findings['A1_timer_leak'].append(path)

        build = method_body(src, 'build')
        if build and any_of(build, SIDE_EFFECT_MARKERS):
            head = build.strip().replace(NL, ' ')[:50]
            findings['A2_build_side_effect'].append('%s  (%s...)' % (path, head))

        is_ui = ('@Component' in src) or (STRUCT_DECL.search(src) is not None)
        if is_ui:
            states = set(STATE_FIELD.findall(src))
            props = set(PROP_FIELD.findall(src))
            arrays = set(PROP_ARRAY.findall(src))
            for hit in find_mutations(src, states):
                findings['A3_state_mutation'].append('%s:%s' % (path, hit))
            for hit in find_foreach_on_prop_array(src, arrays):
                findings['A4_foreach_biglist'].append('%s:%s' % (path, hit))
            for hit in find_prop_assign(src, props):
                findings['A6_prop_direct_assign'].append('%s:%s' % (path, hit))
            for hit in find_nested_assign(src, states):
                findings['A7_nested_state_assign'].append('%s:%s' % (path, hit))

        for m in HARDCODED_TEXT.finditer(src):
            line_no = src[:m.start()].count(NL) + 1
            findings['A5_hardcoded_text'].append('%s:%d  %s' % (path, line_no, m.group(1)[:24]))

    if BASELINE:
        for k in KEYS:
            print('%s=%d' % (k, len(findings[k])))
        print('total=%d' % sum(len(findings[k]) for k in KEYS))
        return 0

    allow = load_allowlist()
    for k in KEYS:
        findings[k] = [x for x in findings[k] if not is_allowed(k, x, allow)]

    total = sum(len(findings[k]) for k in KEYS)
    for k in KEYS:
        v = findings[k]
        if v:
            print('[%s] %d finding(s)' % (k, len(v)))
            for item in v[:20]:
                print('  - ' + item)
            print('')
    # 空转自检（2026-11-25）：扫描不到文件时 0 finding 是"没检查"而不是"没问题"。
    if scanned == 0:
        print('=== arkui-audit: FAIL 空转（%s 下未扫描到 .ets）===' % SCAN_DIR)
        return 1
    print('=== arkui-audit: %d finding(s)（扫描 %d 个 .ets）===' % (total, scanned))
    if WARN_ONLY:
        return 0
    return 0 if total == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
