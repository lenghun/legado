# 19_fontslider: 控制区重排（2026-10-28 用户拍板）

## 用户需求原话
1. "听书按钮在最底部"
2. "字符大小要默认展开成一行，不要有两个状态，并且中间要有那个拖动条"

## 解读（锁定）
- **字号行常驻**：不再是"Aa 按钮→弹面板"两段式；字号控制永远直接显示为一行（无听书/未听书两种状态差异）
- **字号行结构**：`A−` 按钮 | **Slider 拖动条** | `A+` 按钮（中间拖动条=用户原话"中间要有那个拖动条"）
- **听书按钮沉底**：主按钮（听书/暂停切换）放胶囊最底一行，整行宽度

## 目标布局（胶囊内自上而下）

```
┌────────────────────────────┐
│  A−   ●━━━━━━━━━━●   A+   │ ← 字号行(常驻, 两状态一致) 滑杆中间
│  语速  │  定时              │ ← 仅听书中显示(未听书时此行不渲染)
│         听书/暂停           │ ← 最底部, 整行, accent蓝, 听书中文字变"暂停"
└────────────────────────────┘
```

## 现状实锤
- ReaderControls.ets 当前=Column 两行(Aa 已独立第二行, 18号做的) + onOpenFontPanel 回调链 + FontPanel 在 ReaderPage(13处提及)
- 字号逻辑已有: applyFontSize(落盘)/stepFontSize(步进2)/clampFontSize(16~32)/READER_FONT_SIZE_KEY, 全在 ReaderPageHelper
- fontSize 状态在 ReaderPage @State

## 改动清单

### A. ReaderControls.ets 重排
1. 删第二行独立 Aa 按钮(onOpenFontPanel 触发按钮), 字号行改为常驻行:
   `Row: Button('A−') + Slider + Button('A+')` , 两状态布局一致(只差中排有无)
2. 新增 Props: fontSize: number; onFontSizeChange: (v: number) => void;
   保留 onTogglePlay/onCycleSpeed/onToggleSleepTimer; **onOpenFontPanel 删除**
3. Slider 规格(HarmonyOS ArkTS):
   - min 16 max 32 step 2, value=this.fontSize
   - onChange(mode End/Moving 都要): onFontSizeChange(newValue) — Moving 实时预览, End 落盘(applyFontSize 内已有 Storage.put, 复用)
   - width layoutWeight(1) 填充中间, margin 左右 8
   - trackColor 半透明, selectedColor accent_blue, blockColor TEXT_ON_BUTTON
4. A−/A+ 按钮: width 56, 透明底+描边(同18号 AA_BORDER_COLOR 风格), 点击=stepFontSize(±2)→onFontSizeChange
5. 行序: 字号行(padding top 12) → 中排[语速|定时](仅 isListening, layoutWeight 等分) → 底行[听书/暂停](layoutWeight(1) 整行, accent蓝, isListening 时文字'暂停', padding bottom 36)
6. 行间距 space 8; 字号行中间可显示当前值`${fontSize}`小字(Slider上方居中或滑杆左侧, 取简单不遮挡方案) — 可选, 若显拥挤就 A−/A+ 按钮内文字保留即可, **不为显值加新行**

### B. ReaderPage.ets 接线
1. 删 onOpenFontPanel 传参与 FontPanel 弹出态(13处提及, 连根删: showFontPanel 状态+面板组件+回调)
2. 新增 onFontSizeChange(v): clampFontSize → applyFontSize 现有方法(内部已落盘+重排+保持当前段), 字号行 Moving 时实时调
3. fontSize 已有 @State 直接传给 ReaderControls
4. **滑杆拖动时重排的性能注意**: applyFontSize 触发 paginate 重排, Moving 连续触发可能卡顿 →
   防抖策略: Moving 时仅更新 @State fontSize(字重排由 UI 系统自动), End(松手)时才调 applyFontSize 落盘+朗读重排;
   若现状 applyFontSize 是唯一入口, 则拆成 setFontSizePreview(轻)+commitFontSize(重)两步, 复用现有重排函数不造新轮子

### C. 不做
- 不动 TTSManager/持久化机制/UT 纯函数
- FontPanel 弹出组件删除后, 27 号设计文档加一行"18/19 号演进: 常驻滑杆行"(委托只改代码, 文档我来补)

## UT（TDD）
1. stepFontSize(16,-2)=16, stepFontSize(32,+2)=32 既有用例仍绿(回归)
2. 新增: 字号行值域断言 Slider min16/max32/step2 与 clampFontSize 一致(读常量)
3. commitFontSize 落盘断言: 28→Storage→parseStoredFontSize=28(既有 UT4 改造适配, 如函数改名)
4. 全量回归零回退(基线 521, 数量按实际增减)

## 验收（用户视角）
1. 未听书: 胶囊=字号行(滑杆常驻) + 底部听书按钮, 无 Aa 弹窗步骤
2. 听书中: 字号行 + 语速|定时 + 底部暂停按钮
3. 拖滑杆实时变字, 松手落盘, 杀 App 重开保持
4. A−/A+ 点击步进 ±2 且滑杆块同步移动
5. 拖动中朗读不卡顿(重排只在松手时触发)

## 版本
装机前统一 +0.01（v2.3.9）
