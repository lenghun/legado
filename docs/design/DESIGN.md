---
version: alpha
name: 听书 ListenBook
description: HarmonyOS NEXT 听书 App 暗色主题设计规范——沉浸式阅读与语音朗读体验。
colors:
  primary: "#E0E0E0"
  secondary: "#888888"
  tertiary: "#64B5F6"
  neutral: "#0A0A0F"
  surface: "#121212"
  surface-variant: "#1E1E1E"
  on-primary: "#0A0A0F"
  on-tertiary: "#0A0A0F"
  danger: "#EF5350"
  accent-bg: "#0D2840"
  divider: "#1A1A1A"
  text-hint: "#666666"
typography:
  h1:
    fontFamily: HarmonyOS Sans
    fontSize: 16
    fontWeight: 500
    lineHeight: 1.25
  h2:
    fontFamily: HarmonyOS Sans
    fontSize: 12
    fontWeight: 400
    lineHeight: 1.33
  body:
    fontFamily: HarmonyOS Sans
    fontSize: 14
    fontWeight: 400
    lineHeight: 1.43
  caption:
    fontFamily: HarmonyOS Sans
    fontSize: 12
    fontWeight: 400
    lineHeight: 1.33
  empty:
    fontFamily: HarmonyOS Sans
    fontSize: 15
    fontWeight: 400
    lineHeight: 1.33
  empty-sub:
    fontFamily: HarmonyOS Sans
    fontSize: 13
    fontWeight: 400
    lineHeight: 1.38
  loading:
    fontFamily: HarmonyOS Sans
    fontSize: 14
    fontWeight: 400
    lineHeight: 1.43
  reader-text:
    fontFamily: HarmonyOS Sans
    fontSize: 50
    fontWeight: 400
    lineHeight: 1.6
rounded:
  sm: 4px
  md: 8px
  lg: 12px
spacing:
  xs: 8px
  sm: 12px
  md: 14px
  lg: 16px
  xl: 24px
components:
  button-primary:
    backgroundColor: "{colors.surface-variant}"
    textColor: "{colors.primary}"
    rounded: "{rounded.md}"
    height: 40px
  button-primary-pressed:
    backgroundColor: "{colors.surface}"
    opacity: 0.7
  button-small:
    backgroundColor: "{colors.surface-variant}"
    textColor: "{colors.primary}"
    rounded: "{rounded.md}"
    height: 32px
  button-continue:
    backgroundColor: "{colors.surface-variant}"
    textColor: "{colors.primary}"
    rounded: "{rounded.md}"
    height: 44px
  card:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.primary}"
    rounded: "{rounded.lg}"
    padding: 14px
  list-item:
    backgroundColor: transparent
    textColor: "{colors.primary}"
    padding: 14px
  empty-state:
    textColor: "{colors.text-hint}"
    typography: "{typography.empty}"
  divider:
    backgroundColor: "{colors.divider}"
    height: 0.5px
    margin: 12px
---

## Overview

听书（ListenBook）是一款 HarmonyOS NEXT 平台的听书应用，核心功能是导入 Legado 书源、搜索小说、章节列表浏览、TTS 语音朗读与后台连续播放。

视觉风格定位为**沉浸式暗色主题**——减少视觉干扰，突出文字内容与朗读体验。整体采用单一 accent 色（blue）驱动的交互体系，背景使用 tinted dark（微蓝调深色）而非纯黑，营造层次感。

## Colors

- **Primary (#E0E0E0):** 主文字色，用于标题、正文、按钮文字。浅灰而非纯白，降低长时间阅读的眼部疲劳。
- **Secondary (#888888):** 次要文字色，用于作者名、章节进度等辅助信息。
- **Tertiary (#64B5F6):** accent_blue——唯一的交互驱动色。用于选中态、搜索高亮、链接。使用需克制以保持信号强度。
- **Neutral (#0A0A0F):** 页面背景色。**不是纯黑 #000000**，而是微蓝调深色，与 accent_blue 色相一致，营造深度感。
- **Surface (#121212):** 卡片背景色，比 neutral 浅一档，形成层次。
- **Surface-variant (#1E1E1E):** 按钮背景色，比 surface 再浅一档。
- **Danger (#EF5350):** 仅用于删除/清除等破坏性操作。
- **Accent-bg (#0D2840):** accent_blue 的深色背景变体，用于选中项底色。
- **Divider (#1A1A1A):** 分割线，极浅色差不抢视觉。
- **Text-hint (#666666):** 空状态、placeholder 等最低优先级文字。

### 纯黑检查

**规则**：不使用纯黑 `#000000` 作为背景色。

- ~~`bg_main = #000000`~~ → 修正为 `#0A0A0F`（tinted dark）
- ~~`start_window_background = #000000`~~ → 修正为 `#0A0A0F`

理由：纯黑在 OLED 屏幕上显得扁平、缺乏层次；tinted dark（微蓝调）与 accent_blue 色相一致，视觉更和谐。

## Typography

HarmonyOS Sans 系统字体贯穿全局。靠字号和字重（而非换字体族）区分层级。

| Token | 字号 | 字重 | 行高 | 用途 |
|-------|------|------|------|------|
| h1 | 16 | Medium(500) | 1.25 | 页面标题 |
| h2 | 12 | Regular(400) | 1.33 | 副标题 |
| body | 14 | Regular(400) | 1.43 | 章节列表项 |
| caption | 12 | Regular(400) | 1.33 | 章节序号、状态行 |
| empty | 15 | Regular(400) | 1.33 | 空状态主文字 |
| empty-sub | 13 | Regular(400) | 1.38 | 空状态副文字 |
| loading | 14 | Regular(400) | 1.43 | 加载提示 |
| reader-text | 50(fp) | Regular(400) | 1.6 | 阅读器正文 |

### 字号层级图

```
16 ─── H1 页面标题
15 ─── Empty 空状态主文字
14 ─── Body / Loading 章节项 / 加载提示
13 ─── EmptySub 空状态副文字
12 ─── H2 / Caption 副标题 / 序号
50 ─── Reader 阅读器正文（独立体系，fp 单位）
```

## Layout

间距体系基于 4px 基线：

| Token | 值 | 用途 |
|-------|-----|------|
| xs | 8px | 顶部栏水平 padding、最小间距 |
| sm | 12px | 列表项水平 padding（SourceView 旧值） |
| md | 14px | 标准列表项 padding（全页面统一目标值） |
| lg | 16px | 页面内组件间距 |
| xl | 24px | 页面边距 |

顶部栏按钮统一尺寸 40×40。继续阅读按钮高度 44px。小按钮（内联操作）高度 32px。

## Elevation & Depth

本 App 不使用阴影（shadow），通过**色差分层**营造深度：

```
neutral  (#0A0A0F)  ← 页面背景（最深）
surface  (#121212)  ← 卡片背景
surface-variant (#1E1E1E) ← 按钮背景（最浅）
```

选中态使用 `accent-bg` (#0D2840) 作为底色，与 accent_blue 形成同色系呼应。

弹窗统一使用系统 `showAlert()`，阴影由系统处理。

## Shapes

| Token | 值 | 用途 |
|-------|-----|------|
| sm | 4px | 标签（书源标签等） |
| md | 8px | 按钮（通用圆角） |
| lg | 12px | 卡片、设置项容器 |

全部圆角使用 borderRadius 统一设置，不使用硬编码值。

## Components

### button-primary
标准操作按钮。40×40，bg_button 背景，text_primary 文字，borderRadius(8)。

### button-continue
继续阅读按钮。高度 44px，其余同 button-primary。

### button-small
内联小按钮（批量编辑栏等）。高度 32px。

### card
卡片容器。bg_card 背景，borderRadius(12)，padding(14)。

### list-item
列表项。透明背景，padding(14)，底部 divider(0.5)。

### empty-state
空状态。text_hint 颜色，fontSize(15) 主文字 + fontSize(13) 副文字。

## Do's and Don'ts

### Do

- **使用 token 引用**：代码中引用 `$r('app.color.xxx')` 和 `StyleSpec` 常量，不硬编码。
- **tinted dark 而非纯黑**：背景用 `#0A0A0F`，不用 `#000000`。
- **单一 accent 色**：交互驱动色只有 accent_blue。
- **色差分层**：用 bg_main → bg_card → bg_button 三档色差代替阴影。
- **每个页面覆盖空状态**：空数据时显示提示文字 + text_hint 颜色。
- **统一弹窗**：用 `showAlert()` 不自定义弹窗。

### Don't

- **不要硬编码颜色值**：`#64b5f6` 应写为 `$r('app.color.accent_blue')`。
- **不要用纯黑背景**：`#000000` 显得扁平。
- **不要引入第二个 accent 色**：除非有明确的语义需求（如 danger_red 仅用于删除）。
- **不要用阴影做分层**：暗色主题用色差更和谐。
- **不要全大写文字**：HarmonyOS 中文字体无大写概念。
- **不要嵌套组件变体**：`button-primary-pressed` 是同级 key，不是嵌套子对象。
