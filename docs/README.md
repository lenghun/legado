# 文档体系 · 主索引（唯一文件清单）

> **本文件是唯一主索引**：每份 `.md` 有且仅有一行；5 个子目录 README 只做「本目录说明」，不再维护清单（规则 `docs/architecture/conventions.md` §4）。
> **机器可解析**：下表固定 6 列 —— `路径 | 类型 | 编号 | 一句话内容 | 权威 or 专题 | 状态`；路径列可直接 `test -f`。
> **数字不写在这里**：版本/测试数见 `docs/architecture/overview.md` §6，模块与用例数见 `modules.md` §5，行数见 `line-counts.md`。
> **读者**：人 + AI。三条阅读路径见 `docs/architecture/how-to-read.md`。

## 1. 索引表（145 行）

| 路径 | 类型 | 编号 | 一句话内容 | 权威 or 专题 | 状态 |
|------|------|------|------------|--------------|------|
| AGENTS.md | 根治理 | — | 项目指令入口：环境/约束/文档入口指针（无重复索引） | 权威 | 现行 |
| CLAUDE.md | 根治理 | — | 指向 AGENTS.md 的单行占位 | 专题 | 现行 |
| PRIVACY.md | 根治理 | — | 隐私政策（上架合规） | 专题 | 现行 |
| README.md | 根治理 | — | 项目介绍 + 版本表 + 快速开始 | 专题 | 现行 |
| SECURITY-AUDIT.md | 根治理 | — | 安全合规审查报告（含已修正项） | 专题 | 历史 |
| _briefs/10_switchui.md | 简报 | 10 | 换源面板两处修复 | 专题 | 历史 |
| _briefs/11_stepback.md | 简报 | 11 | 后台切换听书断链修复 | 专题 | 历史 |
| _briefs/12_stepback2.md | 简报 | 12 | 回退 11 号错误补丁 + 删 userNavPending | 专题 | 历史 |
| _briefs/13_cleanup.md | 简报 | 13 | 体检问题收尾 | 专题 | 历史 |
| _briefs/14_tts_rebuild.md | 简报 | 14 | 引擎哑死自动重建（BB-01 原始证据） | 专题 | 历史 |
| _briefs/15_memfix.md | 简报 | 15 | 内存审计 P1+P2 收尾 | 专题 | 历史 |
| _briefs/16_fontsize.md | 简报 | 16 | 字号调节实现（落点勘误相关） | 专题 | 历史 |
| _briefs/17_bgrebuild.md | 简报 | 17 | 退后台销毁重建 TTS 引擎 + 删减 1 补丁（BB-01/03） | 专题 | 历史 |
| _briefs/18_fontrow.md | 简报 | 18 | 字号控制单独一行 | 专题 | 历史 |
| _briefs/19_fontslider.md | 简报 | 19 | 控制区重排 | 专题 | 历史 |
| _briefs/20_fgunload.md | 简报 | 20 | 删回前台健康检查重复重读 | 专题 | 历史 |
| _briefs/21_crashforensics.md | 简报 | 21 | 崩溃取证三件套（BB-07 原始证据） | 专题 | 历史 |
| _briefs/22_deep_audit_audio_continuity_bg_mem.md | 简报 | 22 | 22 项深度审计：杂音/不连续/后台/内存（BB-01/02/05/07） | 专题 | 历史 |
| _briefs/23_audit_closure.md | 简报 | 23 | 四类问题审计闭环（v2.3.12） | 专题 | 历史 |
| _briefs/24_storage_hygiene.md | 简报 | 24 | 内存与存储卫生（BB-02/03/07） | 专题 | 历史 |
| _briefs/25_webview_lazy.md | 简报 | 25 | WebView 按需挂载 + 空闲释放（BB-02） | 专题 | 历史 |
| _briefs/5_checkclean.md | 简报 | 5 | 检测清除重构（用户拍板） | 专题 | 历史 |
| _briefs/6_searchflow.md | 简报 | 6 | 搜书流程精简（BB-04 原始证据） | 专题 | 历史 |
| _briefs/7_switchsource.md | 简报 | 7 | 换源流程精简（BB-04 原始证据） | 专题 | 历史 |
| _briefs/8_switchtask.md | 简报 | 8 | 换源当日任务缓存 + 换源按钮点击 bug | 专题 | 历史 |
| _briefs/9_switchtask2.md | 简报 | 9 | 换源任务缓存修正（取消过期 + 手动刷新） | 专题 | 历史 |
| docs/README.md | 索引 | — | 本文件：唯一主索引（6 列机器可解析表） | 权威 | 现行 |
| docs/analysis/01-需求分析.md | 分析 | 01 | 需求清单 + 用户画像 + 使用场景 | 专题 | 现行 |
| docs/analysis/02-架构约束.md | 分析 | 02 | ArkTS 严格模式 / 颜色 / 组件加载 / WebView bridge / TTS 回调 / AVSession / 持久化 / 搜索 / 书源导入 / AI 可读性（行数上限口径见 `docs/architecture/dependencies.md` §5，逐文件数值见 `docs/architecture/line-counts.md`） | 专题 | 现行 |
| docs/analysis/03-踩坑笔记.md | 分析 | 03 | 踩过的坑（实测 23 条；编号 1–11、15–19、21–27，缺口 12–14/20 不补） | 专题 | 现行 |
| docs/analysis/04-错题记录.md | 分析 | 04 | 错题记录（实测 15 条，最大编号 #17） | 专题 | 现行 |
| docs/analysis/05-模块特性矩阵.md | 分析 | 05 | 模块特性 × 业界对比 | 专题 | 现行 |
| docs/analysis/06-TTS锁屏问题架构分析.md | 分析 | 06 | TTS 锁屏/后台播放问题深度分析（含历史版本现场记录，属历史证据，不改写） | 专题 | 现行 |
| docs/analysis/07-业界对比分析.md | 分析 | 07 | 业界听书 App 最佳实践对比 + 吸收的改进 | 专题 | 现行 |
| docs/analysis/08-loopback被VPN驱动阻断.md | 分析 | 08 | loopback TCP 被 Array SSL VPN ATP 驱动阻断（开发环境黑盒） | 专题 | 现行 |
| docs/analysis/09-harmonyos音频知识归档.md | 分析 | 09 | HarmonyOS 音频焦点 / 后台保活知识归档 | 专题 | 现行 |
| docs/analysis/27-书源系统摸底报告.md | 分析 | 27 | 书源系统现状摸底（引擎/管线/数据结构） | 专题 | 现行 |
| docs/analysis/README.md | 索引 | — | 本目录说明（清单以主索引为准） | 专题 | 现行 |
| docs/architecture/README.md | 架构 | — | 先读哪个 / 事实归谁 / 防复发 | 权威 | 现行 |
| docs/architecture/blackbox-capabilities.md | 架构 | — | BB-01~07 黑盒边界行为 / 硬约束 / 取证命令 / 失效信号（人+AI） | 权威 | 现行 |
| docs/architecture/conventions.md | 架构 | — | 编号/命名/登记/黑盒/行数/凭据六类规范 + 白名单 12 条 | 权威 | 现行 |
| docs/architecture/dependencies.md | 架构 | — | 依赖规则 + INV-01~07 守护命令 + 行数红线口径 + 外部依赖隔离 | 权威 | 现行 |
| docs/architecture/how-to-read.md | 架构 | — | 三条阅读路径：新 Agent 上手 / 改功能 / 排障 | 权威 | 现行 |
| docs/architecture/invariants.md | 架构 | — | INV-01~07 原始登记（冻结，正文已并入 dependencies.md §3） | 权威 | 冻结 |
| docs/architecture/knowledge-map.json | 架构 | — | 机器可读知识图谱：6 类节点（代码/文档/用例/测试/模块/黑盒）+ 4 类语义边落实为 6 种 kind（code-design、usecase-code、usecase-test、doc-blackbox、code-test、module-code），每条边带 strength=literal/curated | 权威 | 现行 |
| docs/architecture/line-counts.md | 架构 | — | 每个 .ets 的职责/上限/实测行数（脚本生成，禁止手工改） | 权威 | 现行 |
| docs/architecture/modules.md | 架构 | — | 10 单例 + 42 纯函数 + 15 UI 文件的职责/API/落点；§5 模块↔用例权威表 | 权威 | 现行 |
| docs/architecture/overview.md | 架构 | — | 系统身份·进程边界·分层·启动时序·规模与测试事实（唯一写入口 §6） | 权威 | 现行 |
| docs/archive/opencode-audio-focus.md | 归档 | — | OpenCode 音频焦点任务（归档） | 专题 | 历史 · 归档 |
| docs/archive/opencode-setchapter-task.md | 归档 | — | OpenCode 设章任务（归档） | 专题 | 历史 · 归档 |
| docs/archive/opencode-ssot-task.md | 归档 | — | OpenCode SSOT 任务（归档） | 专题 | 历史 · 归档 |
| docs/archive/opencode-tasks.md | 归档 | — | OpenCode 任务记录（归档） | 专题 | 历史 · 归档 |
| docs/design/00-系统总览.md | 设计 | 00 | 使用指南 + 历史里程碑 + 已知问题（架构部分已迁至 `docs/architecture/`） | 专题 | 现行 |
| docs/design/01-架构设计.md | 设计 | 01 | 设计目标 + 扩展点 + ADR-1~6（分层/模块/行数已迁至 `docs/architecture/`） | 专题 | 现行 |
| docs/design/02-数据流.md | 设计 | 02 | 7 条数据流（搜索/导入/阅读/TTS/换源/后台/页码） | 专题 | 现行 |
| docs/design/03-状态机.md | 设计 | 03 | 4 套状态机（TTS/ReaderPage/搜索/睡眠定时） | 专题 | 现行 |
| docs/design/04-算法设计.md | 设计 | 04 | 8 个核心算法（分页/排序/解析/分块/LRU 等） | 专题 | 现行 |
| docs/design/06-书架与搜索.md | 设计 | 06 | BookshelfView + SearchSort + AlertDialogHelper | 专题 | 现行 |
| docs/design/07-阅读器.md | 设计 | 07 | ReaderPage + ProgressBar + Pagination | 专题 | 现行 |
| docs/design/08-章节目录.md | 设计 | 08 | ChapterListPage + ChapterListLoader | 专题 | 现行 |
| docs/design/09-书源管理.md | 设计 | 09 | SourceView + BookSourceManager + SourceParser | 专题 | 现行 |
| docs/design/10-设置与自测.md | 设计 | 10 | SettingsView + SelfTest + ohosTest | 专题 | 现行 |
| docs/design/11-语音听书引擎.md | 设计 | 11 | TTSManager + TTSChunker + ReadingFlow | 专题 | 现行 |
| docs/design/12-书源引擎.md | 设计 | 12 | 书源引擎旧设计（WebView 时代）；L4 后已被 34 取代，保留作历史 | 专题 | 历史 |
| docs/design/13-书架与位置管理.md | 设计 | 13 | BookshelfManager + Storage | 专题 | 现行 |
| docs/design/14-缓存与预加载.md | 设计 | 14 | ContentCache | 专题 | 现行 |
| docs/design/15-媒体会话与后台播放.md | 设计 | 15 | AVSessionManager + AVSessionFlow | 专题 | 现行 |
| docs/design/16-本地书籍与TXT解析.md | 设计 | 16 | LocalBookManager + TxtParser | 专题 | 现行 |
| docs/design/17-测试体系与对抗式验证.md | 设计 | 17 | 测试分层/套件/对抗方法论（测试数见 `docs/architecture/overview.md` §6） | 专题 | 现行 |
| docs/design/18-统一日志框架.md | 设计 | 18 | hilog 统一封装 + LogExporter | 专题 | 现行 |
| docs/design/19-设计审计清单.md | 设计 | 19 | 设计审计 token + 风格规范检查表 | 专题 | 现行 |
| docs/design/20-UI设计规范.md | 设计 | 20 | 全 App 统一 UI 规范（布局/配色/字体/交互） | 专题 | 现行 |
| docs/design/21-听书交互规则.md | 设计 | 21 | 听书行为规则（暂停恢复、锁屏、翻页、失败处理） | 专题 | 现行 |
| docs/design/22-TTS播放状态机设计.md | 设计 | 22 | wasInterrupted + isUserPaused 状态机 | 专题 | 现行 |
| docs/design/23-TTS调用路径清单.md | 设计 | 23 | 所有 TTS 调用路径 + 历史问题记录 | 专题 | 现行 |
| docs/design/24-内容标识驱动架构.md | 设计 | 24 | 内容标识驱动（SSOT）架构 | 专题 | 现行 |
| docs/design/25-状态机驱动架构v2.md | 设计 | 25 | 状态机驱动架构 v2（原 `task_plan.md` 结论沉淀地） | 专题 | 现行 |
| docs/design/26-TTS引擎哑死自动重建设计.md | 设计 | 26 | 引擎哑死看门狗：doSpeak 后 4s 无 onStart → 重建引擎重读 | 专题 | 现行 |
| docs/design/27-字号调节设计-2026-10-26.md | 设计 | 27 | 字号 A± 步进 16–32 / 持久化 / 重排保持当前段（实现落点 `pages/components/ReaderControls.ets`） | 专题 | 现行 |
| docs/design/28-跨页后退数段-架构审核-2026-10-27.md | 设计 | 28 | 跨页后退数段：终案 = 退后台销毁重建 TTS + 删减 stepBack 补丁 | 专题 | 现行 |
| docs/design/29-书源检测清除卡死根因与方案.md | 设计 | 29 | 书源检测清除卡死 + 全删：根因定性与修复方案（原日期命名，D2 给号） | 专题 | 现行 |
| docs/design/30-换源当日任务缓存机制.md | 设计 | 30 | 换源 v2 当日任务缓存：结果永不过期 + 手动「缓存刷新」原子替换 | 专题 | 现行 |
| docs/design/31-搜书换源最终架构.md | 设计 | 31 | 搜书与换源最终架构与流程（并发/过滤/排序） | 专题 | 现行 |
| docs/design/32-播放状态机与事件溯源日志设计.md | 设计 | 32 | 播放状态机 + 事件溯源日志（`FileLogger` 的 `[ST]` 行） | 专题 | 现行 |
| docs/design/34-规则引擎ArkTS化-L4.md | 设计 | 34 | 规则引擎 ArkTS 化（去掉 WebView）：架构/语义对齐/parity/回退/缺口 | 权威 | 现行 |
| docs/reference/bridge-engine.html | 参考 | — | 旧 bridge 规则引擎原文（parity 基线 + 回滚参考，不参与运行时） | 专题 | 历史 |
| docs/design/33-音频架构审核报告.md | 设计 | 33 | 音频架构审核（2026-10-23 实测日志 + 4 文件逐行审读，历史报告） | 专题 | 现行 |
| docs/design/DESIGN.md | 设计 | — | Google DESIGN.md token 规范（英文名，工具约定例外） | 专题 | 现行 |
| docs/design/README.md | 索引 | — | 本目录说明（清单以主索引为准） | 专题 | 现行 |
| docs/reports/01-功能验证报告.md | 报告 | 01 | 2026-10-18 用例验证快照（现行用例数与验证状态见 modules.md §5，本报告数字不下沉） | 专题 | 历史 |
| docs/reports/02-对抗测试报告.md | 报告 | 02 | 6轮对抗测试 + 11个bug + 变异测试7/7 | 专题 | 历史 |
| docs/reports/03-测试覆盖率.md | 报告 | 03 | 覆盖率报告 | 专题 | 历史 |
| docs/reports/04-功能用例UT矩阵.md | 报告 | 04 | 功能×用例×UT 覆盖矩阵（报告期快照；测试数口径唯一入口见 overview.md §6） | 专题 | 历史 |
| docs/reports/05-对抗式诊断报告-20轮.md | 报告 | 05 | 20轮全方位对抗式诊断（8个问题/0个P0P1） | 专题 | 历史 |
| docs/reports/06-上架修复清单.md | 报告 | 06 | 上架修复清单 | 专题 | 历史 |
| docs/reports/07-代码与设计文档对应关系审核报告.md | 报告 | 07 | 代码与设计文档对应关系审核 | 专题 | 历史 |
| docs/reports/08-架构师审核报告-上架合规.md | 报告 | 08 | 架构师上架合规审核 | 专题 | 历史 |
| docs/reports/09-v1.3.2-用例验证报告.md | 报告 | 09 | v1.3.2用例验证报告 | 专题 | 历史 |
| docs/reports/10-v1.3.3-RCA回溯报告.md | 报告 | 10 | v1.3.3完整RCA回溯（BUG-001~012 + HIST-001~026） | 专题 | 历史 |
| docs/reports/11-v1.3.3-风格审核报告.md | 报告 | 11 | v1.3.3风格审核报告 | 专题 | 历史 |
| docs/reports/12-v2.3.0装机复盘与书源清除bug分析.md | 报告 | 12 | 装机复盘 + 书源清除针对性修复 + 真机复验 | 专题 | 历史 |
| docs/reports/13-v2.3.12-四类问题审计与加固报告.md | 报告 | 13 | 22项问题(杂音/不连续/后台/内存) + 三轮独立审查 + 10项修复 + 真机验证 | 专题 | 历史 |
| docs/reports/14-搜索脏数据取证.md | 报告 | 14 | app_20261024.log 搜索脏数据实锤取证（+ 搜索乱象诊断/搜索结果页审视合并归档） | 专题 | 历史 |
| docs/reports/README.md | 索引 | — | 本目录说明（清单以主索引为准） | 专题 | 现行 |
| docs/reports/密钥泄漏排查-2026-11-03.md | 报告 | — | T8：2 处明文 API Key 脱敏（ea3d5ff 引入、已推远端历史→必轮换）+ 全仓敏感扫描分类(95 命中/2 真密钥) + pre-commit 防复发规则 | 专题 | 历史 |
| docs/reports/文档治理基线盘点-2026-11-03.md | 报告 | — | T1：140份md全量清点 + 50条失效台账(5类) + 事实源登记表 + D1/D2/D4/D5/D8落档 | 专题 | 历史 |
| docs/reports/文档门禁演练记录-2026-11-03.md | 报告 | — | T5A：修假绿（Python 解析替代 grep -P）+ 空转自检 + node UT/设备 UT 双口径 + 8 组演练 + 4 条已知红点 | 专题 | 历史 |
| docs/usecases/M01-导入搜索.md | 用例 | M01 | 导入与搜索 用例集（7 字段；用例数与验证状态见 modules.md §5 与本行状态列） | 专题 | 现行 · 证据待采集 |
| docs/usecases/M02-阅读翻页.md | 用例 | M02 | 阅读与翻页 用例集（7 字段；用例数与验证状态见 modules.md §5 与本行状态列） | 专题 | 现行 · UX重构 B16-B20 待验证 |
| docs/usecases/M03-听书播放.md | 用例 | M03 | 听书播放 用例集（7 字段；用例数与验证状态见 modules.md §5 与本行状态列） | 专题 | 现行 · 逐页 speak 回退后待重新验证 |
| docs/usecases/M04-断点续读.md | 用例 | M04 | 断点续读 用例集（7 字段；用例数与验证状态见 modules.md §5 与本行状态列） | 专题 | 现行 · 页码修复待验证 |
| docs/usecases/M05-换源.md | 用例 | M05 | 换源 用例集（7 字段；用例数与验证状态见 modules.md §5 与本行状态列） | 专题 | 现行 · 部分待验证 |
| docs/usecases/M06-书源管理.md | 用例 | M06 | 书源管理 用例集（7 字段；用例数与验证状态见 modules.md §5 与本行状态列） | 专题 | 现行 · 证据待采集 |
| docs/usecases/M07-书架管理.md | 用例 | M07 | 书架管理 用例集（7 字段；用例数与验证状态见 modules.md §5 与本行状态列） | 专题 | 现行 · 部分待验证 |
| docs/usecases/M08-设置缓存.md | 用例 | M08 | 设置与缓存 用例集（7 字段；用例数与验证状态见 modules.md §5 与本行状态列） | 专题 | 现行 · 部分待验证 |
| docs/usecases/M09-异常边界.md | 用例 | M09 | 异常与边界 用例集（7 字段；用例数与验证状态见 modules.md §5 与本行状态列） | 专题 | 现行 · 证据待采集 |
| docs/usecases/M10-睡眠定时.md | 用例 | M10 | 睡眠定时 用例集（7 字段；用例数与验证状态见 modules.md §5 与本行状态列） | 专题 | 现行 · J02 修复待验证 |
| docs/usecases/M11-规则引擎.md | 用例 | M11 | 规则引擎与正文抓取 12 项（R01-R12）：CSS/伪类/JSONPath/列表/抢救/A 类源/脚本拒绝/空章跳过 | 权威 | 现行 |
| docs/usecases/README.md | 索引 | — | 本目录说明（清单以主索引为准） | 专题 | 现行 |
| docs/workflow/01-研发流程.md | 流程 | 01 | 9 阶段研发流程 | 专题 | 现行 |
| docs/workflow/02-设计评审.md | 流程 | 02 | 设计评审流程 | 专题 | 现行 |
| docs/workflow/03-代码评审.md | 流程 | 03 | 代码评审流程（ArkTS 规范/分层/行数/举一反三） | 专题 | 现行 |
| docs/workflow/04-部署流程.md | 流程 | 04 | 部署流程（编译→签名→安装→验证→hilog） | 专题 | 现行 |
| docs/workflow/05-文档优先流程.md | 流程 | 05 | 文档优先流程（硬约束：先文档后编码） | 专题 | 现行 |
| docs/workflow/06-代码图谱规则.md | 流程 | 06 | CodeGraph 使用规则 | 专题 | 现行 |
| docs/workflow/07-测试约束.md | 流程 | 07 | 测试约束（双口径：node UT / 设备 UT） | 专题 | 现行 |
| docs/workflow/08-缺陷修复流程.md | 流程 | 08 | 缺陷修复流程（复现→溯源→grep→修复→错题→防护） | 专题 | 现行 |
| docs/workflow/09-性能审计.md | 流程 | 09 | 性能审计流程 | 专题 | 现行 |
| docs/workflow/10-人工智能代码质量检查.md | 流程 | 10 | Slop 检查清单 | 专题 | 现行 |
| docs/workflow/11-质量门禁.md | 流程 | 11 | 质量门禁 | 专题 | 现行 |
| docs/workflow/12-SkillHub技能与代码审核流程.md | 流程 | 12 | SkillHub 技能审核 + 代码审核集成 | 专题 | 现行 |
| docs/workflow/13-自动化检查与验证流程.md | 流程 | 13 | 自动化检查 + CI 验证流程 | 专题 | 现行 |
| docs/workflow/14-技能体系与研发流程.md | 流程 | 14 | 技能体系固化 + 12 步研发流程 + 决策树 | 专题 | 现行 |
| docs/workflow/15-研发流程提示词.md | 流程 | 15 | 研发流程各阶段提示词模板 | 专题 | 现行 |
| docs/workflow/16-看门狗设计经验最终版.md | 流程 | 16 | 看门狗设计经验总结 | 专题 | 现行 |
| docs/workflow/17-代码修改检查清单.md | 流程 | 17 | 改前改后检查 + 虚拟架构师审核门控 | 专题 | 现行 |
| docs/workflow/18-代码质量规则-精炼版.md | 流程 | 18 | 4 本经典书籍精炼规则 | 专题 | 现行 |
| docs/workflow/19-虚拟架构师-精简索引.md | 流程 | 19 | 虚拟架构师审核精简索引 | 专题 | 现行 |
| docs/workflow/20-虚拟架构师知识库.md | 流程 | 20 | 虚拟架构师审核知识库 | 专题 | 现行 |
| docs/workflow/README.md | 索引 | — | 本目录说明（清单以主索引为准） | 专题 | 现行 |
| openspec/specs/architecture-guard/spec.md | 规范 | — | 架构守卫 Spec（baseline：invariants + depcruiser 现状） | 专题 | 现行 |
| openspec/specs/source-search/spec.md | 规范 | — | 源搜索与聚合 Spec（baseline） | 专题 | 现行 |
| openspec/specs/tts-playback/spec.md | 规范 | — | TTS 听书播放 Spec（baseline） | 专题 | 现行 |
| tests/README.md | 测试 | — | 三层 UT 架构说明（node 601 / 设备 925 双口径） | 专题 | 现行 |

## 2. 白名单（12 条，不含本表；新增须写理由）

不在上表的 `.md` 只有白名单内对象，完整理由见 `docs/architecture/conventions.md` §3：

| # | 对象 | 理由（摘要） |
|---|------|--------------|
| 1 | `docs/archive/qa-logs/*.md`（10 份隐藏日志） | 过程中间日志，零读者；D6 裁决排除 |
| 2 | `_briefs/` 之外的 `.opencode/` 等工具目录 | 工具生成物，不属文档体系 |
| 3 | `.expert-plans/`、`.expert-bus/`、`.expert-taskboards/` | 编排工作区，非交付文档 |
| 4 | `.expert-lessons.md`（根，隐藏） | 编排经验池，非交付文档 |

> 其余 8 条例外（architecture 英文名、`DESIGN.md`、`M01–M10`、3 份日期命名报告、`archive/` 4 份、`openspec/` 3 份、`tests/README.md`）**已经登记在上表**，不是白名单排除项。

## 3. 黑盒条目索引（BB-01~07 → 权威条目在 `docs/architecture/blackbox-capabilities.md`）

| 黑盒 | 一句话 | 专题文档 |
|------|--------|----------|
| BB-01 | 系统 TTS 引擎（playType:1 / 4000ms 哑死守护 / 8000 字符上限） | `docs/design/11-语音听书引擎.md`、`22-`、`23-`、`26-` |
| BB-02 | ~~WebView + Chromium 内核~~ **已于 2026-11-05 移除**（规则引擎 ArkTS 化） | `docs/design/34-规则引擎ArkTS化-L4.md`、`docs/reference/bridge-engine.html` |
| BB-03 | AVSession / 音频焦点 / 长时任务（15s 心跳、40Hz 保活音、10 分钟配额） | `docs/design/15-媒体会话与后台播放.md`、`docs/analysis/09-harmonyos音频知识归档.md` |
| BB-04 | Legado 书源运行时语义（桥接协议、并发、去抖） | `docs/analysis/27-书源系统摸底报告.md`、`_briefs/6_searchflow.md` |
| BB-05 | 文件编码与 TXT 流式解析（UTF-8 假设已被 v2.3.12 推翻，见图谱 §4-E8） | `docs/design/16-本地书籍与TXT解析.md` |
| BB-06 | 开发环境 loopback 被 VPN 驱动阻断（不计入用户侧 7 条） | `docs/analysis/08-loopback被VPN驱动阻断.md` |
| BB-07 | 后台内存与进程被杀（常驻三档 242→110→61MB；SIGKILL 取证） | `_briefs/21_crashforensics.md`、`_briefs/24_storage_hygiene.md` |

## 4. 统计（脚本可复跑，不写死数字表）

```bash
# 各目录 .md 数量
for d in usecases analysis design workflow reports architecture archive; do printf "%s %s
" "$d" "$(ls docs/$d/*.md 2>/dev/null | wc -l)"; done
# 本表行数（应等于 docs 内 .md 数 + 根 5 + _briefs 21 + openspec 3 + tests 1）
grep -c "^| docs/\|^| AGENTS\|^| _briefs/\|^| openspec/\|^| tests/\|^| README.md" docs/README.md
# 重复登记（应为空）
awk -F'|' '/^\| (docs|_briefs|openspec|tests)\//{print $2}' docs/README.md | sort | uniq -d
```

## 5. 五类文档边界（一句话版）

用例=做什么（`usecases/`）｜分析=为什么（`analysis/`）｜设计=怎么做（`design/`）｜流程=怎么协作（`workflow/`）｜报告=验证结果（`reports/`）；架构事实与规范一律在 `docs/architecture/`。

> 依据：主索引重建依据 `.expert-plans/T2-索引需求.md` A–E 组 + `.expert-plans/T3-索引需求.md` §1 + T1 台账 L14–L17/L39–L48；编号与白名单依据 `docs/architecture/conventions.md`。
