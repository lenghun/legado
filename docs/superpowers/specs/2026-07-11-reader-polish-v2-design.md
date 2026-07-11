# ReaderPage 体验打磨 v2 设计

> 9 项改动 + 自绘线条图标 + 字体加大 + 乱码修复 + 换源修复 + 返回直达书架

## 改动清单

1. 阅读页返回直达书架 — router.back({ url: 'pages/MainPage' })
2. 换源修复 — ReaderParams 加 bookKey，直接用不重拼
3. 中文乱码修复 — Storage.getFile 用 util.TextDecoder
4. 线条图标自绘 — Shape+Path，播放/暂停/返回/目录/换源/定时/倍速
5. 全局字体加大 — 书架16/13/12，搜索17/13，书源15，状态13，阅读页章节名16
6. 听书段落变色 — ForEach分段渲染，当前段 #64b5f6
7. 阅读页字体再大 — fontSize(20) lineHeight(36)
8. 书源页按钮精简 — 移除自测，校验改名检测+图标+长按说明
9. 导入栏移顶部 — 和书架搜索栏风格一致
