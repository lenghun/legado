# OpenCode 任务：ReaderPage setChapter 统一入口 + UT

## 目标
将 ReaderPage.ets 中所有 `this.currentIdx = X` / `this.currentIdx++` / `this.currentIdx--` 改为通过 `setChapter(idx)` 统一入口，内部自动重置 savedPage=0 + loadContent。

## 具体修改

### 1. 新增 setChapter 方法
```ts
private setChapter(idx: number): void {
  const old = this.currentIdx;
  const clamped = Math.max(0, Math.min(idx, Math.max(0, this.params.totalChapters - 1)));
  this.currentIdx = clamped;
  this.savedPage = 0; // 新章节从第0页开始
  hilog.info(0x9901, TAG, '[setChapter] %d→%d savedPage=0', old, clamped);
  this.loadContent();
}
```

### 2. 替换所有直接赋值

| 位置 | 改前 | 改后 |
|------|------|------|
| nextChapter L182 | `this.currentIdx++; this.savedPage=0; this.loadContent();` | `this.setChapter(this.currentIdx + 1);` |
| prevChapter L190 | `this.currentIdx--; this.savedPage=0; this.loadContent();` | `this.setChapter(this.currentIdx - 1);` |
| handlePageComplete L322 | `this.currentIdx++; this.savedPage=0; this.loadContent();` | `this.setChapter(this.currentIdx + 1);` |
| flipLeft 跨章 L436 | `this.currentIdx--; ... this.loadContent().then(...)` | `this.setChapter(this.currentIdx - 1);` 然后 .then 中 setPage(totalPages-1) |
| flipRight 跨章 L452 | `this.currentIdx++; ... this.loadContent().then(...)` | `this.setChapter(this.currentIdx + 1);` 然后 .then 中 setPage(0) |

注意：flipLeft/flipRight 跨章有 `.then()` 回调（setPage 最后一页/第0页），需要特殊处理：
- setChapter 返回 Promise（loadContent 的 Promise）
- 或 setChapter 内部不调 loadContent，由调用方在 setChapter 后调

更好的方案：setChapter 不调 loadContent，只更新状态：
```ts
private setChapter(idx: number): void {
  const old = this.currentIdx;
  const clamped = Math.max(0, Math.min(idx, Math.max(0, this.params.totalChapters - 1)));
  this.currentIdx = clamped;
  this.savedPage = 0;
  hilog.info(0x9901, TAG, '[setChapter] %d→%d savedPage=0', old, clamped);
}
```
然后调用方自己调 loadContent()。

### 3. 保留不动的位置
- aboutToAppear L90: `this.currentIdx = args.chapterIndex` — 初始化，不需要 loadContent
- loadChapterList L152: `this.currentIdx = Math.min(...)` — 章节列表加载后修正，不需要 loadContent
- onPageShow L174: `this.currentIdx = item.lastChapterIndex` — 需要加 `this.savedPage = 0` 然后调 loadContent
- 换源 L782: `this.currentIdx = matchedIdx` — 需要加 `this.savedPage = 0`

### 4. 补充 UT
在 Ability.test.ets 中补充测试：
- setChapter 应该更新 currentIdx 并重置 savedPage=0
- setChapter 边界：idx<0 → 0, idx>totalChapters-1 → totalChapters-1

## 约束
- ArkTS 严格模式
- ReaderPage.ets ≤800 行
- 编译必须通过
- 不修改已有测试
