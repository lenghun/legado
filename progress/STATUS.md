# 项目进度总览

> 最后更新: 2026-07-08

## 当前状态: CRITICAL bug 修复中（未验证）

会话 `ses_0e40fce4dffeHDZ3LAVucrsftk` 在修复 6 个 CRITICAL bug 时卡死（assistant 空响应）。代码已编辑但未在真机验证。

---

## 已完成

| 阶段 | 状态 | 说明 |
|------|------|------|
| Phase A — 后台连续听书 | ✅ 代码完成 | backgroundModes + 自动连读 |
| Phase B — 书架 + 持久化 | ✅ 代码完成 | preferences 存储 + 书架 UI |
| Phase C — 多书源并行搜索 | ✅ 代码完成 | Promise.all 并行 + 去重 |
| Phase D — 体验打磨 | ✅ 代码完成 | 倍速滑块 + 睡眠定时 + 两行控制栏 |
| Oracle Round 1 检视 | ✅ 完成 | 发现 6 CRITICAL + 14 MODERATE + 7 MINOR |
| CRITICAL bug 修复（代码编辑） | 🔄 部分完成 | 已编辑代码，编译通过一次，但未真机验证 |
| 编译 | ✅ BUILD OK | hvigorw 编译成功（最后一次） |
| 安装 + 真机测试 | ❌ 未完成 | 手机断连 (PHONE DISCONNECTED) |

---

## 已验证功能（Oracle 检视前）

| 测试项 | 结果 |
|--------|------|
| 编译 | BUILD SUCCESSFUL (hvigorw 28s) |
| 签名安装 | install bundle successfully (hdc install) |
| 书源导入 | Import OK: 速读谷, len=9892 |
| 书源持久化 | Loaded 2/3 sources |
| 搜索（速读谷） | search returned 1 results: 斗破苍穹 |
| 搜索（3A小说） | 用户确认成功 |
| TTS 初始化 | TTS engine created / TTS ready |
| 桥接通信 | bridgeRequest → fetchUrl → resolveInWebView |
| 书架显示 | 用户确认 |

---

## 待验证（Oracle 检视后发现的问题）

| 测试项 | 原因 | 修复状态 |
|--------|------|----------|
| 并行搜索 | CRITICAL-1: 请求 ID 错位 | 代码已编辑，未验证 |
| bridge 拦截 | CRITICAL-6: e.data 字段名错误 | 代码已编辑，未验证 |
| TTS 切换后续播 | CRITICAL-2: onStop 竞态 | 代码已编辑，未验证 |
| 书架跨会话 | CRITICAL-3: load() 未调用 | 代码已编辑，未验证 |
| openBook 源码 | CRITICAL-4: 硬编码 sources[0] | 代码已编辑，未验证 |
| autoTest 生产环境 | CRITICAL-5: 每次启动运行 | 代码已编辑，未验证 |
| bookInfo/chapterList | header 过滤 | 已修复，待验证 |
| 章节正文 + TTS 朗读 | 依赖以上修复 | 待验证 |
| 后台播放 | 依赖完整流程 | 待验证 |
| 自动连读 | 依赖完整流程 | 待验证 |

---

## 已知问题（非 bug）

1. **速读谷书源不可用** — `http://www.sudugu.org` 网站已下线
2. **3A小说正文加密** — chapterContent 用 AES-CBC 解密，需 `legado.base64ByteSlice` 和 `legado.aesDecryptB64Iv` API（未实现）
3. **设备屏幕锁定** — 开发者模式下无法远程启动 App，需手动解锁

---

## 下一步计划

1. **确认 CRITICAL 修复正确** — 检查已编辑的代码是否真正修复了 6 个 CRITICAL bug
2. **修复 MODERATE bug** — 14 个 MODERATE 问题基本未动
3. **Round 2 Oracle 检视** — 验证修复正确无新 bug
4. **TDD 测试** — 写测试用例覆盖关键路径
5. **编译 + 安装 + 自动测试** — 连接手机验证
6. **通知用户实机测试**
