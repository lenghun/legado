# 18_fontrow: 字号控制单独一行（2026-10-28 用户需求）

## 用户需求原话
"字号控制 单独一行 不要和听书按钮同一行 按照业界最优的设计"

## 业界最优参照（[推断]基于微信读书/起点读书等阅读App通用模式）
阅读类App底部菜单标准结构：
- **第一行（主操作行）**：上一章 | 进度 | 下一章（或本项目等价：语速 | 暂停/听书 | 定时）
- **第二行（功能图标行）**：目录 | 亮度 | **字号Aa** | 背景 | 更多 —— Aa 永远是独立图标位，与播放键不同行不同性质
- 共性：Aa 独立、稳定、好点；主操作与文本设置分离

## 现状实锤（ReaderControls.ets 全文已读）
- 悬浮胶囊只有**一行** Row：
  - isListening 分支：语速|暂停|定时|**Aa**（L62-67, 四个 layoutWeight(1) 等分挤一行）
  - else 分支：**听书** + **Aa**(width 64)（L70-81 同行）
- Aa 现在与听书/暂停同一行 = 用户痛点
- onOpenFontPanel 回调链已通（ReaderPage 13 处 FontPanel），**只动布局不动逻辑**

## 改动方案（只动 ReaderControls.ets，不改回调/状态/面板）

```
悬浮胶囊改两行（Column 包两行 Row，共 100% 宽）:

第一行（主操作行）:
  - isListening: 语速(layoutWeight 1) | 暂停(layoutWeight 1) | 定时(layoutWeight 1)   ← Aa 移出
  - else:        听书(layoutWeight 1) 全宽                                            ← Aa 移出
第二行（功能行，两种状态统一）:
  - Aa 按钮（独立整行，但视觉做轻）:
    方案: Aa 独占第二行 → 简单但太空
    拍板版: 第二行 = Aa 单按钮居中,width 120,height 同 BTN_UNIFORM_HEIGHT,
            透明底+描边(border 1px 半透明), 视觉=次级功能入口（业界惯例: Aa 是图标非主按钮）
```

具体规则:
1. 外层 Row → Column({ space: 8 })，两行都是 Row().width('100%')
2. isListening 分支: 第一行=语速|暂停|定时（三个 layoutWeight(1)，原间距 BTN_GAP 保留）; 第二行=Aa
3. else 分支: 第一行=听书全宽（layoutWeight(1)）; 第二行=Aa
4. Aa 样式统一两分支: width 120 居中 justify-content center、Color.Transparent 底、
   border({width:1, color: 半透明白TEXT_ON_BUTTON 40%})、radius BTN_UNIFORM_RADIUS、fontSize PLAY_BUTTON_FONT_SIZE
5. padding 调整: 第一行 top 12，第二行 bottom 36（保持悬浮胶囊触底安全距），行间 space 8
6. 注释更新: "设计27：控制条Aa入口" → "设计27+18号拍板：Aa独立第二行"

## 不做
- 不加目录/亮度/背景等其他图标（简洁原则，功能没做不放假按钮）
- 不动 FontPanel 弹出逻辑/字号存储/UT
- 不动 StyleSpec 常量（够用）

## UT
1. 布局类无纯函数可测，node 全量回归零回退即可（基线 521）
2. grep 验收: ReaderControls.ets 中 Aa 按钮不在 isListening 主 Row 直接子级（结构断言看编译+装机目测）

## 验收（用户视角）
1. 未听书: 听书按钮整行，Aa 在下一行独立
2. 听书中: 语速|暂停|定时 一行，Aa 在下一行独立
3. 点 Aa 字号面板照常弹出，实时预览正常
4. 两行都在半透明胶囊内，不遮正文过多

## 版本
- 装机前统一 +0.01（v2.3.8）
