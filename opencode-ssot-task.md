# OpenCode 任务：ReaderPage SSOT 状态管理重构

## 目标
将 ReaderPage.ets 中所有 `this.currentPage = X` 直接赋值改为通过 `setPage(X)` 统一入口，确保渲染同步。

## 具体修改

### 1. 新增 setPage 方法
在 ReaderPage.ets 中添加：
```ts
private setPage(page: number): void {
  const old = this.currentPage;
  const clamped = Math.max(0, Math.min(page, Math.max(0, this.totalPages - 1)));
  this.currentPage = clamped;
  this.updatePageParas();
  hilog.info(0x9901, TAG, '[setPage] %d→%d', old, clamped);
}
```

### 2. 替换所有直接赋值

搜索 `this.currentPage =` 的所有位置，改为 `this.setPage(...)`：

- `loadContent` 中 `this.currentPage = Math.min(...)` → `this.setPage(Math.min(...))`
- `loadContent` 中已有 `this.updatePageParas()` 补丁行 → 删除（setPage 内部已调）
- `flipLeft` 中 `this.currentPage--` → `this.setPage(this.currentPage - 1)`
- `flipLeft` 跨章中 `this.currentPage = this.totalPages - 1` → `this.setPage(this.totalPages - 1)`
- `flipRight` 中 `this.currentPage++` → `this.setPage(this.currentPage + 1)`
- `flipRight` 跨章中 `this.currentPage = 0` → `this.setPage(0)`
- `flipLeft`/`flipRight` 中已有的 `this.updatePageParas()` → 删除（setPage 内部已调）
- `loadContent().then()` 回调中的 `this.currentPage = ...` → `this.setPage(...)`

### 3. buildPages 不调 updatePageParas
在 `buildPages()` 方法中，删除末尾的 `this.updatePageParas()` 调用。因为此时 currentPage 还是旧值，updatePageParas 应由 setPage 触发。

### 4. 确认：grep 检查
修改完成后 grep `this.currentPage =` 确认只有 setPage 方法内部有一处直接赋值。

## 约束
- ArkTS 严格模式
- 编译必须通过：JAVA_HOME="/e/soft/DevEco Studio/jbr" PATH="/e/soft/DevEco Studio/jbr/bin:$PATH" DEVECO_SDK_HOME="E:/soft/DevEco Studio/sdk" "/e/soft/DevEco Studio/tools/hvigor/bin/hvigorw.bat" assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
- ReaderPage.ets 必须 ≤800 行
- 不修改测试文件
