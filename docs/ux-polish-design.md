# 听书 App 体验打磨设计文档

## 依赖说明

本 App 的朗读功能**不依赖任何额外手机软件或第三方服务**：

| 能力 | 来源 | 是否需要额外安装 |
|------|------|-----------------|
| TTS 语音合成 | HarmonyOS 系统内置 Core Speech Kit（聆小珊女声） | 否，系统自带 |
| 书源 | 用户从 yckceo.com 导入 .js 书源文件 | 否，App 内导入 |
| 小说内容 | 书源规则抓取网站数据 | 需要网络连接 |
| 书架/阅读记录 | HarmonyOS preferences 本地存储 | 否，系统自带 |
| 后台播放 | HarmonyOS backgroundModes + AVSession | 否，系统自带 |
| 锁屏控制 | HarmonyOS AVSession 媒体会话 | 否，系统自带 |

**唯一外部依赖**：网络（搜索和获取章节内容时需要联网）

---

## 改进优先级

按用户确认的优先级 A > B > C > D 实施。

---

## A. 后台连续听书（最高优先级）

### 问题
- App 切后台或锁屏后 TTS 立即停止
- 一章读完不会自动接下一章
- 无锁屏播放控制

### 方案

**A1. 后台播放权限**

`module.json5` 添加：
```json
"backgroundModes": ["audioPlayback"]
```

**A2. AVSession 锁屏控制**

集成 `@kit.AvSessionKit`，创建媒体会话：
- 锁屏显示书名 + 章节名 + 播放/暂停按钮
- 通知栏媒体控件
- 蓝牙耳机按键控制（播放/暂停/上一首/下一首）

```typescript
// 创建媒体会话
const session = await AVSession.createAVSession(context, '听书', 'audio');
session.setAVMetadata({ title: chapterName, artist: bookName });
session.setAVPlaybackState({ state: 'play' });

// 监听锁屏按钮
session.on('play', () => tts.resume());
session.on('pause', () => tts.pause());
session.on('next', () => tts.next());
session.on('previous', () => tts.previous());
```

**A3. 自动连读**

TTS 读完当前章节所有段落后：
1. `TTSManager.onAllChunksComplete` 回调通知 `ReaderPage`
2. `ReaderPage` 自动加载下一章内容
3. 加载完成后调用 `TTSManager.speak(newContent)` 无缝继续
4. 如果是最后一章，停止朗读并提示"本书已读完"

**A4. 长时后台任务**

App 切后台时启动 `backgroundTaskManager.startBackgroundRunning`，保持 TTS 进程不被系统冻结。

### 验收标准
- 切到微信/其他 App，TTS 继续播放
- 锁屏后 TTS 继续播放，锁屏界面显示播放控件
- 一章读完自动加载下一章并继续朗读
- 蓝牙耳机可控制播放/暂停

---

## B. 书架 + 阅读位置记忆

### 问题
- App 重启后书源丢失，需重新导入
- 无书架，每次都要重新搜索
- 不记住上次读到哪一章

### 方案

**B1. 书源持久化**

使用 HarmonyOS `preferences` 模块：
- 导入书源时保存到 `preferences.putSync('sources', sourceListJson)`
- App 启动时从 `preferences.getSync('sources', '[]')` 加载

**B2. 书架**

搜索结果点击后自动加入书架。书架数据结构：
```typescript
interface BookshelfItem {
  bookUrl: string;
  bookName: string;
  author: string;
  sourceCode: string;
  coverUrl: string;
  lastChapterIndex: number;   // 上次读到第几章
  lastChapterName: string;
  lastChunkIndex: number;      // 上次读到第几段
  updatedAt: number;           // 更新时间戳
}
```

保存到 `preferences.putSync('bookshelf', bookshelfJson)`。

**B3. 阅读位置记忆**

- 进入章节时记录 `chapterIndex`
- TTS 朗读时记录 `chunkIndex`
- 退出 ReaderPage 时保存到书架对应条目
- 从书架点击书籍 → 自动跳到 `lastChapterIndex` → TTS 从 `lastChunkIndex` 开始

**B4. 首页改版**

当前首页是纯搜索页。改为：
- 有书架内容时：显示书架列表 + 底部搜索入口
- 无书架内容时：显示搜索引导 + 书源导入入口

### 验收标准
- 导入书源后重启 App，书源仍在
- 搜索书籍后点击进入，书籍自动加入书架
- 退出阅读后重启 App，从书架点击 → 跳到上次阅读的章节
- 书架列表显示书名、作者、上次阅读章节、更新时间

---

## C. 多书源搜索

### 问题
- 当前仅搜索 `sources[0]`，其他书源未使用
- 某书源失效时无替代

### 方案

**C1. 并行搜索**

- 同时向所有已导入书源发起搜索请求
- 每个书源超时 10 秒
- 结果合并，按书名去重（同名取第一个返回的）
- 搜索结果标注来源书源名称

**C2. 搜索结果展示**

每条搜索结果增加书源标签：
```
斗破苍穹
天蚕土豆 | 速读谷
```

### 验收标准
- 导入 2+ 书源后搜索，结果包含多个书源的书籍
- 某书源超时不影响其他书源结果
- 结果标注来源

---

## D. 听书体验打磨（最低优先级）

### 问题
- 倍速用按钮循环切换，不够直观
- 无睡眠定时
- 控制栏按钮拥挤
- 朗读时无段落高亮

### 方案

**D1. 倍速进度条**

替换按钮循环为 `Slider` 组件：
```
[───●───────] 1.0x
0.5x        2.0x
```
- 范围 0.5 ~ 2.0，步长 0.25
- 拖动时实时显示当前倍速
- 松手后应用新倍速

**D2. 睡眠定时器**

控制栏添加定时按钮：
- 点击弹出选项：15分钟 / 30分钟 / 60分钟 / 关闭
- 选中后开始倒计时，控制栏显示剩余时间
- 倒计时结束自动暂停 TTS
- 朗读完当前章节后定时（"本节后停止"选项）

**D3. 控制栏重设计（两行）**

```
第一行:  [⏮] [▶/⏸] [⏭]  [─────●──────] 1.0x  [🌙30min]
第二行:  [上一章]  第三章·初入江湖 (3/50)  [下一章]
```

- 第一行：段落控制 + 倍速滑块 + 定时
- 第二行：章节控制 + 进度信息

**D4. 段落高亮**

- 将章节内容按 `\n` 分段，存为 `string[]`
- 用 `ForEach` 渲染段落列表
- TTS 朗读到第 N 段时，第 N 段背景高亮（浅黄色）
- 自动滚动到当前段落

### 验收标准
- 倍速可拖动滑块调整，实时显示数值
- 定时器可选 15/30/60 分钟，到时自动停止
- 控制栏两行布局，不拥挤
- 朗读时当前段落高亮，自动滚动跟随

---

## 性能优化（贯穿各阶段）

| 优化项 | 阶段 | 说明 |
|--------|------|------|
| 移除重复 onPageEnd | A | SearchPage 第 41 行和 54 行重复 |
| 章节内容缓存 | B | LRU Map，最多缓存 10 章，翻回上一章秒开 |
| 下一章预加载 | A | 朗读当前章时后台加载下一章 |
| LazyForEach | B | ChapterListPage 章节列表改用 LazyForEach |
| 搜索结果缓存 | C | 5 分钟内相同关键词不重复搜索 |

---

## 实施计划

| 步骤 | 内容 | 对应优先级 |
|------|------|-----------|
| 1 | Bug 修复 + 后台播放 + AVSession + 自动连读 | A |
| 2 | 书源持久化 + 书架 + 阅读位置记忆 | B |
| 3 | 多书源并行搜索 | C |
| 4 | 倍速滑块 + 睡眠定时 + 控制栏重设计 + 段落高亮 | D |

---

## 技术约束

- HarmonyOS NEXT API 24 (6.1.1)
- ArkTS 严格模式（无 any/unknown）
- WebView 1x1 像素（0x0 不加载页面）
- URL 拦截通信（javaScriptProxy 不可用）
- TTS 单次上限 10000 字符（需分段）
- TTS 离线模式仅聆小珊女声（person: 0）
