# 25_webview_lazy: WebView 按需挂载 + 空闲释放（方案B, v2.3.15）

## 1. 为什么做

实测（v2.3.14，nova 15）：主进程 Pss 115MB + render 进程 48MB，其中 WebView 相关约 60MB。
但 Chromium 只在「搜索 / 开书 / 拉目录 / 换章抓正文」这几秒工作；阅读、翻页、朗读、缓存全是 ArkTS。
→ 旧行为是"干活 10% 的时间，成本付 100% 的时间"。

前置事实（决定了方案B可行）：`ChapterListLoader.preloadAdjacentChapters` 已按 **5 章一批**预取正文，
所以"下一次调用 Chromium"的真实间隔是"每 5 章一次"，天然存在可释放的批次边界。

## 2. 设计

| 层 | 改动 |
|---|---|
| 决策（纯函数） | 新增 `common/WebviewLifecycleFlow.ets`：`decideWebviewAction(attached, ready, inflight, idleMs, threshold)` → `mount / release / none`；常量 `ENABLE_WEBVIEW_IDLE_RELEASE`、`WEBVIEW_IDLE_RELEASE_MS=60s` |
| 引擎 | `BookSourceEngine` 新增 `attached/inflight/idleTimer/lastActivityTs`；`ensureMounted()` 作为所有请求的统一门（不在位就请上层挂载并等桥就绪）；`beginRequest/endRequest` 维护在飞计数并在归零后安排空闲释放；`markAttached/markDetached` 与 UI 同步状态 |
| UI | `MainPage` 改条件渲染：`if (this.webviewMounted) { Web(...) }`；通过 `engine.setMountHooks(mount, unmount)` 接收引擎的挂/卸指令 |

关键约束：
- **在飞请求 > 0 时严禁释放**（`shouldReleaseWebview` 第一道判定）
- **空闲阈值必须大于单章朗读时长**，否则听书时会每章重建一次浏览器，反而更差；取 60s 是因为真实调用间隔是"每 5 章一次"
- **熔断**：懒挂载后紧接着的请求若失败（桥没起来），立刻 `disableReleaseForever()` → 本次会话回退"常驻"旧行为并打 error 日志。宁可多占 60MB，不能让搜索/换章挂掉。

## 3. 回滚方式

改一行：`WebviewLifecycleFlow.ets` 里 `ENABLE_WEBVIEW_IDLE_RELEASE = false` → 立即回到"常驻 WebView"，无其他副作用。

## 4. 验证

| 关卡 | 结果 |
|---|---|
| Node UT | 591 → **601 全绿**（新增 10 条：决策矩阵 4 条 + 阈值边界 + 挂载判定 + 常量契约 + 3 条源码防复发断言） |
| 构建 | BUILD SUCCESS 1257.7KB（ArkTS 类型检查通过） |
| 真机 | 待装验证，见下 |

### 真机验收清单（装 v2.3.15 后按序点）

| # | 操作 | 预期 | 判据（日志/现象） |
|---|---|---|---|
| 1 | 冷启动 → 直接搜索 | 正常返回结果，慢一点可接受 | 日志 `webview mount requested (lazy)` 不应出现（首启即挂） |
| 2 | 停止操作 1 分钟以上 | render 进程消失 | `hidumper --mem <pid>` 里不再有 `com.opensource.audiobook:render`；日志 `webview idle ... → release` |
| 3 | 释放后再搜索 | 结果正常，多等约 0.5~1.2s | 出现 `webview mount requested (lazy)` 且随后 `Engine ready` |
| 4 | 开始听书，连续跨 6 章 | 不中断、不卡顿 | 每 5 章一次 `mount requested`，期间朗读连续 |
| 5 | 退后台 → 回前台 → 搜索 | 正常 | 同上 |
| 6 | 若出现搜索失败 | 熔断生效 | 日志 `idle-release CIRCUIT BREAKER`，之后 WebView 常驻不再释放 |

## 5. 遗留/风险

- `@put/@get` 变量表在 bridge 重载后重置：只影响"跨请求存变量"的极少数源，单次请求内不受影响。
- 首次懒挂载延迟 0.4~1.2s 仍在预取窗口内发生，用户基本无感；跳章（预取窗口外）时会有一次可感等待。
- 若真机出现"重建后桥起不来"，熔断会兜住，但需要看日志定位 ArkWeb 的 controller 复用问题（当前复用同一个 `WebviewController` 实例）。
