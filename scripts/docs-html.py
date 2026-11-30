#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""把 docs/、README、tasks/ 下的 Markdown 生成一套可离线浏览的 HTML 文档站。

用法：
    python scripts/docs-html.py            # 生成到 docs-html/
    python scripts/docs-html.py --out DIR  # 自定义输出目录

设计取舍：
- 只依赖 python-markdown（本机已装 3.10），不引前端构建链；
- 每页自带侧栏 + 本页目录，跨文档 .md 链接改写成 .html，锚点保留；
- 架构图（docs/architecture/architecture.html，archify 产物）原样复制并放到导航第一位。
"""
from __future__ import annotations

import argparse
import html
import json
import re
import shutil
import sys
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

import markdown

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUT = ROOT / "docs-html"
DIAGRAM_SRC = ROOT / "docs" / "architecture" / "architecture.html"

GROUPS = [
    ("项目总览", ["README.md", "docs/README.md", "docs/context.md"]),
    ("架构", ["docs/architecture"]),
    ("决策记录", ["docs/adr"]),
    ("用户用例", ["docs/usecases"]),
    ("研发流程", ["docs/workflow"]),
    ("任务与验收", ["tasks"]),
]

CSS = """
:root{
  --bg:#0e1116; --panel:#151a21; --fg:#e6edf3; --muted:#93a1b1; --border:#232b36;
  --accent:#4c9aff; --code:#0b0f14; --ok:#3fb950; --warn:#d29922;
}
@media (prefers-color-scheme: light){
  :root{ --bg:#ffffff; --panel:#f6f8fa; --fg:#1f2328; --muted:#59636e; --border:#d8dee4;
         --accent:#0969da; --code:#f6f8fa; --ok:#1a7f37; --warn:#9a6700; }
}
*{box-sizing:border-box}
html,body{margin:0;padding:0;background:var(--bg);color:var(--fg);
  font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Microsoft YaHei",sans-serif;
  font-size:15px;line-height:1.75}
a{color:var(--accent);text-decoration:none}
a:hover{text-decoration:underline}
.layout{display:grid;grid-template-columns:280px minmax(0,1fr)}
nav.side{position:sticky;top:0;align-self:start;background:var(--panel);
  border-right:1px solid var(--border);padding:18px 14px}
nav.side .brand{font-weight:700;font-size:16px;margin:0 0 4px}
nav.side .sub{color:var(--muted);font-size:12px;margin-bottom:14px}
nav.side input{width:100%;padding:7px 9px;border:1px solid var(--border);border-radius:7px;
  background:var(--bg);color:var(--fg);font-size:13px;margin-bottom:12px}
nav.side h4{margin:16px 0 6px;font-size:11px;letter-spacing:.08em;color:var(--muted);
  text-transform:uppercase}
nav.side a{display:block;padding:4px 8px;border-radius:6px;color:var(--fg);font-size:13.5px}
nav.side a:hover{background:var(--bg);text-decoration:none}
nav.side a.active{background:color-mix(in srgb,var(--accent) 18%,transparent);color:var(--accent)}
main{padding:34px 46px 80px;max-width:1040px}
.crumb{font-size:12.5px;color:var(--muted);margin-bottom:10px}
h1{font-size:30px;line-height:1.3;margin:0 0 14px;border-bottom:1px solid var(--border);padding-bottom:12px}
h2{font-size:22px;margin:32px 0 12px;padding-bottom:6px;border-bottom:1px solid var(--border)}
h3{font-size:17px;margin:24px 0 10px}
h4{font-size:15px;margin:20px 0 8px}
p{margin:10px 0}
blockquote{margin:14px 0;padding:10px 14px;border-left:3px solid var(--accent);
  background:var(--panel);color:var(--muted);border-radius:0 8px 8px 0}
table{border-collapse:collapse;width:100%;margin:14px 0;font-size:13.5px;display:block;overflow-x:auto}
th,td{border:1px solid var(--border);padding:7px 10px;text-align:left;vertical-align:top}
th{background:var(--panel);font-weight:600}
tr:nth-child(even) td{background:color-mix(in srgb,var(--panel) 45%,transparent)}
code{font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;font-size:12.5px;
  background:var(--code);border:1px solid var(--border);border-radius:5px;padding:1px 5px}
pre{background:var(--code);border:1px solid var(--border);border-radius:10px;padding:14px 16px;
  overflow:auto;line-height:1.6}
pre code{border:0;background:transparent;padding:0;font-size:12.8px}
ul,ol{padding-left:24px}
li{margin:4px 0}
hr{border:0;border-top:1px solid var(--border);margin:26px 0}
.toc{background:var(--panel);border:1px solid var(--border);border-radius:10px;
  padding:12px 16px;margin:0 0 22px;font-size:13px}
.toc .cap{font-size:11px;color:var(--muted);letter-spacing:.08em;margin-bottom:6px}
.toc ul{margin:0;padding-left:18px}
.meta{color:var(--muted);font-size:12px;margin-top:36px;border-top:1px solid var(--border);padding-top:12px}
.hero{background:linear-gradient(135deg,color-mix(in srgb,var(--accent) 22%,transparent),transparent 70%);
  border:1px solid var(--border);border-radius:14px;padding:22px 24px;margin-bottom:26px}
.hero h1{border:0;margin:0 0 6px;padding:0;font-size:30px}
.hero p{color:var(--muted);margin:0}
.cards{display:grid;grid-template-columns:repeat(auto-fill,minmax(250px,1fr));gap:14px;margin:14px 0 26px}
.card{display:block;background:var(--panel);border:1px solid var(--border);border-radius:12px;
  padding:14px 16px;color:var(--fg)}
.card:hover{border-color:var(--accent);text-decoration:none}
.card .t{font-weight:600;font-size:14.5px;margin-bottom:4px}
.card .d{color:var(--muted);font-size:12.5px}
.diagram{display:block;background:var(--panel);border:1px solid var(--border);border-radius:12px;
  padding:16px 18px;margin:0 0 26px;color:var(--fg)}
.diagram .t{font-weight:700;font-size:15px}
.diagram .d{color:var(--muted);font-size:12.5px;margin-top:4px}
.count{color:var(--muted);font-size:12px;margin-left:8px;font-weight:400}
@media (max-width:900px){.layout{grid-template-columns:1fr}nav.side{position:static;height:auto}}
"""

SEARCH_JS = """
document.addEventListener('input', function(e){
  if(!e.target.matches('nav.side input')) return;
  var q = e.target.value.trim().toLowerCase();
  document.querySelectorAll('nav.side a[data-nav]').forEach(function(a){
    a.style.display = (!q || a.textContent.toLowerCase().indexOf(q) >= 0) ? '' : 'none';
  });
});
"""


@dataclass
class Doc:
    src: Path
    rel: str            # 相对仓库根，POSIX
    out_rel: str        # 相对输出根，POSIX，.html
    title: str
    group: str


def read_text(p: Path) -> str:
    for enc in ("utf-8", "utf-8-sig", "gbk"):
        try:
            return p.read_text(encoding=enc)
        except UnicodeDecodeError:
            continue
    return p.read_text(encoding="utf-8", errors="replace")


def first_heading(text: str, fallback: str) -> str:
    m = re.search(r"^#\s+(.+?)\s*$", text, re.MULTILINE)
    if m:
        return re.sub(r"[`*_]", "", m.group(1)).strip()
    return fallback


def collect() -> list[Doc]:
    docs: list[Doc] = []
    seen: set[str] = set()

    def add(path: Path, group: str) -> None:
        rel = path.relative_to(ROOT).as_posix()
        if rel in seen:
            return
        seen.add(rel)
        out_rel = rel[:-3] + ".html" if rel.endswith(".md") else rel
        if rel == "README.md":
            out_rel = "README.html"
        docs.append(Doc(path, rel, out_rel, first_heading(read_text(path), path.stem), group))

    for group, entries in GROUPS:
        for entry in entries:
            p = ROOT / entry
            if p.is_file() and p.suffix == ".md":
                add(p, group)
            elif p.is_dir():
                for f in sorted(p.glob("*.md")):
                    add(f, group)
    return docs


def rewrite_links(fragment: str) -> str:
    def repl(m: re.Match[str]) -> str:
        href = m.group(1)
        if re.match(r"^(https?:|mailto:|#|/)" , href):
            return m.group(0)
        base, _, anchor = href.partition("#")
        if base.endswith(".md"):
            base = base[:-3] + ".html"
        return 'href="%s%s"' % (base, ("#" + anchor) if anchor else "")

    return re.sub(r'href="([^"]+)"', repl, fragment)


def render_page(doc: Doc, body: str, toc: str, nav: str, version: str) -> str:
    title = html.escape(doc.title)
    crumb = html.escape(doc.rel)
    toc_html = ""
    if toc:
        toc_html = '<div class="toc"><div class="cap">本页目录</div>%s</div>' % toc
    return f"""<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title} · 开源听书文档</title>
<style>{CSS}</style></head>
<body><div class="layout">
<nav class="side">
  <div class="brand">开源听书 · 文档</div>
  <div class="sub">v{html.escape(version)} · Markdown 可视化</div>
  <input type="search" placeholder="过滤文档…" aria-label="过滤文档">
  {nav}
</nav>
<main>
  <div class="crumb">{crumb}</div>
  {toc_html}
  {body}
  <div class="meta">源文件 <code>{crumb}</code> · 由 <code>scripts/docs-html.py</code> 生成</div>
</main>
</div><script>{SEARCH_JS}</script></body></html>"""


def build_nav(docs: list[Doc], current: str | None, prefix: str = "") -> str:
    groups: dict[str, list[Doc]] = {}
    for d in docs:
        groups.setdefault(d.group, []).append(d)
    out = []
    for group, _ in GROUPS:
        items = groups.get(group, [])
        if not items:
            continue
        out.append(f"<h4>{html.escape(group)}<span class='count'>{len(items)}</span></h4>")
        for d in items:
            cls = " class=\"active\"" if d.out_rel == current else ""
            label = html.escape(d.title if len(d.title) <= 26 else d.title[:25] + "…")
            out.append(f'<a data-nav href="{prefix}{html.escape(d.out_rel)}"{cls}>{label}</a>')
    out.insert(0, f'<h4>图示</h4><a data-nav href="{prefix}docs/architecture/architecture.html">系统架构图（交互）</a>')
    return "\n".join(out)


def build_index(docs: list[Doc], version: str, generated: str) -> str:
    groups: dict[str, list[Doc]] = {}
    for d in docs:
        groups.setdefault(d.group, []).append(d)
    sections = []
    for group, _ in GROUPS:
        items = groups.get(group, [])
        if not items:
            continue
        cards = "\n".join(
            f'<a class="card" href="{html.escape(d.out_rel)}"><div class="t">{html.escape(d.title)}</div>'
            f'<div class="d">{html.escape(d.rel)}</div></a>' for d in items
        )
        sections.append(f"<h2>{html.escape(group)}<span class='count'>{len(items)} 篇</span></h2><div class='cards'>{cards}</div>")
    return f"""<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>开源听书 · 文档总览</title><style>{CSS}</style></head>
<body><div class="layout">
<nav class="side">
  <div class="brand">开源听书 · 文档</div>
  <div class="sub">v{html.escape(version)} · 共 {len(docs)} 篇</div>
  <input type="search" placeholder="过滤文档…" aria-label="过滤文档">
  {build_nav(docs, 'index.html')}
</nav>
<main>
  <div class="hero"><h1>开源听书 · 文档总览</h1>
    <p>HarmonyOS NEXT 小说听书 App · ArkTS 严格模式 · 版本 v{html.escape(version)}</p></div>
  <a class="diagram" href="docs/architecture/architecture.html">
    <div class="t">系统架构图 →</div>
    <div class="d">entry → 编排层 → 5 个 HAR → 系统能力；archify 生成，可交互、可切深浅色、可导出 SVG。</div>
  </a>
  {''.join(sections)}
  <div class="meta">生成于 {html.escape(generated)} · 源文件为仓库内 Markdown · 重新生成：<code>python scripts/docs-html.py</code></div>
</main>
</div><script>{SEARCH_JS}</script></body></html>"""


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    args = ap.parse_args()
    out = Path(args.out).resolve()

    version = "?"
    app_json = ROOT / "AppScope" / "app.json5"
    if app_json.exists():
        m = re.search(r'"versionName"\s*:\s*"([^"]+)"', read_text(app_json))
        if m:
            version = m.group(1)

    docs = collect()
    if not docs:
        print("no markdown found", file=sys.stderr)
        return 1

    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)

    md = markdown.Markdown(extensions=["tables", "fenced_code", "toc", "sane_lists", "attr_list"])
    generated = datetime.now().strftime("%Y-%m-%d %H:%M")

    for d in docs:
        md.reset()
        body = md.convert(read_text(d.src))
        body = rewrite_links(body)
        toc = rewrite_links(md.toc) if md.toc else ""
        # python-markdown 的 toc 自带一层 <div class="toc">，页面模板还会再包一层，这里剥掉外层
        toc = re.sub(r'^<div class="toc">\s*', "", toc)
        toc = re.sub(r"\s*</div>\s*$", "", toc)
        prefix = "../" * d.out_rel.count("/")
        nav = build_nav(docs, d.out_rel, prefix)
        page = render_page(d, body, toc, nav, version)
        target = out / d.out_rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(page, encoding="utf-8")

    (out / "index.html").write_text(build_index(docs, version, generated), encoding="utf-8")

    if DIAGRAM_SRC.exists():
        dst = out / "docs" / "architecture" / "architecture.html"
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(DIAGRAM_SRC, dst)
    else:
        print("warn: architecture diagram missing: %s" % DIAGRAM_SRC, file=sys.stderr)

    total = sum(p.stat().st_size for p in out.rglob("*") if p.is_file())
    print("generated %d pages -> %s (%.1f KB)" % (len(docs), out, total / 1024))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
