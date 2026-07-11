# 项目进度总览

> 最后更新: 2026-07-11 (TabBar + 换源面板 + Stack overlay + 字体加大)

## 当前状态: v1 功能完整，真机验证通过

---

## 已完成

| 阶段 | 状态 |
|------|------|
| Phase A — 后台连续听书 | ✅ |
| Phase B — 书架 + 持久化 | ✅ |
| Phase C — 多书源并行搜索 | ✅ |
| Phase D — 体验打磨 | ✅ |
| Oracle Round 1+2 bug 修复 | ✅ |
| 书源/书架 CRUD | ✅ |
| Legado 标准格式支持 | ✅ |
| P0: AVSession + 后台任务 | ✅ |
| P0: 位置恢复 | ✅ |
| P0: TTS 跨页继续 | ✅ |
| TabBar 分页 (书架/书源/设置) | ✅ |
| 暗黑无边框风格 | ✅ |
| 换源面板 (列表式 + 自动搜索) | ✅ |
| Stack overlay 沉浸式阅读 | ✅ |
| 多源切换 + 章节位置保持 | ✅ |
| 内容缓存 (LRU) | ✅ |
| 书源自动校验 (3s) | ✅ |
| 无硬编码书源 | ✅ |
| 倍速持久化 | ✅ |
| 睡眠定时 (+30min/次) | ✅ |
| 编译 BUILD SUCCESSFUL | ✅ |
| 真机验证 | ✅ |

---

## 文件结构

```
app/entry/src/main/ets/
├── entryability/EntryAbility.ets     # COLOR_MODE_DARK + loadContent('pages/MainPage')
├── common/
│   ├── BookSourceEngine.ets          # Legado规则引擎 + WebView桥接
│   ├── BookSourceManager.ets         # 书源管理 + 自动校验 + 文件存储
│   ├── BookshelfManager.ets          # 多源书架 + 位置记忆
│   ├── ContentCache.ets              # LRU缓存
│   ├── TTSManager.ets                # TTS + 倍速持久化 + startChunk
│   ├── AVSessionManager.ets          # 锁屏 + 后台 + 蓝牙
│   ├── Storage.ets                   # preferences + 文件存储 (TextDecoder)
│   └── SelfTest.ets                  # 17项自测
├── pages/
│   ├── MainPage.ets                  # Tabs 容器 + WebView
│   ├── BookshelfView.ets             # Tab 0: 搜索 + 书架
│   ├── SourceView.ets                # Tab 1: 书源管理 + 导入
│   ├── SettingsView.ets              # Tab 2: 缓存 + 关于
│   ├── ChapterListPage.ets           # 章节列表
│   └── ReaderPage.ets                # Stack overlay 沉浸式 + 换源面板
└── resources/rawfile/bridge.html     # Legado规则引擎
```

## 文档

| 文件 | 内容 |
|------|------|
| `docs/DESIGN.md` | 完整设计文档 (9章) |
| `docs/constraints.md` | 11类技术约束 |
| `docs/user-scenarios.md` | 端到端场景矩阵 |
| `docs/methodology.md` | 迭代收敛方法论 |
| `docs/module-design-v2.md` | 模块化架构设计 |
| `docs/crud-design.md` | CRUD 设计 |
| `docs/superpowers/specs/` | 各轮迭代设计文档 |
| `progress/STATUS.md` | 本文件 |
| `test/legado-engine.test.js` | Node.js 单测 (10项) |

## 可用书源

| 书源 | URL | 状态 |
|------|-----|------|
| 笔趣阁 | `https://www.yckceo.com/yuedu/shuyuan/json/id/6990` | ✅ 完整可用 |

## 已知限制

1. TTS 跨页播完当前章不自动接下一章
2. 无内容缓存离线
3. 无段落高亮 (ForEach 渲染但 chunk→段落映射是近似)
4. 无字体/夜间模式
5. TTS volume=0 (调试静音，发布前需改回 0.8)
