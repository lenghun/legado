# 测试约束

## 防虚假 UT（8 条）

> **背景**：2026-07-15 发现 ohosTest 声称"50项"但 0 项能编译——语法错误、getContext(this) 严格模式违规、无测试 Ability 基础设施、测试期望值是 LLM 幻觉。以下规则防止重演。

1. **测试必须调用实际代码，不能重新实现逻辑**
   
   - ❌ 在测试里写公式然后断言结果——这测的是测试自己的公式
   - ✅ 调用 `paginate(paragraphs, 14, 17, 2)` 然后断言返回值

2. **测试常量必须用运行时真实值，不能编造**
   
   - ❌ `CHARS_PER_LINE = 38`（编造的，实际是 14）
   - ✅ `CHARS_PER_LINE = 14`（从 hilog `calcPageLayout` 确认的运行时值）

3. **测试必须编译通过才能声称存在**
   
   - ❌ 在 STATUS.md 写"50项"但从未编译
   - ✅ `hvigorw assembleHap --mode module -p module=entry@ohosTest` 编译通过后才计数

4. **测试必须在设备上运行通过才能声称通过**
   
   - ❌ "编译通过 = 测试通过"
   - ✅ `.\run-tests.ps1` 退出码 0 = 全绿

5. **private 方法必须提取为纯函数才能测试**
   
   - ❌ 测试重新实现逻辑
   - ✅ 提取 `paginate()` 到 `Pagination.ets`

6. **测试期望值必须对照实现代码确认，不能凭猜测**

7. **PROGRESS.md 测试数量只能写已验证的数字**

8. **改代码前先锁基线，改后对比**
   
   - 改前：`run-tests.ps1` 录基线
   - 改后：再跑一遍，对比差异

## 功能验证约束（防"编译通过就声称完成"）

| 改动类型             | 编译  | ohosTest | 设备验证 | 标记"完成"条件               |
| ---------------- | --- | -------- | ---- | ---------------------- |
| 纯函数              | ✅   | ✅        | ❌    | 编译 + UT 全绿             |
| TTS 时序/延迟        | ✅   | ✅        | ✅ 必须 | hilog 确认 onComplete 间隔 |
| AVSession/锁屏     | ✅   | ✅        | ✅ 必须 | 锁屏继续播放 + 通知栏控制         |
| UI 布局/分页         | ✅   | ✅        | ✅ 必须 | 布局 dump 确认填满           |
| 书源导入/搜索          | ✅   | ✅        | ✅ 必须 | 实际导入 + 搜索返回结果          |
| Storage/Cache IO | ✅   | ✅        | ✅ 必须 | flush → reload → 数据完整  |
| 资源文件             | ✅   | ❌        | ✅ 必须 | 设备上看到新图标/文字            |

## 测试报告归档

每次测试报告保存到 `test-reports/` 目录（git 忽略，本地回溯）：

```
test-reports/
├── 2026-07-31-合集导入修复.md
├── 2026-07-31-UX优化.md
├── 2026-07-31-TDD重构.md
└── ...
```

**文件命名：** `YYYY-MM-DD-任务描述.md`

**归档内容：**

1. UT 总览（项数/通过/失败/环境）
2. 模拟器验证表（验证项/状态/证据）
3. 未验证项（需真机）
4. hilog 关键输出摘录
5. 布局 dump 关键数据

**禁止：**

- ❌ 测试报告只输出到对话不归档
- ❌ 归档到 git 跟踪的目录（污染提交历史）

## 测试报告模板

```
## 测试报告

### UT 总览
- ohosTest 总数: N 项
- 当前任务运行: N 项
- 通过: N | 失败: N | 错误: N
- OHOS_REPORT_CODE: 0/-1
- 运行环境: 模拟器(127.0.0.1:5555) / 真机(设备ID)

### 模拟器验证
| 验证项 | 状态 | 证据 |
|--------|------|------|
| 功能A | ✅/❌ | hilog/布局dump证据 |

### 未验证项（需真机）
| 验证项 | 原因 |
|--------|------|
| 功能B | 需真机硬件 |
```

**禁止：**

- ❌ 不带测试报告就声称完成
- ❌ 测试报告写"应该通过"而不是实际运行结果
- ❌ 隐藏失败的测试

## ohosTest 测试分层

| 层      | 套件                                                                                     | 项数  | 覆盖                 |
| ------ | -------------------------------------------------------------------------------------- | --- | ------------------ |
| L1 单函数 | StorageTest/CacheTest/BookshelfTest/TTSManagerTest/BookSourceManagerTest/LocalBookTest | 30  | 零件验证               |
| L1 单函数 | TTSStateMachineTest/ReaderPageLogicTest                                                | 17  | 状态机/分页             |
| L2 流程  | ReadingFlowTest                                                                        | 5   | 章节→分页→TTS链路        |
| L3 端到端 | EndToEndFlowTest                                                                       | 7   | 搜索→书架→缓存→TTS→翻页    |
| L4 IO  | IOFlowTest                                                                             | 12  | 文件/缓存/书源 IO        |
| L4 回调  | TTSCallbackTest/PageTransitionTest/AVSessionFlowTest                                   | 13  | TTS决策/翻页/AVSession |
| L4 引擎  | BookSourceEngineTest                                                                   | 5   | bridge解析/空结果       |
| L4 导入  | SourceImportTest/LocalBookImportTest                                                   | 9   | 集合/单源/TXT          |
| L4 看护组 | CollectionImportGuardTest/AVSessionStopSyncTest                                        | 10  | 防bug复发             |
