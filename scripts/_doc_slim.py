#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""一次性文档瘦身脚本（可重复执行，幂等）：删过时文档 + 重建约束文档 + 修引用 + 重建索引。

规则：
- 只删「过程性 / 已被取代」的文档；删除前其有效结论已并入 constraints.md 或 design/34。
- 引用替换只做**精确字符串**替换，禁止跨行正则（防把表格行拼接）。
"""
import io, os, re, shutil

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)

def rd(p):
    with io.open(p, encoding='utf-8', errors='replace') as f:
        return f.read()

def wr(p, s):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with io.open(p, 'w', encoding='utf-8', newline='') as f:
        f.write(s)

# ---------- 1. analysis/02 → architecture/constraints.md ----------
src = rd('docs/analysis/02-架构约束.md')
head = """# 架构约束与实现细则（constraints）

> **读者**：改代码前必读。**不写**：行数上限（`line-counts.md`）、模块职责（`modules.md`）、
> 启动顺序（`overview.md`）、依赖不变量（`dependencies.md` §3）。
> **最后核验**：2026-11-06

---

## 一、分层与依赖方向

```
UI(pages/) → 业务(common/*Manager) → 纯函数(*Flow/*Parser/*Sort) → 基础设施(Storage/HttpHelper/FileLogger)
```

- 禁止反向依赖：Manager 不 import page；Storage 不 import Manager；纯函数不 import Manager
- UI 不得直连引擎实现（`BookSourceEngine`/`HttpHelper`/`ContentCache`/`SourceParser`）→ INV-01，depcruise 机器拦
- 规则引擎调用只经 `BookSourceEngine`（门面）→ `ArkBookSourceEngine`

---

"""
body = src[src.index('## 二、ArkTS 严格模式约束'):]
start = body.find('## 六、规则引擎约束')
if start >= 0:
    body = body[:start] + body[body.find('## 七、TTS 回调约束'):]
body = body.replace('## 三、单例模式与初始化顺序（已迁出）', '## 三、单例与初始化顺序')
body = body.replace('## 六、TTS 回调约束（**2026-11-03 按代码校正**：`playType:1` 系统播放）', '## 六、TTS 回调约束（`playType:1` 系统播放）')
body = body.replace('## 十一、纯函数提取规则（细则表已迁出）', '## 十一、纯函数提取规则')
body = re.sub(r'## 十三、StyleSpec 常量登记表[\s\S]*$', """## 十二、StyleSpec 常量

- 唯一色彩/尺寸常量入口：`common/StyleSpec.ets`（63 个在用常量）
- 禁止在组件里写字面颜色/尺寸；需要新值时先加进 StyleSpec 再引用
- 死常量判定：除 StyleSpec 自身外全工程零引用 → 删除
""", body)
wr('docs/architecture/constraints.md', head + body)

# ---------- 2. 删除过程性 / 被取代文档 ----------
dirs_to_remove = ['docs/reports', 'docs/archive', 'docs/analysis', '_briefs']
files_to_remove = [
    'docs/design/12-书源引擎.md', 'docs/design/19-设计审计清单.md',
    'docs/design/27-字号调节设计-2026-10-26.md', 'docs/design/32-播放状态机与事件溯源日志设计.md',
    'docs/design/33-音频架构审核报告.md', 'docs/design/DESIGN.md',
    'docs/workflow/06-代码图谱规则.md', 'docs/workflow/10-人工智能代码质量检查.md',
    'docs/workflow/12-SkillHub技能与代码审核流程.md', 'docs/workflow/13-自动化检查与验证流程.md',
    'docs/workflow/14-技能体系与研发流程.md', 'docs/workflow/15-研发流程提示词.md',
    'docs/workflow/16-看门狗设计经验最终版.md', 'docs/workflow/18-代码质量规则-精炼版.md',
    'docs/workflow/19-虚拟架构师-精简索引.md', 'docs/workflow/20-虚拟架构师知识库.md',
    'docs/workflow/README.md', 'docs/architecture/invariants.md',
]
for d in dirs_to_remove:
    shutil.rmtree(d, ignore_errors=True)
for f in files_to_remove:
    if os.path.exists(f):
        os.remove(f)

# ---------- 3. 精确替换引用（不跨行） ----------
REPL = [
    ('`docs/analysis/02-架构约束.md`', '`docs/architecture/constraints.md`'),
    ('`02-架构约束.md`', '`constraints.md`'),
    ('`docs/analysis/09-harmonyos音频知识归档.md`', '`docs/architecture/blackbox-capabilities.md`'),
    ('`docs/analysis/06-TTS锁屏问题架构分析.md`', '`docs/architecture/blackbox-capabilities.md`'),
    ('`docs/analysis/27-书源系统摸底报告.md`', '`docs/design/34-规则引擎ArkTS化-L4.md`'),
    ('`docs/analysis/08-loopback被VPN驱动阻断.md`', '`docs/workflow/04-部署流程.md`'),
    ('`docs/design/12-书源引擎.md`', '`docs/design/34-规则引擎ArkTS化-L4.md`'),
    ('`04-错题记录.md`', '`docs/architecture/constraints.md`'),
    ('`03-踩坑笔记.md`', '`docs/architecture/constraints.md`'),
]
DEL_TOKENS = ['`docs/reports/', '`docs/archive/', '`_briefs/', '`docs/analysis/', '`_briefs']

def scrub(text):
    for a, b in REPL:
        text = text.replace(a, b)
    out = []
    for line in text.split('\n'):
        # 删除已删文档的反引号引用（只在本行内处理，避免跨行）
        for tok in DEL_TOKENS:
            while tok in line:
                i = line.index(tok)
                j = line.find('`', i + 1)
                if j < 0:
                    line = line[:i]
                    break
                line = line[:i] + line[j + 1:]
        out.append(line)
    return '\n'.join(out)

for base, _dirs, files in os.walk('docs'):
    for f in files:
        if not f.endswith('.md') or f == 'README.md':
            continue
        p = os.path.join(base, f)
        t = rd(p)
        n = scrub(t)
        if n != t:
            wr(p, n)

# ---------- 4. 重建 L0 索引 ----------
def title(t):
    for line in t.split('\n'):
        if line.startswith('# '):
            return line[2:].strip()
    return '(无标题)'

rows = []
for base, _dirs, files in os.walk('docs'):
    for f in sorted(files):
        if not f.endswith('.md'):
            continue
        p = os.path.join(base, f).replace(os.sep, '/')
        if p == 'docs/README.md':
            continue
        d = p.split('/')[1] if len(p.split('/')) > 2 else ''
        typ = {'architecture': '架构', 'design': '设计', 'usecases': '用例',
               'workflow': '流程', 'reference': '参考'}.get(d, '其他')
        m = re.match(r'^(M\d+)', f) or re.match(r'^(\d\d)', f)
        num = m.group(1) if m else '—'
        rows.append((p, typ, num, title(rd(p))[:40],
                     '权威' if d in ('architecture', 'usecases') else '专题'))

lines = [
    '# 开源听书 · 文档索引（L0）', '',
    '> **读者**：先读这里，再按路由进专题。**不写**：细节（进 L2）、历史（已删除）。',
    '> **最后核验**：2026-11-06', '',
    '## 1. 这是什么（30 秒版）', '',
    'HarmonyOS NEXT 小说听书 App：导入 Legado 书源 → 搜索开书 → TTS 听书（后台/锁屏可播）→ 本地 TXT 也支持。',
    '核心链：`BookSourceEngine`(门面) → `ArkBookSourceEngine`(规则引擎，纯 ArkTS) → `TTSManager`(朗读) → `AVSessionManager`(后台/通知栏)。', '',
    '## 2. 三条阅读路径', '',
    '| 我要… | 读 |', '|---|---|',
    '| 改代码前知道不能违反什么 | `docs/architecture/constraints.md` |',
    '| 搞懂整体怎么跑 | `docs/architecture/overview.md` → `modules.md` |',
    '| 查外部依赖为什么这样 | `docs/architecture/blackbox-capabilities.md` |',
    '| 改某功能前看验收口径 | `docs/usecases/MNN-*.md` |',
    '| 跑门禁/提交流程 | `docs/workflow/11-质量门禁.md` |', '',
    '## 3. 文档清单（%d 篇，全部现行）' % len(rows), '',
    '| 路径 | 类型 | 编号 | 一句话内容 | 权威/专题 | 状态 |',
    '|------|------|------|------------|-----------|------|',
]
for p, typ, num, ti, auth in rows:
    lines.append('| `%s` | %s | %s | %s | %s | 现行 |' % (p, typ, num, ti, auth))
wr('docs/README.md', '\n'.join(lines) + '\n')

print('constraints.md %d 行' % rd('docs/architecture/constraints.md').count('\n'))
print('README %d 行 / %d 篇' % (rd('docs/README.md').count('\n'), len(rows)))
print('剩余文档 %d 篇' % len(rows))
