# 第 40 轮验收报告：阅读内容编排收拢（2026-11-28）

## 结论

本轮已完成代码、离线回归、ArkTS 编译与提交。全量 CI 为 **ALL GREEN**，node UT 为 **776 PASS / 0 FAIL**。

本轮没有新增用户功能，目标是让阅读页的章节加载、自动连播跳章与换源编排可以脱离 ArkUI 独立回归。最终代码保持既有使用方式；没有测量运行速度，因此不作“更快”或“更省内存”的结论。

**设备侧结论仍未闭环**：当前 6 条 hdc 记录全部 Offline。设备 UT、真机端到端、人眼视觉与实际听感均为 **NotRun**。

代码提交：`25b68b6d0445d7a2f2d1c394228cf6434b2612cd`（`refactor(阅读): 收拢章节编排并锁定跳章与页码恢复`）。

## 1. 用户旅程验收

“离线验证”只代表 node UT、静态检查或编译证据，不冒充真机操作。

| 旅程站点 | 本轮离线验证 | 设备验证 | 使用流程与效果变化 |
|---|---|---|---|
| 搜书 | **Passed**：搜索、排序、结果缓存等既有 node UT 随全量 776 项通过 | **NotRun** | 未改搜索流程与排序规则 |
| 开书、加载目录 | **Passed**：目录结果会回写章节列表并触发正文加载；ArkTS 编译通过 | **NotRun** | 入口不变，编排移至 `ReaderContentController` |
| 上一章 / 下一章 | **Passed**：目录内推进、末章不越界用例通过 | **NotRun** | 页面按钮与锁屏章节导航入口不变 |
| 自动连播遇到空章 | **Passed**：新增回归用例确认定时推进走页/章完成入口，而不是重载当前空章 | **NotRun** | 保持“连续空章静默跳过，超限提示换源”的既有行为 |
| 恢复上次阅读页码 | **Passed**：新增回归用例确认恢复第 2 页后，书架仍保存第 2 页 | **NotRun** | 保持打开书籍回到上次页码的既有行为 |
| 换源 | **Passed**：换源搜索、缓存、任务回放、章节定位等既有 node UT 通过，编译通过 | **NotRun** | 面板与点选流程不变，仅收拢编排位置 |
| 听书、暂停、锁屏与后台 | **Passed**：TTS 状态机、PCM、AVSession、前后台等既有 node UT 通过 | **NotRun** | 未改播放参数与停稳协议；没有真机出声证据 |

## 2. 前后对比

| 指标 | 本轮前 | 本轮后 | 说明 |
|---|---:|---:|---|
| `ReaderPage.ets` | 701 行 | **521 行** | 减少 180 行；页面保留渲染、手势、分页与组件装配 |
| 内容编排 | 混在阅读页 | **`ReaderContentController.ets` 300 行** | 通过 `ReaderContentHost` 注入页面能力，可用 mock host 做 node UT |
| node UT | 772 项 | **776 项** | 原抽取补 2 项；本次复核再补 2 项回归 |
| `.ets` 规模 | 105 个 / 14684 行 | **106 个 / 14804 行** | 以 consistency / claim-audit 实测口径为准 |
| 依赖结构 | 100 modules / 145 deps | **101 modules / 149 deps / 0 violations** | UI 仍只经中间层访问引擎与缓存 |

### 提交前拦截的两处搬迁回归

| 问题 | 红灯证据 | 修正 |
|---|---|---|
| 空章自动跳过变成重载当前章，无法进入下一章 | `reader_emptyChapter_autoSkipUsesPageCompletion` 失败 | 定时回调重新接入 `handlePageComplete`，沿用既有页末/章末推进 |
| 恢复页码后把书架页码写死为 0 | `reader_loadContent_restoresSavedPageInBookmark`：期望 2，实际 0 | 持久化使用恢复后的 `ui.currentPage` |

两条用例均先失败、修复后通过，不是只看全绿计数。

## 3. 最终验证分布

| 状态 | 数量 | 范围 |
|---|---:|---|
| **Passed** | 8 组 | dependency-cruiser、node UT、lint、slop、ArkUI audit、doc-blackbox、consistency + claim-audit、CompileArkTS |
| **NotRun** | 3 组 | 设备 UT；设备端到端；人眼视觉与实际听感 |
| **Blocked** | 0 组 | 本轮代码与离线门禁无未决阻塞 |
| **Failed** | 0 组 | 指最终全量结果；测试先行的红灯与一次 shell 路径问题见时间线 |

关键结果：

- node UT：`Total: 776  PASS: 776  FAIL: 0  SKIP: 0`
- 依赖：`101 modules, 149 dependencies cruised`，0 violations
- lint：31 项通过；claim-audit：20/20
- ArkTS：`TYPE CHECK SUCCESSFUL`，`BUILD SUCCESSFUL`，`[ci] ALL GREEN`
- 设备 UT：857 个 `it()` 仅完成对账，**本轮未执行**

## 4. 时间线与失败原因

1. **中断前**：原会话在准备全量 CI 与报告时退出，留下 8 个未提交文件。
2. **本次差异复核**：发现空章推进和恢复页码两处行为回归；新增用例后定向执行为 2 PASS / 2 FAIL。
3. **修正后定向回归**：`ReaderContentControllerTest` 4/4 通过，总计口径变为 776。
4. **WSL 入口复跑**：776 项 UT 与静态门禁通过，但找不到 Windows `hvigorw.bat`；这是 shell 路径问题，不能算编译通过，也不是代码编译错误。
5. **Git Bash 入口复跑**：完整 CI 全绿，ArkTS 编译成功。
6. **提交**：首次 commit 通过 pre-commit 后因缺少动机正文被 commit-msg 拒绝；补充正文后代码提交成功，作者身份为 `liuzhengri <1289206629@qq.com>`。

## 5. 证据路径

| 证据 | 路径 |
|---|---|
| 回归用例修复前红灯 | `.ai-notes/ut-readercontent-regression-red.txt` |
| 回归用例修复后 4/4 | `.ai-notes/ut-readercontent-regression-green.txt` |
| 最终全量 CI（含编译） | `.ai-notes/ci-round40-gitbash.txt` |
| WSL 路径失败留证 | `.ai-notes/ci-round40-final.txt` |
| 设备全部 Offline | `.ai-notes/device-round40.txt` |
| 首次提交缺少正文、门禁本身通过 | `.ai-notes/commit-round40-code.txt` |
| 代码提交成功 | `.ai-notes/commit-round40-code-2.txt` |

`.ai-notes/` 是本地证据区，已被 gitignore；原始日志不以提交进仓库为前提。

## 6. 未做清单

- **NotRun**：设备 UT 857 项未重跑；857 是源码计数，不是本轮通过数。
- **NotRun**：搜书 → 开书 → 换源 → 听书的真机/模拟器端到端操作未做。
- **NotRun**：阅读页视觉复核、字体/分页人眼检查未做。
- **NotRun**：真实 TTS 出声、锁屏控制、退后台/回前台、连续听与听感未做。
- **NotRun**：运行时内存与性能采样未做，不写性能改善结论。
- 代码图谱索引落后于本轮基线，`impact handlePageComplete` 返回 UNKNOWN；已按仓库规则用全仓调用搜索复核，未把图谱结果当放行依据。

## 7. 可复现命令

```powershell
# 本轮新增的 4 个阅读编排用例
node tests/node/run.mjs --only reader_

# 本机完整门禁；使用 Git Bash，避免 WSL 下 Windows 编译器路径失效
& 'C:\Program Files\Git\bin\bash.exe' scripts/ci.sh

# 设备状态
& 'E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe' list targets -v
```

设备恢复在线后，再执行：

```powershell
.\run-all-tests.ps1
.\build.ps1 -Mode hap
.\scripts\device-acceptance.ps1 -Address <设备ip:端口>
```

## 8. 后续建议

下一轮优先恢复一台真机或模拟器，先跑设备 UT，再按用户旅程完成开书、恢复页码、空章连播、换源与听书验收。在这些设备证据补齐前，不继续扩大阅读页重构范围。
