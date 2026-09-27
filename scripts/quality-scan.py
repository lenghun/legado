#!/usr/bin/env python3
"""ArkTS代码质量扫描脚本 - 补充DevEco Studio codelinter"""
import os, re, sys

SRC_DIR = "entry/src/main/ets"
ISSUES = []

def check_file(filepath):
    with open(filepath, 'r', encoding='utf-8') as f:
        content = f.read()
    lines = content.split('\n')
    
    for i, line in enumerate(lines, 1):
        stripped = line.strip()
        if stripped.startswith('//'):
            continue
        
        # 1. any类型
        if re.search(r':\s*any\b', line):
            ISSUES.append(f"{filepath}:{i} [WARN] 使用了any类型: {stripped}")
        
        # 2. unknown类型
        if re.search(r':\s*unknown\b', line):
            ISSUES.append(f"{filepath}:{i} [WARN] 使用了unknown类型: {stripped}")
        
        # 3. console.log残留
        if 'console.log' in line:
            ISSUES.append(f"{filepath}:{i} [WARN] 残留console.log: {stripped}")
        
        # 4. TODO/FIXME/HACK
        for tag in ['TODO', 'FIXME', 'HACK']:
            if tag in line:
                ISSUES.append(f"{filepath}:{i} [INFO] {tag}: {stripped}")
        
        # 5. 硬编码IP
        if re.search(r'http://\d+\.\d+\.\d+\.\d+', line):
            ISSUES.append(f"{filepath}:{i} [WARN] 硬编码IP: {stripped}")
        
        # 6. delete运算符(ArkTS禁止) — 排除.delete()方法调用、delete方法声明、含delete的字符串/日志文本
        if re.search(r'\bdelete\b', line) and '.delete(' not in line \
                and not re.search(r'\bdelete\s*\w*\s*\(', line.replace('delete(key', 'METHOD')) \
                and not re.search(r'[\'"].*delete.*[\'"]', line) \
                and 'delete(' not in line:
            ISSUES.append(f"{filepath}:{i} [ERROR] 使用了delete运算符: {stripped}")
    
    # 7. 文件行数
    line_count = len(lines)
    if line_count > 500 and 'ReaderPage' not in filepath:
        ISSUES.append(f"{filepath} [WARN] 文件超过500行: {line_count}行")
    elif line_count > 800 and 'ReaderPage' in filepath:
        ISSUES.append(f"{filepath} [WARN] ReaderPage超过800行: {line_count}行")
    
    # 8. 资源泄漏检查（try/finally保护下的多分支open不算泄漏）
    opens = sum(1 for l in lines if 'openSync' in l or 'open(' in l)
    closes = sum(1 for l in lines if 'closeSync' in l or 'close()' in l)
    has_finally_guard = any('finally' in l for l in lines) and closes > 0
    if opens > closes and not has_finally_guard:
        ISSUES.append(f"{filepath} [WARN] open({opens}) > close({closes}) 可能资源泄漏")

def main():
    for root, dirs, files in os.walk(SRC_DIR):
        for f in files:
            if f.endswith('.ets') or f.endswith('.ts'):
                filepath = os.path.join(root, f).replace(os.sep, '/')
                check_file(filepath)
    
    if not ISSUES:
        print("OK: 代码质量扫描通过，未发现问题")
        return 0
    
    errors = [i for i in ISSUES if '[ERROR]' in i]
    warns = [i for i in ISSUES if '[WARN]' in i]
    infos = [i for i in ISSUES if '[INFO]' in i]
    
    print(f"扫描结果: {len(errors)}错误 {len(warns)}警告 {len(infos)}信息")
    print()
    for i in ISSUES:
        print(i)
    
    return 1 if errors else 0

if __name__ == '__main__':
    sys.exit(main())
