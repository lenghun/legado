# 代码架构约束

> AI Agent 修改代码前必读。违反任何约束 = 代码不合格。

---

## 一、分层架构

```
UI 层 (pages/)          →  只导入 Manager，不直接操作 Storage/fileIo
  ↓ 调用
业务层 (common/Managers) →  单例模式，封装所有业务逻辑
  ↓ 依赖
基础设施层 (common/Storage, bridge.html) →  preferences 封装、WebView JS 引擎
```

**禁止反向依赖**：Manager 不导入 page，Storage 不导入 Manager。

### 文件职责

| 文件 | 职责 | 行数上限 |
|------|------|---------|
| MainPage.ets | Tab 导航 + WebView bridge 初始化 | 120 |
| BookshelfView.ets | 书架 UI + 搜索 + 本地导入触发 | 350 |
| SourceView.ets | 书源管理 UI + 批量编辑 | 350 |
| ReaderPage.ets | 阅读 + TTS 控制 + 翻页 + 换源面板 | 800 |
| ChapterListPage.ets | 章节目录 + 加载 | 200 |
| SettingsView.ets | 设置 + 缓存管理 | 100 |
| SearchPage.ets | 搜索（如有独立页） | 400 |
| TTSManager.ets | TTS 引擎封装 + 分块 + 状态机 | 350 |
| BookshelfManager.ets | 书架 CRUD + 多源 + 位置 | 200 |
| BookSourceManager.ets | 书源解析 + 导入 + 检测 | 250 |
| ContentCache.ets | LRU 缓存 | 120 |
| LocalBookManager.ets | TXT 解析 + 文件存储 | 200 |
| AVSessionManager.ets | 锁屏 + 后台 + 蓝牙 | 200 |
| Storage.ets | preferences 封装 | 100 |
| SelfTest.ets | 单元测试 | 不限 |

**超 250 行的纯逻辑文件需拆分**。ReaderPage 例外（UI 密集）但换源面板应考虑提取。

---

## 二、ArkTS 严格模式约束

| 约束 | 说明 |
|------|------|
| 禁止 `any` | 用具体 interface 或 `Record<string, Object>` |
| 禁止 `unknown` | 同上 |
| 禁止 `delete` | 用 filter/reassign 替代 |
| 禁止 `Set` / `Map` 字面量 | 用数组 + includes/push |
| 对象字面量必须对应 interface | `{ name: 'x' }` 必须有 `interface { name: string }` |
| 禁止解构声明 | `const { a, b } = obj` → `const r = obj; const a = r.a` |
| 禁止 `as any` / `@ts-ignore` | 永远不允许 |
| 空 catch 禁止 | `catch {}` → `catch (e) { hilog.error(...) }` |

---

## 三、单例模式约束

所有 Manager 用 getInstance() 单例：

```typescript
export class XxxManager {
  private static instance: XxxManager | null = null;
  private constructor() {}
  static getInstance(): XxxManager {
    if (!XxxManager.instance) {
      XxxManager.instance = new XxxManager();
    }
    return XxxManager.instance;
  }
}
```

**初始化顺序**（MainPage.aboutToAppear）：
1. Storage.init(ctx) — 必须最先
2. LocalBookManager.init(ctx) — 需要 filesDir
3. AVSessionManager.init(ctx)
4. BookSourceManager.load()
5. BookshelfManager.load()
6. ContentCache.load()
7. TTSManager.init() — 异步，不阻塞
8. BookSourceManager.checkAllSources() — 异步

---

## 四、颜色约束

**当前状态**：颜色散落在各页面硬编码。**建议**未来提取到 `common/Theme.ets`。

### 当前调色板（必须一致使用）

```
背景        #000000  (纯黑 OLED)
卡片/列表项  #121212
按钮        #1E1E1E
底栏        #0A0A0A
边框/分隔线  #1A1A1A
文字主色    #e0e0e0
文字次色    #888888
文字弱色    #666666
文字最弱    #555555
强调蓝      #64b5f6
删除红      #ef5350
当前源蓝底  #0D2840
已读绿底    #0D1F0D
```

**禁止引入新颜色**。如需新色值，先在此文档登记。

---

## 五、WebView Bridge 约束

| 约束 | 说明 |
|------|------|
| WebView 1x1 像素 | 隐藏，仅作 JS 执行环境 |
| URL 拦截通信 | `bridge://` 协议，javaScriptProxy 不可用 |
| bridge.html 在 rawfile/ | 不可移到其他位置 |
| HTTP 头过滤 | Origin/Referer/Host 必须过滤 |
| 请求 ID | bridge 返回结果必须带请求 ID 匹配 |

---

## 六、TTS 约束

| 约束 | 值 | 说明 |
|------|-----|------|
| MAX_CHUNK_LENGTH | 8000 | 单次合成上限（AGENTS.md 需更正为 8000） |
| speed clamp | [0.5, 2.0] | setSpeed 钳制范围 |
| ⚠️ SPEEDS 数组 | [1.0, 2.0, 3.0] | **BUG: 3.0 被 clamp 为 2.0，需修复** |
| volume | 0.8 | 固定 |
| pitch | 1.0 | 固定 |
| offline mode | online:1 | 离线引擎 |
| language | zh-CN | 固定中文 |
| stop 后延迟 | 200ms | setSpeed 中 setTimeout |
| onComplete 去重 | lastCompletedReqId | 防止重复推进 chunk index |
| onStop 不改 isPlaying | informational only | 状态由调用方管理 |

---

## 七、数据持久化约束

| 数据 | 存储方式 | Key/路径 |
|------|---------|---------|
| 书架 | preferences (Storage) | key='bookshelf' |
| 书源 | preferences (Storage) | key='bookSources' |
| 缓存章节 | preferences (Storage) | key='cache_chapters' |
| 缓存目录 | preferences (Storage) | key='cache_tocs' |
| TTS 速度 | preferences (Storage) | key='tts_speed' |
| 本地书 | 文件 (fileIo) | ${filesDir}/local_${bookKey}.json |

**preferences 限制**：单条 value 不宜超 100KB。本地书内容用文件存储。

---

## 八、测试约束

### 修改代码后必须

1. `hvigorw assembleHap` 编译通过
2. SelfTest 60 项 0 failed
3. 受影响模块用例验证（见 docs/test-cases.md）
4. 设备布局 dump 验证（见 docs/e2e-checklist.md）
5. 全局约束检查（见 docs/global-constraints.md）
6. 更新 docs/test-coverage.md

### 新增功能必须

1. 在 test-cases.md 添加用例
2. 在 SelfTest 添加单元测试（如可测）
3. 在 e2e-checklist.md 添加端到端 Phase
4. 在 global-constraints.md 添加新 UI 元素约束检查
5. 在 architecture-constraints.md 登记新约束（如有）

### 修复 Bug 必须

1. 在 test-cases.md 回归测试部分添加 R-XX
2. 在 SelfTest 添加回归测试（如可测）
3. 更新 test-coverage.md 标注通过状态

---

## 九、扩展指南

### 新增 Manager
1. common/ 下新建 XxxManager.ets
2. 单例模式
3. 在 MainPage.aboutToAppear 初始化
4. 在 SelfTest 添加测试
5. 在 test-cases.md 添加用例

### 新增页面
1. pages/ 下新建 XxxPage.ets
2. 在 main_pages.json 注册路由
3. 确保遵守全局约束（配色/字体/状态栏）
4. 在 global-constraints.md 添加元素矩阵
5. 在 test-cases.md 添加模块用例

### 新增书源格式
1. BookSourceManager.parseSourceCode 添加分支
2. 在 SelfTest 添加解析测试
3. 在 test-cases.md M01 添加用例

---

## 十、AI 可读性约束

| 约束 | 说明 |
|------|------|
| 每个 Manager 有顶部注释 | 说明职责和用法 |
| 每个 public 方法有注释 | 说明参数、返回值、副作用 |
| 复杂逻辑有行内注释 | 解释 why，不是 what |
| 常量用 const 声明 | 大写命名：MAX_CHUNK_LENGTH |
| 接口名以行为命名 | BookshelfItem 非 IBookshelfItem |
| 日志标签统一 | A09901-A09905 对应各模块 |
| 避免超过 3 层嵌套 | 提取子方法 |
| 文件不超 250 行（ReaderPage 例外 800） | 超过则拆分 |
