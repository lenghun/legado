#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""给全局 gitnexus 打 ArkTS 补丁：让 .ets 走 TypeScript 解析器。

为什么需要：GitNexus 1.6.12 的 TypeScript provider 只认 .ts/.tsx/.mts/.cts，
.ets（HarmonyOS ArkTS）会被当成普通文件索引 —— 结果是"文件在、符号没有"，
context/impact 全查不到。补两处扩展名即可：

  1) dist/_shared/language-detection.js 的 EXTENSION_MAP（决定"这个文件是什么语言"）
  2) dist/core/ingestion/languages/typescript.js 的 extensions（provider 自报）

注意：`npm i -g gitnexus` 升级会覆盖补丁 —— 升级后重跑本脚本 + `gitnexus analyze . --no-parse-cache`。

用法：python tools/patch-gitnexus-ets.py [gitnexus_dist_dir]
"""
import io, os, re, subprocess, sys

def find_dist():
    if len(sys.argv) > 1:
        return sys.argv[1]
    # npm 在 Git Bash 下可能是 npm.cmd；用 shell 调用避免 WinError 2
    out = subprocess.run('npm root -g', shell=True, capture_output=True, text=True).stdout.strip()
    if not out:
        out = os.path.join(os.environ.get('APPDATA', ''), 'npm', 'node_modules')
    return os.path.join(out, 'gitnexus', 'dist')

def patch(path, old, new, label):
    if not os.path.exists(path):
        print('[skip] 未找到', path); return False
    s = io.open(path, encoding='utf-8').read()
    if new.strip() in s or "'.ets'" in s.split(old)[0][-200:]:
        print('[ok] 已打过补丁:', label); return False
    if old not in s:
        print('[fail] 模式不匹配:', label); return False
    io.open(path, 'w', encoding='utf-8', newline='').write(s.replace(old, new, 1))
    print('[patched]', label); return True

def main():
    dist = find_dist()
    print('gitnexus dist =', dist)
    changed = 0
    changed += patch(os.path.join(dist, '_shared/language-detection.js'),
                     "[SupportedLanguages.TypeScript]: ['.ts', '.tsx', '.mts', '.cts'],",
                     "[SupportedLanguages.TypeScript]: ['.ts', '.tsx', '.mts', '.cts', '.ets'], // ArkTS（HarmonyOS）",
                     'EXTENSION_MAP')
    changed += patch(os.path.join(dist, 'core/ingestion/languages/typescript.js'),
                     "extensions: ['.ts', '.tsx', '.mts', '.cts'],",
                     "extensions: ['.ts', '.tsx', '.mts', '.cts', '.ets'], // ArkTS（HarmonyOS）",
                     'typescript provider extensions')
    print('完成，改动文件数:', changed)
    if changed:
        print('下一步：gitnexus analyze . --no-parse-cache')

if __name__ == '__main__':
    main()
