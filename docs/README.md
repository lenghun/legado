# 开源听书 · 文档索引（L0）

> **读者**：先读这里，再按路由进专题。**不写**：细节（进 L2）、历史（已删除）。
> **最后核验**：2026-11-06

## 1. 这是什么（30 秒版）

HarmonyOS NEXT 小说听书 App：导入 Legado 书源 → 搜索开书 → TTS 听书（后台/锁屏可播）→ 本地 TXT 也支持。
核心链：`BookSourceEngine`(门面) → `ArkBookSourceEngine`(规则引擎，纯 ArkTS) → `TTSManager`(朗读) → `AVSessionManager`(后台/通知栏)。

## 2. 三条阅读路径

| 我要… | 读 |
|---|---|
| 改代码前知道不能违反什么 | `docs/architecture/constraints.md` |
| 搞懂整体怎么跑 | `docs/architecture/overview.md` → `modules.md` |
| 查外部依赖为什么这样 | `docs/architecture/blackbox-capabilities.md` |
| 改某功能前看验收口径 | `docs/usecases/MNN-*.md` |
| 跑门禁/提交流程 | `docs/workflow/11-质量门禁.md` |

## 3. 文档清单（61 篇，全部现行）

| 路径 | 类型 | 编号 | 一句话内容 | 权威/专题 | 状态 |
|------|------|------|------------|-----------|------|
| `docs/architecture/README.md` | 架构 | — | 架构文档 · 唯一权威入口 | 权威 | 现行 |
| `docs/architecture/blackbox-capabilities.md` | 架构 | — | 黑盒能力图谱（Blackbox Capabilities） | 权威 | 现行 |
| `docs/architecture/constraints.md` | 架构 | — | 架构约束与实现细则（constraints） | 权威 | 现行 |
| `docs/architecture/conventions.md` | 架构 | — | 文档规范（conventions） | 权威 | 现行 |
| `docs/architecture/dependencies.md` | 架构 | — | 依赖规则与不变量（dependencies） | 权威 | 现行 |
| `docs/architecture/how-to-read.md` | 架构 | — | 怎么读这套文档（how-to-read） | 权威 | 现行 |
| `docs/architecture/line-counts.md` | 架构 | — | 行数表（line-counts） | 权威 | 现行 |
| `docs/architecture/modules.md` | 架构 | — | 模块清单（modules） | 权威 | 现行 |
| `docs/architecture/overview.md` | 架构 | — | 架构总览（overview） | 权威 | 现行 |
| `docs/design/00-系统总览.md` | 设计 | 00 | 系统总览（design/00） | 专题 | 现行 |
| `docs/design/01-架构设计.md` | 设计 | 01 | 架构设计（design/01） | 专题 | 现行 |
| `docs/design/02-数据流.md` | 设计 | 02 | 数据流设计 | 专题 | 现行 |
| `docs/design/03-状态机.md` | 设计 | 03 | 状态机设计 | 专题 | 现行 |
| `docs/design/04-算法设计.md` | 设计 | 04 | 算法设计 | 专题 | 现行 |
| `docs/design/06-书架与搜索.md` | 设计 | 06 | 书架与搜索 — 设计手册 | 专题 | 现行 |
| `docs/design/07-阅读器.md` | 设计 | 07 | 11. 阅读器设计手册 | 专题 | 现行 |
| `docs/design/08-章节目录.md` | 设计 | 08 | 12. 章节目录设计手册 | 专题 | 现行 |
| `docs/design/09-书源管理.md` | 设计 | 09 | 13 — 书源管理（SourceView / BookSourceManager | 专题 | 现行 |
| `docs/design/10-设置与自测.md` | 设计 | 10 | 14 — 设置与自测（SettingsView / SelfTest / oho | 专题 | 现行 |
| `docs/design/11-语音听书引擎.md` | 设计 | 11 | TTS 听书引擎架构分析 | 专题 | 现行 |
| `docs/design/13-书架与位置管理.md` | 设计 | 13 | 书架与位置管理 — 设计手册 | 专题 | 现行 |
| `docs/design/14-缓存与预加载.md` | 设计 | 14 | 23 — 缓存与预加载（ContentCache） | 专题 | 现行 |
| `docs/design/15-媒体会话与后台播放.md` | 设计 | 15 | 24 — AVSession 与后台播放（AVSessionManager /  | 专题 | 现行 |
| `docs/design/16-本地书籍与TXT解析.md` | 设计 | 16 | 25 — 本地书籍与 TXT 解析（LocalBookManager / Txt | 专题 | 现行 |
| `docs/design/17-测试体系与对抗式验证.md` | 设计 | 17 | 30 — 测试体系与对抗式验证 | 专题 | 现行 |
| `docs/design/18-统一日志框架.md` | 设计 | 18 | 18-统一日志框架.md | 专题 | 现行 |
| `docs/design/20-UI设计规范.md` | 设计 | 20 | 开源听书 UI设计规范 v2.0 | 专题 | 现行 |
| `docs/design/21-听书交互规则.md` | 设计 | 21 | 听书交互规则 | 专题 | 现行 |
| `docs/design/22-TTS播放状态机设计.md` | 设计 | 22 | TTS播放状态机设计 | 专题 | 现行 |
| `docs/design/23-TTS调用路径清单.md` | 设计 | 23 | TTS调用路径清单 | 专题 | 现行 |
| `docs/design/24-内容标识驱动架构.md` | 设计 | 24 | 内容标识驱动架构设计 | 专题 | 现行 |
| `docs/design/25-状态机驱动架构v2.md` | 设计 | 25 | 状态机驱动架构（v2.0） | 专题 | 现行 |
| `docs/design/26-TTS引擎哑死自动重建设计.md` | 设计 | 26 | 26 - TTS引擎哑死自动重建设计（startWatchdog） | 专题 | 现行 |
| `docs/design/28-跨页后退数段-架构审核-2026-10-27.md` | 设计 | 28 | 跨页后退数段 — 架构审核报告（2026-10-27） | 专题 | 现行 |
| `docs/design/29-书源检测清除卡死根因与方案.md` | 设计 | 29 | 书源检测清除卡死+全删 — 根因定性与修复方案（2026-10-24） | 专题 | 现行 |
| `docs/design/30-换源当日任务缓存机制.md` | 设计 | 30 | 换源架构 v2：当日任务缓存机制 + 换源按钮bug（设计文档，2026-10- | 专题 | 现行 |
| `docs/design/31-搜书换源最终架构.md` | 设计 | 31 | 搜书与换源 — 最终架构与流程（用户拍板版，送审 2026-10-24） | 专题 | 现行 |
| `docs/design/34-规则引擎ArkTS化-L4.md` | 设计 | 34 | 34 · 规则引擎 ArkTS 化（L4：去掉内置浏览器） | 专题 | 现行 |
| `docs/design/README.md` | 设计 | — | 设计手册索引（本目录说明） | 专题 | 现行 |
| `docs/usecases/M01-导入搜索.md` | 用例 | M01 | M01 导入与搜索 — 用例文档（A01-A21） | 权威 | 现行 |
| `docs/usecases/M02-阅读翻页.md` | 用例 | M02 | M02 阅读翻页 — 用例文档（B01-B15） | 权威 | 现行 |
| `docs/usecases/M03-听书播放.md` | 用例 | M03 | M03 听书播放 — 用例文档（C01-C20） | 权威 | 现行 |
| `docs/usecases/M04-断点续读.md` | 用例 | M04 | M04 断点续读 — 用例文档（D01-D10） | 权威 | 现行 |
| `docs/usecases/M05-换源.md` | 用例 | M05 | M05 换源 — 用例文档（E01-E10） | 权威 | 现行 |
| `docs/usecases/M06-书源管理.md` | 用例 | M06 | M06 书源管理 — 用例文档（F01-F10） | 权威 | 现行 |
| `docs/usecases/M07-书架管理.md` | 用例 | M07 | M07 书架管理 — 用例文档（G01-G10） | 权威 | 现行 |
| `docs/usecases/M08-设置缓存.md` | 用例 | M08 | M08 设置与缓存 — 用例文档（H01-H08） | 权威 | 现行 |
| `docs/usecases/M09-异常边界.md` | 用例 | M09 | M09 异常与边界 — 用例文档（I01-I15） | 权威 | 现行 |
| `docs/usecases/M10-睡眠定时.md` | 用例 | M10 | M10 睡眠定时 — 用例文档（J01-J05） | 权威 | 现行 |
| `docs/usecases/M11-规则引擎.md` | 用例 | M11 | M11 规则引擎与正文抓取 — 用例文档（R01-R12） | 权威 | 现行 |
| `docs/usecases/README.md` | 用例 | — | 用例文档索引（本目录说明） | 权威 | 现行 |
| `docs/workflow/01-研发流程.md` | 流程 | 01 | 开发工作流 | 专题 | 现行 |
| `docs/workflow/02-设计评审.md` | 流程 | 02 | 设计评审流程 | 专题 | 现行 |
| `docs/workflow/03-代码评审.md` | 流程 | 03 | 代码评审流程 | 专题 | 现行 |
| `docs/workflow/04-部署流程.md` | 流程 | 04 | 部署流程 | 专题 | 现行 |
| `docs/workflow/05-文档优先流程.md` | 流程 | 05 | 05 文档优先流程 — 先文档后编码硬约束 | 专题 | 现行 |
| `docs/workflow/07-测试约束.md` | 流程 | 07 | 测试约束 | 专题 | 现行 |
| `docs/workflow/08-缺陷修复流程.md` | 流程 | 08 | Bug 修复流程 | 专题 | 现行 |
| `docs/workflow/09-性能审计.md` | 流程 | 09 | 性能审计流程 | 专题 | 现行 |
| `docs/workflow/11-质量门禁.md` | 流程 | 11 | 质量门禁 | 专题 | 现行 |
| `docs/workflow/17-代码修改检查清单.md` | 流程 | 17 | 代码修改检查清单 | 专题 | 现行 |
