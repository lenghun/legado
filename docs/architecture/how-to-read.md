# 怎么读这套文档（how-to-read）

> **给两类读者**：人（30 分钟上手）与 AI（先读哪些、按什么顺序、哪份是权威）。
> 入口只有两个：**架构事实**看 `docs/architecture/README.md`；**文件在哪**看 `docs/README.md`（主索引）。
> 本文件只给路径，不复制任何数字（数字唯一入口见 `overview.md` §6 / `line-counts.md`）。

---

## 路径 A：新 Agent / 新人上手（约 30 分钟）

| 步 | 读什么 | 目的 | 时长 |
|---|---|---|---|
| 1 | `docs/architecture/README.md` | 这套文档的分工：哪个事实归哪个文件 | 5 min |
| 2 | `docs/architecture/overview.md` §1–§4 | 系统身份、进程边界、分层、启动时序（8 步，顺序不可变） | 10 min |
| 3 | `docs/architecture/modules.md` §2–§4 | 10 个单例 + 42 个纯函数 + 15 个 UI 文件的职责与 API | 8 min |
| 4 | `docs/architecture/line-counts.md` | 哪些文件是雷区（>300 行） | 2 min |
| 5 | `docs/architecture/how-to-read.md`（本文件）§C | 黑盒在哪（7 条外部依赖边界） | 3 min |
| 6 | 需要写代码时：`AGENTS.md`「核心约束」+ `docs/analysis/02-架构约束.md` | ArkTS 严格模式 / 回调 / 持久化细则 | 按需 |

**一句话版本**：`architecture/README.md` → `overview.md` → `modules.md` → `line-counts.md`。

---

## 路径 B：改一个功能（文档优先，硬约束）

```
① 找用例     docs/usecases/M0X-*.md（这个功能应该怎么表现，7 字段）
② 找分析     docs/analysis/（为什么这么做；踩坑/错题先查 03、04，别重复掉坑）
③ 找设计     docs/design/NN-*.md（接口/数据流/算法/状态机）
④ 找代码     docs/architecture/modules.md §2–§4 → 目标 .ets；blast radius 用 codegraph explore <file>
⑤ 找边界     docs/architecture/blackbox-capabilities.md（改到 TTS / AVSession / 书源引擎 / TXT / 后台内存时必读；WebView 已于 L4 移除）
⑥ 改完回填   用例「实际证据」+「状态」；设计文档若变 → 同步；行数 → 重跑 line-counts 生成命令
⑦ 提交前     bash scripts/consistency-check.sh && python scripts/lint-check.py && bash .expert-plans/T3-证据核验.sh
```

**判据**：如果你改了代码却没改用例/设计，这条流程没走完（`docs/workflow/05-文档优先流程.md`）。

---

## 路径 C：排障 / 查历史决策

| 现象 | 先看 | 再看 |
|---|---|---|
| 听书断流/杂音/锁屏停 | `docs/architecture/blackbox-capabilities.md` BB-01、BB-03 | `docs/design/23-TTS调用路径清单.md`、`docs/analysis/06-TTS锁屏问题架构分析.md`、`docs/design/22-TTS播放状态机设计.md` |
| 搜索空/换源失败 | 图谱 BB-02、BB-04 | `docs/design/12-书源引擎.md`（注意 §4-E6 已勘误）、`docs/design/31-搜书换源最终架构.md` |
| 后台被杀/内存涨 | 图谱 BB-03、BB-07 | `_briefs/24_storage_hygiene.md`、`_briefs/21_crashforensics.md` |
| TXT 导入乱码 | 图谱 BB-05（含 E8 勘误：§1「仅支持 UTF-8」已被 v2.3.12 推翻） | `docs/design/16-本地书籍与TXT解析.md` |
| 开发机跑不起来（loopback） | `docs/analysis/08-loopback被VPN驱动阻断.md`（开发环境黑盒 BB-06） | — |
| 某个决策为什么不可逆 | `docs/design/01-架构设计.md` §八 ADR-1~6 | `docs/architecture/README.md` §6.4 作废口径登记 |
| 数字对不上（测试数/用例数/行数） | `docs/architecture/overview.md` §6 | `line-counts.md`（行数）、`modules.md` §5（模块/用例） |

**排障铁律**：先判「App 内 / 系统侧」（`overview.md` §2 进程边界），再查文档；**不要用文档里的旧数字反推现状**，一律现取（`overview.md` §6 的取法列）。

---

## 与人/AI 协作时的三条约定

1. **只有一处能写数字**：版本/测试数/用例数/行数分别只有 1 个权威文件（`overview.md` §6、`modules.md` §5、`line-counts.md`）；其他文件只写指针。
2. **文档改了要登记**：新增/删除/改名同 commit 内改 `docs/README.md` 主索引（规则 `conventions.md` §4）。
3. **机器可读产物**：`docs/architecture/knowledge-map.json`（6 类节点 + 6 种边的 kind，每条边标注 `strength`：`literal`=文档字面列出，`curated`=正文论述或推导）供 AI 走图；人走本文件的 A/B/C 三条路径。

> 依据：三条路径沿用 `docs/architecture/README.md` §2 并补齐「改功能」与「排障」的具体落点；黑盒落点来自 `blackbox-capabilities.md` 的各条 ⑥ 字段。
