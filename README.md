# 澄阅

HarmonyOS NEXT 上的小说听书应用：导入 Legado 书源，搜到书就能听，锁屏和后台不断。数据只有一个去处——你自己的设备。

> **来源声明**：本项目是 [AtomGit 上的 read-listen](https://atomgit.com/gcw_9HtxXGlJ/read-listen) 的**个人修改版**——按自己需求改造增补，非上游官方发布；同为 MIT，版本各自演进。维护副本在 <https://github.com/lenghun/legado>，问题以本仓库为准。

| 项 | 值 |
|---|---|
| 平台 | HarmonyOS NEXT（API 24），ArkTS 严格模式 |
| Bundle | `net.coldsoul.legado` |
| 版本 | 2.3.26（versionCode 1002135） |
| 许可 | MIT |

## 它能做什么

**找书**
- 导入 Legado 书源：链接、合集、本地文件、二维码扫码
- 多书源并行搜索，结果按书名去重
- 源失效就地换源，不用重开书

**读书**
- 章节列表直接跳章，阅读位置自动记住
- 正文净化：去掉夹在正文里的站点广告与网址；内置规则可逐条关停，也能长按选中整段删除
- 本地 TXT 导入，编码自动探测

**听书**
- 系统 TTS 逐段朗读，当前段高亮跟着走；分隔线、页码这类没有内容的行直接略过（不请求也不读）
- 后台播放、锁屏控制、通知栏常驻，切应用不中断
- 断点续读：来电、语音播报、切网络、锁屏解锁之后自动接上
- 睡眠定时（1~120 分钟，含「本节后」）、语速 0.5x~2.0x

**可选：在线语音**：默认用系统 TTS；也可以填自建语音服务地址改用在线合成，见下节。

**合规**
设置 → 关于：隐私政策全文、脱敏诊断一键复制、问题反馈入口、开源仓库与许可。

## 怎么用

1. **导书源**：书源页添加 Legado 地址（或导入 `.json`、扫二维码）。合集里可能几十个源，留常用的即可。
2. **搜书**：搜索页输书名，多源同时搜，去重后按源分组。
3. **开书**：点书进详情，选源加书架；已在书架的从书架直接进目录。
4. **听**：目录页点章节开始朗读；阅读页底部是播放控制，顶部调语速、开睡眠定时。
5. **放着**：锁屏、切应用、接完电话都会自己接上；断网会等你网络回来。

## 在线语音（可选）

设置 → 在线语音，填服务地址后启用。协议对齐开源项目 [wangwangit/tts](https://github.com/wangwangit/tts) 的 `/v1/audio/speech`，自建一个 Worker 就能用。

- **访问密码（可选）**：服务端开了 `ACCESS_PASSWORD` 校验就填上，按 OpenAI 兼容方式走请求头 `Authorization: Bearer <密码>`；
  留空 = 不校验。密码不进 URL、不进日志（只写 `auth=on/off`）；401/403 不原地重试，但立即换另一端（主备密码各填各的）。
- **主备两个地址**：主地址连续 3 次「连不上 / 5xx」自动切备用；备用连续失败 3 次会回头探主地址。4xx 与「我们自己掐断的请求」不计入失败。
- **请求留痕**：每次合成写 `[req#N] start` 与 `[req#N] done ok|fail cost=<ms>`；设置页「接口请求记录」看最近 12 次。
- **请求超时可调**：连接与读取共用，默认 10 秒（3~120 秒），设置页改；超时按网络问题处理，不白重试也不跳段。
- **网络错误不算失败**：切网、断网、超时只当「此刻发不出去」，保持朗读中，按 2→3→5→8→13→21→30 秒退避重发同一段、每次主备交替，3 分钟拿不到才暂停并告知。
- **只发朗读文本**：请求内容是当前段正文与你填的参数，发往你自己填的地址，不经过任何第三方服务器。

## 技术栈

| 能力 | 实现 |
|---|---|
| UI | ArkUI 声明式 + ArkTS 严格模式（禁 any/unknown/delete/Set） |
| 系统朗读 | Core Speech Kit（`playType:0` 只合成，PCM 由 App 自渲染） |
| 在线朗读 | `POST /v1/audio/speech` 取整段 mp3，AVPlayer 播放 |
| 书源规则 | Legado 格式，纯 ArkTS 规则引擎 + 白名单表达式求值（无 WebView、无 eval） |
| 后台播放 | AVSession + `audioPlayback` 长时任务 + 静音混流保活 + 15s 心跳 |
| 存储 | preferences + 应用沙箱文件（日志按天轮转，单文件 8MB 上限） |
| 测试 | node UT 1116 用例全绿（离线，无需设备）+ 设备 ohosTest 857 项 |

## 目录结构

```
read-listen/                 仓库根 = DevEco 工程根
├── AppScope/                应用级配置与资源（版本号在这里）
├── modules/                 HAR 共享模块，只经 Index.ets 暴露
│   ├── shared-infra/        日志、存储、计时器、内存指标
│   ├── playback-core/       分块、状态机、PCM 队列、睡眠定时
│   ├── source-core/         书源规则、校验、换源纯逻辑、TXT
│   ├── reader-core/         分页、阅读流程、排版字号
│   └── playback-adapter/    TTS、PCM 自渲染、AVSession、音频中断
├── entry/                   App 壳：页面 + UI 中间层 + 编排
│   └── src/
│       ├── main/ets/
│       │   ├── common/      业务中间层（reader/search/source/bookshelf/platform/ui）
│       │   ├── entryability/
│       │   └── pages/       UI 页面（薄，逻辑在 common/）
│       └── ohosTest/        设备测试
├── tests/node/              node UT（离线，不需要设备）
├── scripts/                 质量门禁与文档生成
└── docs/                    文档体系（入口 docs/README.md）
```

依赖方向：`entry` 组装所有 HAR；只有 `playback-adapter` 依赖 `shared-infra + playback-core`，三个 core 包互不依赖。

## 从源码跑起来

环境：DevEco Studio（含 API 24 SDK）、Node 18+、`ohpm`。

```powershell
.\build.ps1 -Mode hap    # 日常 debug HAP，脚本会先 ohpm install --all
.\build.ps1 -Mode app    # 发布 APP
.\build.ps1 -Mode test   # 设备测试 HAP
```

DevEco 默认在 `E:\soft\DevEco Studio`，可用 `DEVECO_ROOT` 覆盖；`HVIGORW`、`OHPM`、`DEVECO_SDK_HOME` 可单独覆盖。

```powershell
npm run test:node            # node UT，不需要设备
.\run-all-tests.ps1          # 全套门禁（含 lint / 一致性 / 依赖方向）
.\install.ps1 -Device auto   # 装到 hdc 当前在线设备
```

无线真机：手机「设置 → 系统和更新 → 开发人员选项 → 无线调试」页上的 `ip:端口`，
先 `hdc tconn <ip>:端口`，再 `.\install.ps1 -Device phone -Address <ip>:端口`。

提交前门禁（pre-commit 会自动跑，别用 `--no-verify`）：

```bash
node tests/node/run.mjs
bash scripts/consistency-check.sh
python scripts/lint-check.py
python scripts/doc-blackbox-check.py
bash scripts/slop-scan.sh
npx depcruise "entry/src/main/ets/**/*.ets" "modules/*/src/main/ets/**/*.ets" --config .dependency-cruiser.cjs
```

## 文档

| 想知道 | 去哪 |
|---|---|
| 动代码前必须知道什么 | `docs/context.md` → `docs/architecture/constraints.md` |
| 整体怎么跑（主链路 / 状态机 / 进程边界） | `docs/architecture/overview.md` |
| 外部依赖的坑（TTS / AVSession / 内存 / 编码） | `docs/architecture/blackbox-capabilities.md` |
| 为什么这么设计 | `docs/adr/` |
| 验收口径 | `docs/usecases/`（176 项 / 11 个模块） |
| 开发约定与命令 | `AGENTS.md` |
| 全部文档索引 | `docs/README.md` |

## 隐私

不收集、不上传、不出售个人数据：书架、书源、进度、设置、日志都在设备上。离开设备的只有两类——你主动发起的书源请求，和开启在线语音后的朗读文本（发往你自己填的地址）。不申请相机、麦克风、通讯录、位置、相册权限。完整条款见 `PRIVACY.md`，与应用内「设置 → 关于 → 隐私政策」同源。

## 当前版本：v2.3.26

| 版本 | 主题 |
|---|---|
| v2.3.24 | 请求超时改为可设置（默认 10 秒） |
| v2.3.25 | 401/403 换端不重试；等网重发主备交替，3 分钟放弃 |
| v2.3.26 | 本地 TXT 章节识别支持带空格数字/全角/大写/纯编号，修复多章并一章 |

MIT License · © 2026 澄阅 · 更早的版本历史见 `git log --oneline`
