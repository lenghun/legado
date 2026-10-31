# 16_fontsize: 字号调节实现（2026-10-26 设计文档27号已拍板, 用户"开始"）

## 拍板结论（用户批准, 全按推荐）
- 只做字号; 行距/背景色/字体family = 二期不做
- A−/A+ 步进; 默认24; 范围16~32; 步长2
- 入口: 阅读页控制条加"Aa"按钮 → 底部弹出字号面板（半透明遮罩+底部卡片, 仿showSwitchPanel既有模式）
- 听书中改字号: 朗读不断, 字立刻变, 正在读的段保持高亮

## 设计文档
docs/design/27-字号调节设计-2026-10-26.md —— 改动清单/用例/验收全在3.3/3.4/3.5节, 照做。

## 关键架构约束（实锤, 勿破坏）
1. FONT_SIZE readonly → @State fontSize, init从Storage读(key=reader_font_size, 默认'24')
2. applyFontSize(): calcPageLayout(新字号) → buildPages() 重排 → 用paginate的paraStart把"当前正在读的段"定位回新页码。段落锚点=readingParaIdx, 不许用页码当锚点(页会重排, 段不会)。
3. TTS chunks是文本段落, 字号只影响渲染 — 不碰TTSManager任何逻辑, 朗读自然不断。
4. 高亮段=正在读段(所见即所得拍板) — applyHighlight链路不动。
5. stepBack/flipToPage/advance翻页链路零改动。
6. StyleSpec加常量: READER_FONT_MIN=16/MAX=32/STEP=2/DEFAULT=24。
7. 面板UI: 底部卡片, A−/当前值/A+ 三元素 + 关闭; @State showFontPanel; onBackPress优先级在showSwitchPanel之后(先关面板再关菜单)。

## 边界
- 非法存储值('abc'/越界) → 回落24
- 面板打开时朗读继续(不暂停)
- **重启保持**: 字号必须杀App重开后依然生效——Storage写入时机=点A±立刻写(不是退出时写), init/构造时必读; UT第4条roundtrip已覆盖(set 28→重新加载状态→读回28), 实现时确保写入在set方法内同步落盘, 不依赖页面生命周期
- 版本号不动(装机前统一+0.01)

## UT（TDD先RED后GREEN, 全在docs 3.4节, 6条）
1. applyFontSize后charsPerLine/linesPerPage随新字号变化
2. 重排后当前段不丢(字号变大场景, 断言readingParaIdx对应文本不变)
3. 边界: 16减不动/32加不动
4. 持久化roundtrip: set 28 → 模拟重启(新建状态/重新init) → 读回28 —— **写入必须在set内同步完成, 不依赖退出时机**
5. 非法值回落24
6. 全量回归零回退(基线504/504)

## 验收自检
1. grep: reader_font_size在Storage读写各≥1处; READER_FONT_常量在StyleSpec; Aa按钮在ReaderControls
2. FONT_SIZE readonly残留=0
3. node tests全绿
