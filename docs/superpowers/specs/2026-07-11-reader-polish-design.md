# ReaderPage 体验打磨设计

> 日期: 2026-07-11
> 7 项改动：控制栏精简、防卡顿、退出停止、搜索返回、换源、倍速持久化、字体加大

## 1. 底部控制栏精简

单行 3 控件，移除 ⏮⏭上一章下一章滑块进度：

```
[1.5x]        [▶/⏸]        [🌙30min]
```

- 播放按钮：居中 width(120) height(48)，ButtonType.Normal + #2a2a2a
- 倍速按钮：点击循环 0.75→1.0→1.25→1.5→1.75→2.0
- 定时按钮：每次 +30min，最大 120min，再点回关闭

## 2. 防卡顿

- pause/play 先更新 @State 再调 TTS
- 按钮 hitTestBehavior Block 防连点

## 3. 退出停止 TTS

aboutToDisappear 调 tts.pause() + setPlaying(false)

## 4. 搜索返回书架

搜索结果出现时搜索栏左侧加「←」按钮，清空结果回书架

## 5. 换源

头部加「换源」按钮 → AlertDialog 列源 → switchSource → 重新加载

## 6. 倍速持久化

Storage 存 tts_speed，TTSManager init 时读取

## 7. 字体 + 风格

fontSize(18) lineHeight(32)，所有按钮 ButtonType.Normal + #2a2a2a + borderRadius(8)
