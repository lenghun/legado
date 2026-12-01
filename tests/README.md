# tests/ — 三层UT架构（UT架构重设计）

> 背景：原938个UT全部集中在 `entry/src/ohosTest/ets/test/Ability.test.ets`，必须连接
> 真机/模拟器才能跑（hvigor ohosTest），设备离线=UT瘫痪。本目录第1层（node UT，当前口径见 `npm run test:node` 末行；权威 `docs/architecture/overview.md` §6）把**纯逻辑UT**
> 解放到Node直跑（毫秒级、零设备依赖、CI友好），设备能力测试留在第2层真机。

## 三层架构

| 层 | 位置 | 依赖设备 | 运行方式 | 覆盖内容 |
|---|---|---|---|---|
| **第1层 Node纯逻辑** | `tests/node/*.test.mjs` | ❌ 零设备依赖 | `npm run test:node`（毫秒级） | 纯函数：排序/聚合/解析/状态机/校验/协议等 |
| **第2层 ohosTest设备相关** | `entry/src/ohosTest/ets/test/Ability.test.ets` | ✅ 需要 | hvigor ohosTest（连真机） | Storage/文件IO/Manager单例/UI驱动/context等系统能力（约40个describe） |
| **第3层 E2E真机** | `docs/`人工场景 + 第2层E2E用例 | ✅ 真机 | 人工/真机自动化 | 完整用户流程、网络、TTS音频链路 |

> 第3层已做过一次**脚本驱动**的回归（2026-11-27，`uitest` + `hdc`）：书架搜索跑到终态
> 「已合并 455 条」、目录加载命中缓存（`Cache hit: 2510 chapters`）、换源面板渲染并触发
> `[refresh.search]/[refresh.probe]` 与 running 任务落盘。取证与局限见
> `tasks/2026-11-27-真机第3层回归.md`；**人眼视觉/听感验收仍未做**，且 `uitest` 无法注入中文关键词。

**迁移方向**：第2层中识别出的纯逻辑describe逐步迁入第1层（`scripts/ut_layer_classify.py`
自动分类），迁完的块从Ability.test.ets删除。第2层保留真正需要设备能力的用例。

## 第1层用法

```bash
npm run test:node              # 跑全部
node tests/node/run.mjs        # 等价
node tests/node/run.mjs --only sort_   # 只跑名字含 sort_ 的用例
```

### 写法（hypium兼容，测试体可原样复制）

```js
import { loadEtsModule } from './run.mjs';
const { sortResults, getMatchType, MatchType } = loadEtsModule(
  new URL('../../entry/src/main/ets/common/SearchSort.ets', import.meta.url).pathname);

describe('MyTest', () => {
  it('case_name', 0, () => {
    expect(1 + 1).assertEqual(2);           // 严格相等
    expect(a).assertNotEqual(b);
    expect(flag).assertTrue();  expect(x).assertFalse();
    expect(v).assertNull();     expect(v).assertNotNull();
    expect(obj).toEqual({ a: 1 });           // 深比较
    expect(v).not().assertEqual(w);          // 链式取反
  });
});
```

### run.mjs 设计要点

- **零第三方测试框架**：自研极简 `describe/it/expect`（hypium签名兼容：
  `it(name, filter, fn)`、`expect(x).assertEqual(y)`），收集结果统一输出
  `PASS/FAIL` 汇总 + 失败明细（用例名+实际vs期望），exit code 0/1。
- **ArkTS→JS**：用devDeps已有的 `typescript` 包 `ts.transpileModule`
  （CommonJS目标）把 `.ets` 转JS——装饰器/类型注解/interface声明transpile时自然剥掉，
  `enum`/`class`/函数体原样保留。
- **import重写**：`.ets` 内 `import { X } from './Foo'` → CommonJS产物中的
  `require("./Foo")`，runner把无扩展名相对路径补 `.ets` 后递归走同一transpile加载器。
- **@ohos.* / @kit.* stub**：Node下不存在系统能力，runner注入递归Proxy stub
  （`hilog.info` → stderr打印，其余调用同样可见），让被测模块里混着的诊断日志
  （如 SearchService 的 sortSearchResults）不炸；**fileIo等IO类stub被调用即说明该模块含真IO，
  应留第2层**——这是分层的探测机制。
- 测试文件约定：`tests/node/*.test.mjs`，runner自动收集执行。

## 第1层现有用例

- `searchsort.test.mjs` — SearchSortTest 28个it（迁移试点，2026-10-11全PASS）。
  含 normalizeAuthor/sortResults/aggregateResults 核心修复防护。
- 模块覆盖基线：`npm run test:coverage`（= `node tests/node/run.mjs --module-coverage`）。
  它报告「哪些 `.ets` 被测试真正加载过」，**不是行覆盖**；UI 页面（`@Component`）与需要文件 IO 的门面
  天然不在 node 层，未覆盖属预期。
- `algorithms.test.mjs` — 分页/搜索排序/正文校验的性质测试：`paginate` 不丢字不重复、`paraStart` 单调；
  `sortResults` 输出是输入的排列且精确书名置顶、本地书保序；`validateChapterText` 确定性/分数边界/黑名单必失败。
- `puremodules.test.mjs` — `LazyArray` 数据源契约、`LocalBookImport` URI 解析、`SourceSort` 稳定排序。
- `ttsproperty.test.mjs` — TTS 三态机性质测试（12 条 `PROP_*`）：纯函数穷举（3×4 / 3×2×2 / 3×2）、
  `TtsMachine` 长度 ≤5 的全部操作序列（9330 条）与参考模型对拍、固定种子随机长序列（300×150 步）不变式。
  口径见 `docs/adr/ADR-007-tts-state-property-tests.md`；**这是性质测试，不是形式化证明**。
  单独跑：`node tests/node/run.mjs --only PROP_`。

## 可迁移比例评估（2026-10-11，脚本 `scripts/ut_layer_classify.py`）

对Ability.test.ets全量938个it/73个describe按设备耦合标记自动分类：

| 类别 | describes | its | 占比 | 说明 |
|---|---|---|---|---|
| **纯逻辑，可直接迁** | 42 | 458 | **48%** | 纯函数断言，import替换后即可跑（试点已验证） |
| **轻stub可迁** | 6 | 48 | **5%** | 仅hilog/await纯异步/FileLogger内存队列，run.mjs已能stub，微调即可 |
| **设备耦合，留第2层** | 25 | 450 | **47%** | TestContext/delegator/UiDriver/Storage/文件IO/Manager单例/http等 |

结论：**约53%（506/938）的UT可解放到Node直跑**，其中48%零改动迁移；
47%真依赖设备能力（Storage 57处引用、文件IO、context、E2E网络），留在第2层。

## 2026-10-11 第2期迁移终态（归档）

**第1层终态：全 PASS / exit 0**（`npm run test:node`，blocks/*.ets + wrapper）。当时口径 463 **已作废**：现为 node UT 792（`npm run test:node` 末行）+ 设备 UT 857 `it()` 双口径，永不混称「UT」。

**第2层最近一次真机执行（2026-11-27，WiFi `192.168.0.100:34773`，`.\run-all-tests.ps1`）**：
`Total 857 / Pass 857 / Fail 0`，100%。此前该层因无设备**从未真正执行过**，首跑暴露 20 条过期用例
（旧排序口径、`MAX_TOCS=50`、并发 20、`getItem` 返回 `null` 却被断言 `undefined` 等），
逐条分诊与依据见 `tasks/2026-11-27-真机UT分诊.md`。**这只证明第2层用例在真机通过**，
换源面板/目录加载/书架搜索的**人工操作回归仍未做**（第3层）。

**第2层回填登记（7个真系统能力用例，迁移中发现stub无法保真，明确回填）**：
- 真BookSourceEngine readyPromise卡Node（4个）：`RELAXED_loadFallback_allSourcesEmpty_noFatalError`、`ULTRA_loadFallback_allSourcesEmpty_noFatalError`、`REG_verifyAndLoadChapters_sourceThrows_okFalse_triggersFallback`、`REG_fetchChapterListForSource_switchFail_reportsError`
- Storage文件持久化语义（1个）：`e2e_cachePersistenceFlow`（flush→load依赖真文件）
- AVSession回调语义（2个）：`interruptHint_stop_resetsWasPlayingBeforeInterrupt`、`interruptFlow_pauseThenResume_restoresTts`

**迁移中抓出的真BUG**：ContentValidator纯符号垃圾（中文率0%且字母率0%）score=60恰过off-by-one及格线→已加硬拦截+UT验证。

**runner要点**：stub target须用普通function（箭头函数无[[Construct]]，`new stub.X()`会炸）；`core.hooksPath=scripts/hooks`是pre-commit真身（.git/hooks无效），Node UT门禁在两处均已同步。

### 纯逻辑可迁清单（42个describe，第2期候选）

TTSStateMachineTest(28) TTSChunkerTest(22) BugFixRegressionTest(29) UiVisibilityTest(23)
ChapterListStyleTest(25) UrlValidationTest(18) ContentValidatorTest(17) BridgeProtocolTest(14)
AVSessionFlowTest(14) EndToEndFlowTest(13) C31_SourceFormatCompat(12) TxtParserTest(12)
TTSManagerTest(11) BookSourceEngineTest(11) LogExporterTest(11) CollectionImportGuardTest(10)
LocalBookImportNameTest(9) TTSCallbackTest(9) FlipTtsResumeTest(20) AudioInterruptHandlerTest(11)
PageTransitionTest(8) TTSv2ArchTest(8) TTSConcurrencyLockTest(8) BatchEditTest(8)
SwitchSourceMatchTest(6) SleepTimerTest(7) QRImportTest(7) SourceImportTest(7)
EdgeAndRegressionTest(5) SetChapterClampTest(5) SearchDebounceTest(5) UnifiedCrossChapterFlowTest(3)
SortSourceOptionsTest(5) SleepTimerHelperTest(5) FlipDebounceTest(9) VersionConstantTest(3)
BookshelfNavHelperTest(3) SwitchSourceManagerTest(4) Adversarial部分块等
（全清单见 `scripts/ut_layer_classify.py` 输出）

## 已知坑

1. **@kit包名是点分**：`@kit.PerformanceAnalysisKit`（不是`@kit/xxx`），stub匹配按
   `@`前缀兜底。
2. **transpile产物无扩展名require**：ArkTS的import习惯性省略`.ets`，CommonJS产物
   `require("./Foo")`找不到文件——runner统一补`.ets`。
3. **原UT存在自相矛盾断言**：`aggregate_no_author_merges_into_first_authored_group`
   原文`expect(2).assertEqual(agg.length)`与其名/后三行断言矛盾（合并语义下应为1），
   在任何环境都跑不绿——迁移副本按作者意图修正为1（原文件未动，待第2期修原文）。
4. **hilog.infodomain参数**：hilog真实签名是`info(domain, tag, msg)`，被测代码里
   `sortSearchResults` 已封装诊断日志，stub 只求可见不求保真。
5. ArkTS禁止无类型字面量等语法在transpile后大多无害（类型注解被剥），
   但`const x: Foo = {...}`对象字面量若引用了import的interface则剥注解后即普通对象，OK。
