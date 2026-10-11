# -*- coding: utf-8 -*-
"""花括号配对扫 Ability.test.ets 的 describe 块边界 → tests/node/_blocks.json"""
import json, re, sys, io

SRC = r"E:/workspace/read-listen/entry/src/ohosTest/ets/test/Ability.test.ets"
OUT = r"E:/workspace/read-listen/tests/node/_blocks.json"

src = io.open(SRC, "r", encoding="utf-8").read()
lines = src.split("\n")

# 去行注释做括号计数基准（保留原文行）
def strip_comments(line):
    line = re.sub(r"//.*", "", line)
    line = re.sub(r"/\*.*?\*/", "", line)
    return line

describe_re = re.compile(r"describe\s*\(\s*(['\"])((?:[^'\"]|\\.)*)\1\s*,\s*\(\s*\)\s*=>\s*$")

blocks = []  # {name, start_line(1-based), open_line, close_line}
stack = []   # (brace_depth_at_open, block)

depth = 0
i = 0
in_block_comment = False
n = len(src)
line_no = 1
pending = None  # describe match awaiting its '{'

while i < n:
    ch = src[i]
    nxt = src[i+1] if i+1 < n else ""
    if ch == "\n":
        line_no += 1
        i += 1
        continue
    if in_block_comment:
        if ch == "*" and nxt == "/":
            in_block_comment = False
            i += 2
        else:
            i += 1
        continue
    if ch == "/" and nxt == "/":
        while i < n and src[i] != "\n":
            i += 1
        continue
    if ch == "/" and nxt == "*":
        in_block_comment = True
        i += 2
        continue
    # string literals
    if ch in ("'", '"', "`"):
        q = ch
        i += 1
        while i < n:
            c = src[i]
            if c == "\\":
                i += 2
                continue
            if c == q:
                i += 1
                break
            if c == "\n":
                line_no += 1
            i += 1
        continue
    if ch == "{":
        depth += 1
        # is this a describe-open brace? check text from line start backwards
        ls = src.rfind("\n", 0, i) + 1
        prefix = strip_comments(src[ls:i])
        m = describe_re.search(prefix)
        if m and pending is None:
            # name might span lines; reconstruct: search backwards for 'describe'
            # simpler: find the describe( occurrence preceding
            dpos = prefix.rfind("describe")
            name_m = re.search(r"describe\s*\(\s*(['\"])((?:[^'\"\\]|\\.)*)\1", prefix[dpos:], re.S)
            name = name_m.group(2) if name_m else "?"
            stack.append({"name": name, "start_line": line_no, "open_line": line_no, "depth": depth})
        i += 1
        continue
    if ch == "}":
        if stack and depth == stack[-1]["depth"]:
            b = stack.pop()
            b["close_line"] = line_no
            blocks.append(b)
        depth -= 1
        i += 1
        continue
    i += 1

json.dump(blocks, io.open(OUT, "w", encoding="utf-8"), ensure_ascii=False, indent=1)

# count it() inside each block
for b in blocks:
    body = "\n".join(lines[b["start_line"]-1:b["close_line"]])
    b["it_count"] = len(re.findall(r"\bit\s*\(", body))

for b in sorted(blocks, key=lambda x: x["start_line"]):
    print(f'{b["start_line"]:5d}-{b["close_line"]:5d} it={b["it_count"]:3d}  {b["name"]}')
print(f"total blocks={len(blocks)} total_it={sum(b['it_count'] for b in blocks)}")
