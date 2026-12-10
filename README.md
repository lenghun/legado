# 听书

HarmonyOS NEXT 小说听书应用。导入 Legado 书源 → 搜索小说 → TTS 朗读 → 后台连续听书。

## 当前版本：v2.3.21（2026-11-29）

**版本历史**（完整链见 `git log --oneline`）：

| 版本 | 主题 | 关键改动 |
|------|------|----------|
| v2.2.5 | 后台被杀根因修复 | OH源码实锤"无有效播放→挂起→取消"链路；continuousTaskSuspend挂起监听 + focusRenderer 0.001音量真实播放（双保险） |
| v2.2.6 | 沙沙杂音修复 | 保活音2kHz方波谐波可闻 → 40Hz±1波形（物理不可闻） |
| v2.2.7 | 锁屏音质取证 | AudioInterruptHandler补DUCK/UNDUCK取证日志（Critical级） |
| v2.2.8 | 跨段间隔修复 | UNDUCK只记日志不resume——高频事件（6秒57次）挂副作用会放大成灾难（详见错题#19） |
| v2.3.10 | 后台哑死根治 | 退后台销毁重建引擎；删回前台3秒健康检查，长段回前台不再被打断重读（_briefs/17、20） |
| v2.3.11 | 崩溃取证 | 21号三件套：内存分布全景 + errorManager 四路信号 + AbilityStage 内存分级预警（_briefs/21） |
| v2.3.12 | 四类问题审计闭环 | 停稳窗口不再被clear拆掉；onError不再静默吞段；单段页不再复读；推进看门狗；日志降压；内存告警真处置；TXT导入流式（_briefs/22、23） |
| v2.3.13 | 存储卫生 | prefs历史死键一次性清理(-357KB/每次写放大-54%)；书架单本源映射94→4(-57KB/本)；日志单文件8MB上限+滚动（_briefs/24） |
| v2.3.14 | 审计收尾 | 保活音真40Hz(按采样率反推)；字号变更后按新版式重锚朗读；暂停10分钟释放长时任务配额（_briefs/24 §6） |
| v2.3.15 | WebView按需挂载 | 空闲60s释放 Web 组件(-约60MB)，请求到来再懒挂载并等桥就绪；在飞请求禁释+失败熔断回退常驻（_briefs/25） |
| v2.3.16 | 搜书边搜边显示(5s)+离开即中断；换源首次批量5s/非首次整表替换；换源未命中折叠(190行糊屏修复)；书源文件导入；面板/书源页视觉重做 |
| v2.3.19 | 规则引擎兼容性扩展 | JSON 裸路径/选择器方言/字段兜底/CookieJar/java.ajax 预取/base64 响应/最小 XPath；《道门见闻》522 源实测可用 73→138（ADR-006） |
| v2.3.20 | ArkTS 规则整改 | 书源列表(698)/章节目录(上千)改 LazyForEach；空态与「失效」文案资源化；OCR ArkTS 规则吸收为自审清单 |
| v2.3.21 | 修复与真机验收 | 目录跳章后顶栏标题跟随刷新（@Prop + A8 门禁）；本地 TXT 导入改走 fd 读取，真机导入恢复；13 项设备旅程全部通过 |

**背景连续播报/后台保活核心结论**：TTS流在系统TTS服务进程（app进程无真实音频流），保活靠AVSession+长时任务双保护+心跳15秒。深度分析见 `docs/architecture/blackbox-capabilities.md`。

## 审阅路线图（从始至终）

按此顺序读，每步都有上下文：

1. **本文件** —— 项目是什么、版本走到哪
2. **AGENTS.md** —— 开发约定、目录结构、验证命令
3. **docs/README.md** —— 文档体系总索引（用例/架构/分析/设计四类）
4. **docs/usecases/** —— 软件做什么（M01~M10，123项用例）
5. **docs/design/00-系统总览.md → 01-架构设计.md** —— 怎么设计的
6. **docs/analysis/02-架构约束.md** —— 行数红线+委托边界
7. **docs/analysis/06（锁屏/保活）+ 09（音频知识）** —— 最难的音频架构专题
8. **docs/analysis/03踩坑 + 04错题** —— 历史教训（别再踩）
9. **tests/node/** —— node UT **1072** 全绿；设备 ohosTest **857**（双口径永不混称，权威见 `docs/architecture/overview.md` §6）
10. **entry/src/main/ets/** —— 代码本体（common/纯逻辑 → pages/薄UI）

## 功能

- 导入 Legado 书源（单个 + 合集 URL）
- 多书源并行搜索，结果去重
- 章节列表 + TTS 朗读（每段高亮同步）
- 后台播放 + 锁屏控制 + 通知栏常驻
- 书架 + 阅读位置记忆
- 在线语音参数面板（阅读页控制栏直接改音色/风格/语速/音调/音量/预取；保存后当前段不打断、下一段起用新参数重新预取）
- 语速调节（0.5x~2.0x，滑杆拖动 / ±0.1 点按，系统 TTS 模式）+ 睡眠定时（1~120 分钟，1 分钟一步；最左为「本节后」）
- 正文净化（隐藏夹在正文里的站点广告与网址，默认开；规则可编辑：内置 38 条推广词默认列在规则页、可逐条关停，设置页手输/删除，阅读时长按选中正文即可「整段删除 / 只删这段」）
- 本地 TXT 导入
- 二维码扫描导入书源
- 换源面板
- 关于页与合规信息：版本/构建号、隐私政策全文、问题反馈（一键复制脱敏诊断、导出日志、跳转 Issues）、开源仓库与许可
- 纯黑 OLED 主题

## 目录结构

```
read-listen/              ← git 根目录 = DevEco 工程根目录
├── build-profile.json5   ← DevEco 工程配置
├── hvigorfile.ts         ← 构建脚本
├── oh-package.json5      ← 依赖管理
├── AppScope/             ← 应用级资源
├── modules/              ← HAR 共享模块
│   ├── shared-infra/     ← 日志/存储/计时器/内存
│   ├── playback-core/    ← 分块/状态机/PCM 队列/翻页
│   ├── source-core/      ← 书源规则/换源纯逻辑
│   ├── reader-core/      ← 分页/阅读流程/排版字号
│   └── playback-adapter/ ← TTS/PCM 自渲染/AVSession
├── entry/                ← 主模块（页面 + 应用编排）
│   └── src/
│       ├── main/ets/
│       │   ├── common/           ← 业务中间层（按业务域分组）
│       │   │   ├── reader/       ← 阅读控制、章节加载与缓存
│       │   │   ├── search/       ← 搜索服务与结果缓存
│       │   │   ├── source/       ← 书源门面、管理与换源
│       │   │   ├── bookshelf/    ← 书架与本地书
│       │   │   ├── platform/     ← 网络、日志与系统取证
│       │   │   └── ui/           ← UI 常量与通用辅助
│       │   ├── entryability/
│       │   └── pages/    ← UI 组件（薄，委托给 common/）
│   └── ohosTest/ets/ ← 测试代码（857 项）
├── AGENTS.md             ← 项目指令索引（agent 自动发现）
├── CLAUDE.md             ← 指向 AGENTS.md
├── run-all-tests.ps1         ← 强制验证脚本
├── docs/                 ← 文档体系（三类：用例/分析/设计 + 流程/报告）
│   ├── README.md         ← 文档体系总索引
│   ├── usecases/         ← 用例文档（按模块拆，7字段全细节）
│   ├── architecture/     ← 架构现状（overview/constraints/行数表/黑盒能力）
│   ├── adr/              ← 架构决策记录（ADR-001~008）
│   ├── reference/        ← 参考资料
│   └── workflow/         ← 流程规范（文档优先/测试约束/Slop）
├── tests/                ← node UT **1072** 全绿（npm run test:node）；设备 UT **857**（权威见 docs/architecture/overview.md §6）
│   └── node/blocks/      ← 测试块（stateful/ttsmanager/ruleengine/...）
├── test-reports/         ← 测试报告归档（git忽略，本地回溯）
└── README.md             ← 本文件
```

> 模块目录统一使用 kebab-case：业务模块采用 `<业务域>-<职责>`（如 `source-core`、`playback-adapter`）；`entry` 是应用壳、`shared-infra` 是跨业务基础设施，不强行业务化。Hvigor `module.name` 对应使用 snake_case；`@audiobook/*` 包名的后缀与目录名保持一致。

> **改功能必须先改文档**（用例→分析→设计→编码），详见 `docs/architecture/conventions.md`。

## 快速开始

### 编译

```powershell
.\build.ps1 -Mode hap   # 日常 debug HAP
.\build.ps1 -Mode app   # 发布 APP
.\build.ps1 -Mode test  # 设备测试 HAP
```

脚本自动执行 `ohpm install --all`。DevEco 默认位于 `E:\soft\DevEco Studio`，可用 `DEVECO_ROOT` 覆盖，也可用 `HVIGORW`、`OHPM`、`DEVECO_SDK_HOME` 单独覆盖。

### 运行测试

```powershell
.\run-all-tests.ps1
```

### 安装到设备/模拟器

```powershell
# 有线（USB 调试已开）：自动装到 hdc 当前在线的设备
.\install.ps1 -Device auto

# 无线：手机「设置 → 系统和更新 → 开发人员选项 → 无线调试」页上的 ip:端口（每次开启都可能变）
hdc tconn 192.168.0.100:34773        # 地址以手机页面为准
.\install.ps1 -Device phone -Address 192.168.0.100:34773

# 或者直接走 hdc
$hdc = "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
& $hdc install "entry\build\default\outputs\default\entry-default-signed.hap"
```

## 技术栈

| 能力   | 来源                           |
| ---- | ---------------------------- |
| TTS  | HarmonyOS Core Speech Kit    |
| 书源   | Legado Tauri .js 格式          |
| 存储   | HarmonyOS preferences + 文件存储 |
| 后台播放 | backgroundModes + AVSession  |
| 通信   | WebView URL 拦截（bridge:// 协议） |
| 测试   | @ohos/hypium (857 项 ohosTest) |
