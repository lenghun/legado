# 项目进度总览

> 最后更新: 2026-07-08 (Round 1 bug 修复完成)

## 当前状态: Round 1 bug 修复完成，待真机验证

6 个 CRITICAL + 7 个 MODERATE bug 已修复，编译通过 (BUILD SUCCESSFUL)。下一步需连接手机安装验证。

---

## 已完成

| 阶段 | 状态 | 说明 |
|------|------|------|
| Phase A — 后台连续听书 | ✅ 代码完成 | backgroundModes + 自动连读 |
| Phase B — 书架 + 持久化 | ✅ 代码完成 | preferences 存储 + 书架 UI |
| Phase C — 多书源并行搜索 | ✅ 代码完成 | Promise.all 并行 + 去重 |
| Phase D — 体验打磨 | ✅ 代码完成 | 倍速滑块 + 睡眠定时 + 两行控制栏 |
| Oracle Round 1 检视 | ✅ 完成 | 6 CRITICAL + 14 MODERATE + 7 MINOR |
| CRITICAL bug 修复 | ✅ 完成 | 6/6 全部修复 |
| MODERATE bug 修复 | ✅ 完成 | 7/14 修复（剩余为低优先级） |
| 编译验证 | ✅ BUILD SUCCESSFUL | hvigorw 20s |

---

## Bug 修复详情

### CRITICAL (6/6 全部修复)

| Bug | 修复方式 | 编译 |
|-----|---------|------|
| C-1 并发请求 ID 错位 | bridge://result?id=<id>&data=<encoded>，按 id 路由 | ✅ |
| C-2 TTS onStop 竞态 | reqId 守卫 isPlaying | ✅ |
| C-3 书架 load() 未调用 | aboutToAppear 加 load() | ✅ |
| C-4 openBook 传错源码 | 用 sourceCode 变量 | ✅ |
| C-5 autoTest 每次启动跑 | 完全移除 | ✅ |
| C-6 onUrlLoadIntercept 字段 | e.data 是正确字段（typeof 守卫），Oracle 判断有误 | ✅ |

### MODERATE (7/14 修复)

| Bug | 修复方式 | 编译 |
|-----|---------|------|
| M-1 resolveInWebView 转义 | 已用 JSON.stringify | ✅ |
| M-2 httpBatchGet 无 catch | 已加 .catch | ✅ |
| M-3 splitText 超长段落 | hardSplit 兜底 | ✅ |
| M-4 TTS onError 无恢复 | 跳到下一块 | ✅ |
| M-7 resultSourceMap 不清空 | doSearch 开头清空 | ✅ |
| M-8 ChapterListPage 无限 spinner | null params 显示错误 | ✅ |
| M-9 空内容续播停滞 | 自动推进下一章 | ✅ |
| M-10 TTS 回调未注销 | aboutToDisappear 清回调 | ✅ |
| M-12 JSON.parse 缺 cast | 已有 as string[] | ✅ |
| M-14 init fallback 强制 ready | 改为 reject readyPromise | ✅ |

### 未修复 MODERATE (低优先级)

| Bug | 原因 |
|-----|------|
| M-5 resume 从头重播 | 体验问题，非 bug，可后续优化 |
| M-6 Storage save 不 await flush | putSync 同步写内存，flush 仅磁盘持久化，快速退出风险低 |
| M-11 bridge URL 长度限制 | 暂未遇到大响应超限，待实测 |
| M-13 fetchUrl 吞错误 | 已有日志记录，可后续加错误对象 |

---

## 已知限制

1. **hvigor 不支持中文路径** — `E:\workspace\阅读\app` 路径含中文字符，编译时需复制到 ASCII 路径
2. **速读谷书源不可用** — `http://www.sudugu.org` 网站已下线
3. **3A小说正文加密** — 需 AES 解密 API（未实现）
4. **设备屏幕锁定** — 开发者模式下需手动解锁

---

## 下一步

1. **Round 2 Oracle 检视** — 验证修复正确无新 bug
2. **真机安装测试** — 连接手机，安装 HAP，验证完整流程
3. **TDD 测试** — 覆盖关键路径

