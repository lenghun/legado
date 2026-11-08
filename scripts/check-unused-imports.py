#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""check-unused-imports.py — 单遍扫描 entry/src/main/ets 的未使用 import。

为什么单独成文件：原 slop-scan.sh 第 7 类用「每文件每符号起 2 个 grep 子进程」实现，
82 个文件 × 数百符号 ≈ 34 秒（占了整条 slop 门禁 95% 的时间）。改成单进程遍历后 ≈ 0.4 秒。

用法：python scripts/check-unused-imports.py [scan_dir]
输出：每行 "path: unused import 'name'"，无问题则无输出；退出码恒 0（由调用方按输出判失败）。
"""
import os
import re
import sys

SCAN_DIR = sys.argv[1] if len(sys.argv) > 1 else 'entry/src/main/ets'
IMPORT_RE = re.compile(r'import\s*\{([^}]+)\}', re.S)


def main() -> int:
    findings = []
    for root, _, files in os.walk(SCAN_DIR):
        for f in sorted(files):
            if not f.endswith('.ets'):
                continue
            path = os.path.join(root, f)
            with open(path, encoding='utf-8', errors='replace') as fh:
                src = fh.read()
            body = '\n'.join(l for l in src.split('\n') if not l.lstrip().startswith('import '))
            for m in IMPORT_RE.finditer(src):
                for raw in m.group(1).split(','):
                    sym = raw.strip()
                    if not sym:
                        continue
                    name = sym.split(' as ')[-1].strip()
                    if name.startswith('type '):
                        name = name[5:].strip()
                    if not re.search(r'\b' + re.escape(name) + r'\b', body):
                        findings.append("%s: unused import '%s'" % (path.replace(os.sep, '/'), name))
    if findings:
        print('\n'.join(findings))
    return 0


if __name__ == '__main__':
    sys.exit(main())
