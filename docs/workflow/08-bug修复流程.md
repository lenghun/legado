# Bug 修复流程

> **地位**：硬约束。同类问题出现第 2 次时，不再直接修复症状，必须走本流程。
> **关联**：docs/analysis/04-mistake-notebook.md（错题本）、docs/analysis/03-mistake-prevention.md（防护规则）。

---

## 1. 目的

把 bug 修复从"打补丁"升级为"溯源根因 → 修复一类问题 → 建立防护 → 防止再犯"。

- 防止同一类 bug 反复出现（错题本记录的 TTS 时序问题出现 4 次、状态栏硬编码 3 次、页码丢失 3 次）
- 修一个实例时 grep 同类，避免"修一个漏一个"
- 修复后用对抗测试验证，加错题记录，建立防护（UT/集成测试/架构约束）
- 防护规则参考 docs/analysis/04-mistake-notebook.md 末尾"防护规则"节

---

## 2. 适用场景

- 用户反馈的 bug
- 模拟器/真机验证中发现的缺陷
- 同类问题第 2 次出现（强制触发错题本流程）
- 修复后引入的新 bug（回归）

---

## 3. 流程步骤

```
Bug 报告
  ↓
【步骤 1：复现】
  - 在模拟器/真机上稳定复现 bug
  - 采集 hilog 日志：hdc hilog | grep "关键词"
  - 采集布局 dump（如涉及 UI）：hdc uikit dump
  - 记录复现步骤、环境、预期 vs 实际
  - 不能复现 → 加 hilog 后等待下次出现，不盲目修改
  ↓
【步骤 2：溯源根因】
  - codegraph_explore("相关函数") 查实现 + blast radius
  - 追问"为什么反复出现"而不是"这次哪里错了"
  - 查 docs/analysis/04-mistake-notebook.md 是否属于已踩坑类别
  - 如涉及平台 API → 先文档化回调语义（触发时机/次数/用途）
  - 判断是否为同类第 2 次：
    是 → 进入错题本流程（步骤 3-7 全部执行）
    否 → 正常修复（步骤 4-5）
  ↓
【步骤 3：grep 同类】（同类第 2 次时强制）
  grep -rn "pattern" --include="*.ets"
  - 搜索所有同类调用方（如所有 engine.stop() → speak() 路径）
  - 搜索所有同类模式（如所有 @Prop @Watch refreshTrigger 子组件）
  - 搜索所有硬编码（如所有 padding({ top: 36 })）
  - 列出全部受影响实例清单
  ↓
【步骤 4：修复】
  - 集中化修复：提取到一个方法/约束中，所有调用方经过此处
    （例：speakCurrentChunk() 统一处理 stop→speak 延迟，不再各调用方手动延迟）
  - 修复一类问题，不是单个实例
  - 加 hilog 记录关键状态（便于后续排查）
  - TDD：先写测试看红 → 实现 → 看绿
  - 编译 main + ohosTest hap
  ↓
【步骤 5：对抗测试】
  - 复现步骤验证：bug 不再出现
  - 同类实例验证：grep 出的所有实例逐一验证
  - 回归测试：run-tests.ps1 全绿 + SelfTest 61 项全通过
  - 模拟器全流程验证（如涉及 UI/TTS/IO）
  - 边界测试：空数据/网络失败/权限拒绝/并发操作
  - 对抗思维：修复引入的"防护守卫"是否本身有 bug
    （教训：if(!loading) 守卫看似安全，但 loading 时 currentPage 不是 stale）
  ↓
【步骤 6：错题记录】（同类第 2 次时强制）
  在 docs/analysis/04-mistake-notebook.md 新增错题条目：
  - 错题编号 + 标题
  - 出现次数 + 每次的位置/表现/当时修复/为什么不够
  - 根因分析（为什么反复出现）
  - 最终修复方案（集中化）
  - 防护措施（UT/集成测试/架构约束/错题预防条目）
  - 教训（一句话总结）
  ↓
【步骤 7：防护】
  建立多层防护，防止再次遗漏：
  a. ohosTest 集成测试（如可测）— 验证修复逻辑
  b. SelfTest 单元测试（如纯逻辑）— 验证纯函数
  c. docs/analysis/02-architecture-constraints.md 新增架构约束
  d. docs/analysis/03-mistake-prevention.md 新增错题预防条目
  e. hilog 增强关键路径日志（便于下次快速定位）
  ↓
【步骤 8：全量验证】
  编译 + run-tests.ps1 + SelfTest + 模拟器全流程
  全绿 → 完成
```

---

## 4. 检查清单

### 4.1 复现

- [ ] bug 可稳定复现（或已加 hilog 等待下次出现）
- [ ] hilog 日志已采集
- [ ] 复现步骤/环境/预期 vs 实际已记录

### 4.2 溯源根因

- [ ] codegraph blast radius 已查
- [ ] 错题本已查（是否同类第 2 次）
- [ ] 平台 API 回调语义已文档化（如涉及）
- [ ] 根因不是"这次哪里错了"，而是"为什么反复出现"

### 4.3 grep 同类

- [ ] 所有同类调用方已搜索（grep -rn pattern --include="*.ets"）
- [ ] 受影响实例清单完整
- [ ] 同类第 2 次 → 错题本流程已触发

### 4.4 修复

- [ ] 集中化修复（一个方法/约束，所有调用方经过）
- [ ] 修复一类问题，不是单个实例
- [ ] hilog 已加（关键状态）
- [ ] TDD RED→GREEN 证据齐全

### 4.5 对抗测试

- [ ] 原 bug 不再复现
- [ ] grep 出的所有同类实例逐一验证
- [ ] run-tests.ps1 全绿 + SelfTest 全通过
- [ ] 模拟器全流程通过（如涉及）
- [ ] 边界测试通过（空数据/网络失败/并发）
- [ ] 防护守卫本身无 bug（理解变量实际语义后再加守卫）

### 4.6 错题记录与防护

- [ ] 错题本已新增条目（同类第 2 次时）
- [ ] ohosTest / SelfTest 已加防护测试
- [ ] 架构约束已更新（02-architecture-constraints.md）
- [ ] 错题预防已更新（03-mistake-prevention.md）
- [ ] hilog 关键路径已增强

---

## 5. 输出物

| 输出物 | 位置 | 内容 |
|--------|------|------|
| 修复代码 | 源文件 | 集中化修复 + hilog |
| 测试代码 | ohosTest / SelfTest | 对抗测试 + 防护测试 |
| 错题记录 | `docs/analysis/04-mistake-notebook.md` | 新增错题条目（同类第 2 次时） |
| 防护规则 | `docs/analysis/02-architecture-constraints.md` + `03-mistake-prevention.md` | 新增架构约束 + 错题预防条目 |
| 测试报告 | `test-reports/YYYY-MM-DD-bug修复.md` | 复现→修复→对抗测试全链路证据 |

**核心原则**（来自错题本防护规则）：

```
1. 停止修复症状
2. 搜索所有同类调用方: grep -rn "pattern" --include="*.ets"
3. 溯源根因: 为什么这个模式反复出问题？
4. 集中化修复: 能否提取到一个方法/约束中？
5. 建立防护:
   a. ohosTest 集成测试（如果可测）
   b. SelfTest 单元测试（如果纯逻辑）
   c. 02-architecture-constraints.md 新增约束
   d. 03-mistake-prevention.md 新增错题条目
6. 全量验证: 编译 + SelfTest + 设备验证
```
